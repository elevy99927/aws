"""lib/ssm.py signs requests itself. Compare its signature with botocore's signer for the same request and time
(an emulator doesn't check signatures, so this is the only local proof). Skipped where botocore isn't installed."""
import datetime
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "lib"))
import ssm  # noqa: E402

try:
    from botocore.auth import SigV4Auth
    from botocore.awsrequest import AWSRequest
    from botocore.credentials import Credentials
except ImportError:
    SigV4Auth = None


@unittest.skipIf(SigV4Auth is None, "botocore not installed")
class SignatureTest(unittest.TestCase):
    def check(self, token):
        now = datetime.datetime(2026, 12, 5, 12, 34, 56, tzinfo=datetime.timezone.utc)
        body = b'{"Name": "/llm-platform/clients", "WithDecryption": false}'
        url = "https://ssm.us-east-1.amazonaws.com/"
        hdrs = {"content-type": "application/x-amz-json-1.1", "x-amz-target": "AmazonSSM.GetParameter"}
        creds = ("AKIDEXAMPLE", "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY", token)
        mine = ssm.sign("POST", url, "ssm.us-east-1.amazonaws.com", "us-east-1", "ssm", body, hdrs, creds, now)
        req = AWSRequest(method="POST", url=url, data=body, headers=dict(hdrs))
        with mock.patch("botocore.auth.datetime") as dt:
            dt.datetime.now.return_value = now.replace(tzinfo=None)
            dt.datetime.utcnow.return_value = now.replace(tzinfo=None)
            dt.timezone = datetime.timezone
            SigV4Auth(Credentials(*creds), "ssm", "us-east-1").add_auth(req)
        self.assertEqual(req.headers["X-Amz-Date"], mine["x-amz-date"])
        self.assertEqual(req.headers["Authorization"], mine["authorization"])

    def test_role_credentials(self):
        self.check("FQoGZXIvYXdzEXAMPLETOKEN")

    def test_long_term_credentials(self):
        self.check(None)


if __name__ == "__main__":
    unittest.main()
