"""Parameter Store from the platform host, with the standard library only (no AWS CLI on the AMI, nothing to pin).

Credentials: the instance role through IMDSv2. Only root and LiteLLM's user may reach the metadata address
(bootstrap's firewall), and reconcile and the health gate run as root. Signature Version 4, as documented in
"Create a signed AWS API request"; tests/test_ssm.py checks the signature against botocore's own signer.

Tests point it at an emulator with PLATFORM_SSM_ENDPOINT and take credentials from the AWS_* variables.
"""
import datetime
import hashlib
import hmac
import json
import os
import urllib.error
import urllib.request

IMDS = "http://169.254.169.254"


class ParameterNotFound(Exception):
    pass


def _imds_credentials():
    tok = urllib.request.urlopen(urllib.request.Request(
        f"{IMDS}/latest/api/token", method="PUT", headers={"X-aws-ec2-metadata-token-ttl-seconds": "300"}),
        timeout=3).read().decode()
    h = {"X-aws-ec2-metadata-token": tok}
    get = lambda p: urllib.request.urlopen(urllib.request.Request(f"{IMDS}{p}", headers=h), timeout=3).read()
    role = get("/latest/meta-data/iam/security-credentials/").decode().split()[0]
    c = json.loads(get(f"/latest/meta-data/iam/security-credentials/{role}"))
    return c["AccessKeyId"], c["SecretAccessKey"], c["Token"]


def credentials():
    if os.environ.get("AWS_ACCESS_KEY_ID"):
        return os.environ["AWS_ACCESS_KEY_ID"], os.environ["AWS_SECRET_ACCESS_KEY"], os.environ.get("AWS_SESSION_TOKEN")
    return _imds_credentials()


def sign(method, url, host, region, service, body, headers, creds, now):
    """Adds the SigV4 headers to `headers` (lower-case names) and returns them."""
    access, secret, token = creds
    amz_date = now.strftime("%Y%m%dT%H%M%SZ")
    day = amz_date[:8]
    headers = dict(headers, host=host, **{"x-amz-date": amz_date})
    if token:
        headers["x-amz-security-token"] = token
    payload_hash = hashlib.sha256(body).hexdigest()
    names = sorted(headers)
    canonical = "\n".join([method, "/", "", "".join(f"{n}:{headers[n].strip()}\n" for n in names),
                           ";".join(names), payload_hash])
    scope = f"{day}/{region}/{service}/aws4_request"
    to_sign = "\n".join(["AWS4-HMAC-SHA256", amz_date, scope, hashlib.sha256(canonical.encode()).hexdigest()])
    k = ("AWS4" + secret).encode()
    for part in (day, region, service, "aws4_request"):
        k = hmac.new(k, part.encode(), hashlib.sha256).digest()
    sig = hmac.new(k, to_sign.encode(), hashlib.sha256).hexdigest()
    headers["authorization"] = (f"AWS4-HMAC-SHA256 Credential={access}/{scope}, "
                                f"SignedHeaders={';'.join(names)}, Signature={sig}")
    return headers


def call(action, params, region=None):
    region = region or os.environ.get("AWS_REGION") or os.environ["REGION"]
    url = os.environ.get("PLATFORM_SSM_ENDPOINT") or f"https://ssm.{region}.amazonaws.com"
    host = url.split("://", 1)[1].rstrip("/")
    body = json.dumps(params).encode()
    h = sign("POST", url, host, region, "ssm", body,
             {"content-type": "application/x-amz-json-1.1", "x-amz-target": f"AmazonSSM.{action}"},
             credentials(), datetime.datetime.now(datetime.timezone.utc))
    req = urllib.request.Request(url.rstrip("/") + "/", data=body, method="POST", headers=h)
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            return json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        err = e.read().decode(errors="replace")
        if "ParameterNotFound" in err:
            raise ParameterNotFound(params.get("Name")) from None
        raise RuntimeError(f"ssm {action}: HTTP {e.code}: {err[:300]}") from None


def get(name, decrypt=False):
    return call("GetParameter", {"Name": name, "WithDecryption": decrypt})["Parameter"]["Value"]


def exists(name):
    try:
        call("GetParameter", {"Name": name, "WithDecryption": False})
        return True
    except ParameterNotFound:
        return False


def put(name, value, secure=False):
    call("PutParameter", {"Name": name, "Value": value, "Type": "SecureString" if secure else "String",
                          "Overwrite": True, "Tier": "Standard"})


def delete(name):
    try:
        call("DeleteParameter", {"Name": name})
    except ParameterNotFound:
        pass


def main(argv):
    """For bootstrap: ssm.py get NAME | put NAME [--secure] (value on stdin) | delete NAME."""
    if len(argv) >= 2 and argv[0] == "get":
        print(get(argv[1]))
    elif len(argv) >= 2 and argv[0] == "put":
        put(argv[1], __import__("sys").stdin.read().strip(), secure="--secure" in argv)
    elif len(argv) == 2 and argv[0] == "delete":
        delete(argv[1])
    else:
        raise SystemExit("usage: ssm.py get NAME | put NAME [--secure] < value | delete NAME")


if __name__ == "__main__":
    main(__import__("sys").argv[1:])
