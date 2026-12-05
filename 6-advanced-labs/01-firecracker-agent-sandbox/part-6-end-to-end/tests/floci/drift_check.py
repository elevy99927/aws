"""Reads `terraform show -json <plan>` on stdin, from a plan made right after apply, and fails on any change except
the known places where Floci answers differently from AWS. Each allowed one is printed, so nothing is hidden.
  terraform show -json drift.tfplan | python3 -I drift_check.py <root name>
"""
import json
import re
import sys

ROOT = sys.argv[1] if len(sys.argv) > 1 else "root"


def changed(before, after, unknown):
    keys = set(before) | set(after)
    return {k for k in keys if before.get(k) != after.get(k) or (unknown or {}).get(k)}


def floci_gap(rc, before, after, unknown, plan_has_instance_gap):
    """The reason, if this change is a known Floci difference; None otherwise."""
    t, diff = rc["type"], changed(before, after, unknown)
    if t == "aws_vpc_security_group_ingress_rule" and diff == {"referenced_security_group_id"}:
        b, a = before.get("referenced_security_group_id") or "", after.get("referenced_security_group_id") or ""
        if re.fullmatch(r"\d{12}/" + re.escape(a), b):
            return "Floci returns a same-account group reference as <account>/sg-..."
    if t == "aws_instance" and diff == {"cpu_options"}:
        b, a = (before.get("cpu_options") or [{}])[0], (after.get("cpu_options") or [{}])[0]
        if {k for k in set(a) | set(b) if a.get(k) != b.get(k)} == {"nested_virtualization"} and not b.get("nested_virtualization"):
            return "Floci doesn't return cpu_options.nested_virtualization"
    if t == "aws_ssm_document" and diff == {"document_format"} and not before.get("document_format"):
        return "Floci doesn't return an SSM document's format"
    if t == "aws_iam_role_policy" and diff == {"policy"} and (unknown or {}).get("policy") and plan_has_instance_gap:
        return "its policy names the instance, whose Floci-only cpu_options difference defers the policy document"
    return None


plan = json.load(sys.stdin)
changes = [rc for rc in plan.get("resource_changes", []) if rc["change"]["actions"] not in (["no-op"], ["read"])]
instance_gap = any(rc["type"] == "aws_instance" for rc in changes)
bad = 0
for rc in changes:
    c = rc["change"]
    before, after, unknown = c.get("before") or {}, c.get("after") or {}, c.get("after_unknown") or {}
    why = floci_gap(rc, before, after, unknown, instance_gap) if c["actions"] == ["update"] else None
    if why:
        print(f"known   {rc['address']}: {why}")
    else:
        bad += 1
        print(f"DRIFT   {rc['address']} {c['actions']}: {sorted(changed(before, after, unknown))}")
print(f"drift_check {ROOT}: {len(changes) - bad} known Floci differences, {bad} real changes")
sys.exit(1 if bad else 0)
