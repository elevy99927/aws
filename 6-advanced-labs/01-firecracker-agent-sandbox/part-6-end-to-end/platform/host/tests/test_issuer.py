"""The issuer against a fake LiteLLM (section 12 of the plan): a client can't use another client's alias, a model
outside its list, or change the lifetime or budget; the caps on live keys and keys per hour hold; a delete during a
slow create leaves no key; a delete that lands before its create leaves a tombstone."""
import hashlib
import http.client
import http.server
import json
import os
import sys
import tempfile
import threading
import time
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "issuer"))
import issuer as iss  # noqa: E402


class FakeLiteLLM:
    def __init__(self, delay=0.0):
        self.keys, self.delay, self.calls, self.lock = {}, delay, [], threading.Lock()

    def call(self, method, path, body=None):
        self.calls.append((method, path, body))
        if path == "/key/generate":
            time.sleep(self.delay)
            with self.lock:
                n = len(self.keys) + 1
                self.keys[f"tok{n}"] = dict(body, key=f"sk-{n}")
            exp = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + 900))
            return 200, {"key": f"sk-{n}", "token": f"tok{n}", "expires": exp}
        if path == "/key/delete":
            with self.lock:
                for t in body.get("keys") or []:
                    self.keys.pop(t, None)
                for a in body.get("key_aliases") or []:
                    for t in [t for t, k in self.keys.items() if k["key_alias"] == a]:
                        self.keys.pop(t)
            return 200, {"deleted_keys": body}
        if path.startswith("/key/info"):
            return 200, {"info": {"spend": 0.001}}
        if path.startswith("/spend/logs"):
            return 200, [{"spend": 0.001}]
        return 404, None


def policy(token, **kw):
    return dict({"token_sha256": hashlib.sha256(token.encode()).hexdigest(), "models": ["review-model"],
                 "key_budget_usd": 0.5, "keys_alive": 2, "keys_per_hour": 3, "team_id": "client-x"}, **kw)


class IssuerTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        with open(os.path.join(self.tmp.name, "clients.json"), "w") as f:
            json.dump({"alpha": policy("tok-alpha"), "beta": policy("tok-beta", keys_alive=10, keys_per_hour=100)}, f)
        self.fake = FakeLiteLLM()
        self.issuer = iss.Issuer(self.tmp.name, self.fake)
        self.srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), iss.handler(self.issuer))
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()

    def tearDown(self):
        self.srv.shutdown()
        self.tmp.cleanup()

    def req(self, method, path, token="tok-alpha", body=None):
        c = http.client.HTTPConnection("127.0.0.1", self.srv.server_address[1], timeout=10)
        h = {"Authorization": f"Bearer {token}"} if token else {}
        c.request(method, path, body=json.dumps(body) if body is not None else None, headers=h)
        r = c.getresponse()
        raw = r.read()
        try:
            return r.status, json.loads(raw or b"null")
        except ValueError:
            return r.status, raw

    def test_create_uses_the_clients_policy(self):
        code, out = self.req("POST", "/v1/keys", body={"alias": "run1-review-1", "model": "review-model"})
        self.assertEqual(code, 201)
        sent = self.fake.calls[0][2]
        self.assertEqual(sent["duration"], "15m")
        self.assertEqual(sent["max_budget"], 0.5)
        self.assertEqual(sent["team_id"], "client-x")
        self.assertEqual(sent["allowed_routes"], ["/v1/chat/completions", "/chat/completions"])
        self.assertTrue(sent["key_alias"].startswith("alpha.run1-review-1."))
        self.assertNotIn("key_type", sent)

    def test_no_token_or_wrong_token(self):
        self.assertEqual(self.req("POST", "/v1/keys", token=None, body={"alias": "a", "model": "review-model"})[0], 401)
        self.assertEqual(self.req("POST", "/v1/keys", token="nope", body={"alias": "a", "model": "review-model"})[0], 401)

    def test_caller_cant_set_lifetime_or_budget(self):
        for extra in ({"duration": "999m"}, {"max_budget": 100}, {"models": ["summary-model"]}, {"team_id": "t"}):
            code, _ = self.req("POST", "/v1/keys", body={"alias": "x1", "model": "review-model", **extra})
            self.assertEqual(code, 400, extra)
        self.assertEqual(self.fake.calls, [])

    def test_model_outside_the_list(self):
        self.assertEqual(self.req("POST", "/v1/keys", body={"alias": "x", "model": "summary-model"})[0], 403)

    def test_bad_alias(self):
        for alias in ("a.b", "../x", "", "a" * 81, 5):
            self.assertEqual(self.req("POST", "/v1/keys", body={"alias": alias, "model": "review-model"})[0], 400)

    def test_other_clients_alias(self):
        self.assertEqual(self.req("POST", "/v1/keys", body={"alias": "mine", "model": "review-model"})[0], 201)
        self.assertEqual(self.req("GET", "/v1/keys/mine", token="tok-beta")[0], 404)
        self.req("DELETE", "/v1/keys/mine", token="tok-beta")  # beta's own tombstone, nothing of alpha's
        self.assertEqual(len(self.fake.keys), 1)
        self.assertEqual(self.req("GET", "/v1/keys/mine")[1]["state"], "live")

    def test_alias_used_once(self):
        self.assertEqual(self.req("POST", "/v1/keys", body={"alias": "r-1", "model": "review-model"})[0], 201)
        self.assertEqual(self.req("POST", "/v1/keys", body={"alias": "r-1", "model": "review-model"})[0], 409)
        self.assertEqual(self.req("DELETE", "/v1/keys/r-1")[0], 200)
        self.assertEqual(self.req("POST", "/v1/keys", body={"alias": "r-1", "model": "review-model"})[0], 409)

    def test_cap_alive(self):
        for i in range(2):
            self.assertEqual(self.req("POST", "/v1/keys", body={"alias": f"a{i}", "model": "review-model"})[0], 201)
        self.assertEqual(self.req("POST", "/v1/keys", body={"alias": "a2", "model": "review-model"})[0], 429)
        self.req("DELETE", "/v1/keys/a0")
        self.assertEqual(self.req("POST", "/v1/keys", body={"alias": "a3", "model": "review-model"})[0], 201)

    def test_cap_per_hour(self):
        for i in range(3):
            self.assertEqual(self.req("POST", "/v1/keys", body={"alias": f"h{i}", "model": "review-model"})[0], 201)
            self.req("DELETE", f"/v1/keys/h{i}")
        self.assertEqual(self.req("POST", "/v1/keys", body={"alias": "h3", "model": "review-model"})[0], 429)

    def test_cap_alive_under_concurrency(self):
        res = []
        ts = [threading.Thread(target=lambda i=i: res.append(
            self.req("POST", "/v1/keys", token="tok-alpha", body={"alias": f"c{i}", "model": "review-model"})[0]))
            for i in range(8)]
        self.fake.delay = 0.2
        [t.start() for t in ts]
        [t.join() for t in ts]
        self.assertEqual(sorted(res).count(201), 2)
        self.assertEqual(len(self.fake.keys), 2)

    def test_delete_during_slow_create_leaves_no_key(self):
        self.fake.delay = 1.0
        out = {}
        t = threading.Thread(target=lambda: out.update(c=self.req("POST", "/v1/keys", body={"alias": "slow", "model": "review-model"})))
        t.start()
        time.sleep(0.3)  # the create is inside LiteLLM now; the caller gave up and deletes
        self.assertEqual(self.req("DELETE", "/v1/keys/slow")[0], 200)
        t.join()
        self.assertEqual(out["c"][0], 201)  # the late answer arrived, but its key is already gone
        self.assertEqual(self.fake.keys, {})
        self.assertEqual(self.req("GET", "/v1/keys/slow")[1]["state"], "deleted")

    def test_delete_before_create_leaves_a_tombstone(self):
        self.assertEqual(self.req("DELETE", "/v1/keys/late")[0], 200)
        self.assertEqual(self.req("POST", "/v1/keys", body={"alias": "late", "model": "review-model"})[0], 409)
        self.assertEqual(self.fake.keys, {})

    def test_spend_after_delete(self):
        self.req("POST", "/v1/keys", body={"alias": "s", "model": "review-model"})
        self.req("DELETE", "/v1/keys/s")
        code, out = self.req("GET", "/v1/keys/s")
        self.assertEqual((code, out["state"], out["spend"]), (200, "deleted", 0.001))

    def test_unknown_paths(self):
        for p in ("/", "/v1/keys/a/b", "/key/generate", "/v1/keys/../x"):
            self.assertEqual(self.req("GET", p)[0], 404, p)
        self.assertEqual(self.req("PUT", "/v1/keys/x")[0], 501)

    def test_key_never_logged(self):
        import contextlib
        import io
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            self.req("POST", "/v1/keys", body={"alias": "l", "model": "review-model"})
            self.req("DELETE", "/v1/keys/l")
        self.assertNotIn("sk-", buf.getvalue())
        self.assertIn("tok1", buf.getvalue())


if __name__ == "__main__":
    unittest.main()
