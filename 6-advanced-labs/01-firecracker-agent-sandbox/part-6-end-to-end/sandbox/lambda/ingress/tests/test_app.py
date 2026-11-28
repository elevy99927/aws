"""Unit tests for the webhook Lambda, with small fakes for DynamoDB and SSM. No AWS, no boto3.
Run: python3 -m unittest discover -s sandbox/lambda/ingress/tests -v
"""
import base64
import hashlib
import hmac
import json
import os
import re
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import app  # noqa: E402

SECRET = b"unit-test-secret"
REPO = "elevy99927/fc-agents-sample"
BASE = "a" * 40
HEAD = "b" * 40


class ClientError(Exception):
    def __init__(self, code):
        super().__init__(code)
        self.response = {"Error": {"Code": code}}


class FakeDynamo:
    """Enough of DynamoDB for the Lambda: a transaction of Put (attribute_not_exists) and Update (ADD/SET)."""

    def __init__(self):
        self.items = {}
        self.cancel_next = 0  # cancel this many transactions as contention, with nothing written

    def transact_write_items(self, TransactItems):
        if self.cancel_next:
            self.cancel_next -= 1
            raise ClientError("TransactionCanceledException")
        for op in TransactItems:  # check every condition first: all or nothing
            if "Put" in op:
                key = (op["Put"]["Item"]["pk"]["S"], op["Put"]["Item"]["sk"]["S"])
                if key in self.items:
                    raise ClientError("TransactionCanceledException")
        for op in TransactItems:
            if "Put" in op:
                it = op["Put"]["Item"]
                self.items[(it["pk"]["S"], it["sk"]["S"])] = dict(it)
            else:
                u = op["Update"]
                key = (u["Key"]["pk"]["S"], u["Key"]["sk"]["S"])
                it = self.items.setdefault(key, dict(u["Key"]))
                values = u["ExpressionAttributeValues"]
                it["runs"] = {"N": str(int(it.get("runs", {"N": "0"})["N"]) + int(values[":one"]["N"]))}
                it["latest_run"] = values[":run"]

    def get_item(self, TableName, Key, ConsistentRead):
        assert ConsistentRead
        it = self.items.get((Key["pk"]["S"], Key["sk"]["S"]))
        return {"Item": it} if it else {}

    def runs(self):
        return [v for (pk, _), v in self.items.items() if pk.startswith("RUN#")]


class FakeSSM:
    def __init__(self):
        self.commands = []
        self.fail = False

    def get_parameter(self, Name, WithDecryption):
        assert Name == "/agents-sandbox/webhook-secret" and WithDecryption
        return {"Parameter": {"Value": SECRET.decode()}}

    def send_command(self, **kw):
        if self.fail:
            raise ClientError("InvalidInstanceId")
        self.commands.append(kw)
        return {"Command": {"CommandId": f"cmd-{len(self.commands)}"}}


def payload(action="opened", repo=REPO, number=7, base=BASE, head=HEAD, private=False):
    return {
        "action": action,
        "number": number,
        "repository": {"full_name": repo, "private": private},
        "pull_request": {"base": {"sha": base}, "head": {"sha": head}},
    }


def event(body, kind="pull_request", delivery="11111111-2222-3333-4444-555555555555", secret=SECRET,
          b64=False, signature=True):
    raw = json.dumps(body).encode()
    headers = {"X-GitHub-Event": kind, "X-GitHub-Delivery": delivery}
    if signature:
        headers["X-Hub-Signature-256"] = "sha256=" + hmac.new(secret, raw, hashlib.sha256).hexdigest()
    return {"headers": headers, "body": base64.b64encode(raw).decode() if b64 else raw.decode(), "isBase64Encoded": b64}


class IngressTest(unittest.TestCase):
    def setUp(self):
        os.environ.update(TABLE="ledger", INSTANCE_ID="i-0123", WAKE_DOCUMENT="agents-sandbox-wake",
                          REPOS=f"{REPO},other/repo", SECRET_PARAM="/agents-sandbox/webhook-secret")
        self.ddb, self.ssm = FakeDynamo(), FakeSSM()
        app._clients.clear()
        app._clients.update(dynamodb=self.ddb, ssm=self.ssm)
        app._secret = None
        app.print = lambda *a, **k: None  # keep the test output clean

    def tearDown(self):
        del app.print

    def call(self, ev):
        r = app.handler(ev, None)
        return r["statusCode"], json.loads(r["body"])

    # The signature
    def test_missing_signature(self):
        self.assertEqual(self.call(event(payload(), signature=False))[0], 401)
        self.assertEqual(self.ddb.items, {})

    def test_bad_signature(self):
        self.assertEqual(self.call(event(payload(), secret=b"wrong"))[0], 401)
        self.assertEqual(self.ddb.items, {})

    def test_base64_body(self):
        code, body = self.call(event(payload(), b64=True))
        self.assertEqual(code, 202)

    def test_ping(self):
        self.assertEqual(self.call(event({"zen": "hi"}, kind="ping")), (200, "pong"))
        self.assertEqual(self.ddb.items, {})

    # Events
    def test_opened_records_and_wakes(self):
        code, body = self.call(event(payload()))
        self.assertEqual(code, 202)
        run_id = body["run_id"]
        self.assertRegex(run_id, r"^[0-9A-HJKMNP-TV-Z]{26}$")
        self.assertEqual(body["command_id"], "cmd-1")
        run = self.ddb.items[(f"RUN#{run_id}", "META")]
        self.assertEqual(run["state"]["S"], "ACCEPTED")
        self.assertEqual(run["active_state"]["S"], "ACCEPTED")
        self.assertEqual((run["repo"]["S"], run["pr"]["N"], run["base_sha"]["S"], run["head_sha"]["S"]), (REPO, "7", BASE, HEAD))
        self.assertNotIn("clone_url", run)
        self.assertEqual(self.ddb.items[("DELIVERY#11111111-2222-3333-4444-555555555555", "META")]["run_id"]["S"], run_id)
        sha = self.ddb.items[(f"SHA#{REPO}#{HEAD}", "META")]
        self.assertEqual((sha["runs"]["N"], sha["latest_run"]["S"]), ("1", run_id))
        cmd = self.ssm.commands[0]
        self.assertEqual(cmd["Parameters"], {"runId": [run_id]})
        self.assertEqual((cmd["InstanceIds"], cmd["DocumentName"]), (["i-0123"], "agents-sandbox-wake"))

    def test_synchronize_is_a_run(self):
        self.assertEqual(self.call(event(payload(action="synchronize")))[0], 202)

    def test_other_actions_ignored(self):
        for action in ("closed", "edited", "reopened"):
            self.assertEqual(self.call(event(payload(action=action)))[0], 200)
        self.assertEqual(self.ddb.items, {})
        self.assertEqual(self.call(event(payload(), kind="push"))[0], 200)

    # Duplicates
    def test_redelivery_reuses_the_run(self):
        _, first = self.call(event(payload()))
        code, second = self.call(event(payload()))
        self.assertEqual(code, 200)
        self.assertEqual(second, {"run_id": first["run_id"], "duplicate": True})
        self.assertEqual(len(self.ddb.runs()), 1)
        self.assertEqual(len(self.ssm.commands), 1)

    def test_new_delivery_same_commit_is_a_new_run(self):
        _, a = self.call(event(payload()))
        _, b = self.call(event(payload(action="synchronize"), delivery="99999999-2222-3333-4444-555555555555"))
        self.assertNotEqual(a["run_id"], b["run_id"])
        sha = self.ddb.items[(f"SHA#{REPO}#{HEAD}", "META")]
        self.assertEqual((sha["runs"]["N"], sha["latest_run"]["S"]), ("2", b["run_id"]))

    def test_contention_retries(self):
        self.ddb.cancel_next = 1
        code, body = self.call(event(payload()))
        self.assertEqual(code, 202)
        self.assertEqual(len(self.ddb.runs()), 1)

    def test_ledger_busy_raises(self):
        self.ddb.cancel_next = app.TRIES
        with self.assertRaises(RuntimeError):
            app.handler(event(payload()), None)
        self.assertEqual(self.ddb.items, {})

    # Rejections
    def test_repo_not_allowed(self):
        self.assertEqual(self.call(event(payload(repo="someone/else")))[0], 400)

    def test_bad_values(self):
        for p in (payload(head="B" * 40), payload(base="abc"), payload(number="7"), payload(number=True),
                  payload(number=0), {"action": "opened"}):
            self.assertEqual(self.call(event(p))[0], 400, p)
        self.assertEqual(self.ddb.items, {})

    def test_private_repo(self):
        self.assertEqual(self.call(event(payload(private=True)))[0], 422)
        self.assertEqual(self.call(event(payload(private=None)))[0], 422)

    def test_missing_delivery_id(self):
        self.assertEqual(self.call(event(payload(), delivery=""))[0], 400)
        self.assertEqual(self.call(event(payload(), delivery="not-a-guid"))[0], 400)

    def test_not_json(self):
        ev = event(payload())
        raw = b"{nope"
        ev["body"] = raw.decode()
        ev["headers"]["X-Hub-Signature-256"] = "sha256=" + hmac.new(SECRET, raw, hashlib.sha256).hexdigest()
        self.assertEqual(self.call(ev)[0], 400)

    # Waking the host
    def test_wake_failure_still_accepts(self):
        self.ssm.fail = True
        code, body = self.call(event(payload()))
        self.assertEqual(code, 202)
        self.assertIsNone(body["command_id"])
        self.assertEqual(len(self.ddb.runs()), 1)

    # Run ids
    def test_run_ids_sort_by_time(self):
        ids = [app.new_run_id(ms) for ms in (1, 2, 10**12, 2**48 - 1)]
        self.assertEqual(ids, sorted(ids))
        self.assertTrue(all(re.fullmatch(r"[0-9A-HJKMNP-TV-Z]{26}", i) for i in ids))
        self.assertEqual(len({app.new_run_id(5) for _ in range(100)}), 100)


if __name__ == "__main__":
    unittest.main()
