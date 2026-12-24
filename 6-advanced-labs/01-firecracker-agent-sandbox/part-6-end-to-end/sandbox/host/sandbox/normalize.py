"""Normalize and sanitize the five tools' raw output, on the host. One record per tool, always.

Only named fields are copied; everything else in a tool's file is ignored. Text is cut to a length, HTML and
control characters are removed, @mentions and links are made inert, and anything shaped like a key is scrubbed.
File references must be in the pull request's changed-file list, which the host read from GitHub's compare API
(fixed by the two SHAs); a reference outside it is dropped and counted. Gitleaks' secret and match fields are never
read. A tool's exit code and the guest's own status file are claims: the record's status comes from what the host
could parse.
"""
import json
import re

MAX_FINDINGS = 50
MAX_TEXT = 400
MAX_REVIEW = 6000

KEYISH = re.compile(
    r"(sk-[A-Za-z0-9_-]{8,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|ASIA[0-9A-Z]{16}"
    r"|xox[abposr]-[A-Za-z0-9-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY-----)")
TAGS = re.compile(r"<[^>]{0,200}>")
CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f]")
MENTION = re.compile(r"@(?=[A-Za-z0-9-])")
LINK = re.compile(r"(https?)://", re.I)


def clean(text, limit=MAX_TEXT):
    """One text field, made safe to show anywhere: no HTML, no control characters, no live mention or link."""
    if not isinstance(text, str):
        text = "" if text is None else str(text)
    text = CONTROL.sub("", text)
    text = TAGS.sub("", text)
    text = KEYISH.sub("[redacted]", text)
    text = MENTION.sub("@​", text)            # @user -> @<zero-width space>user: no notification
    text = LINK.sub(lambda m: m.group(1) + "[:]//", text)
    return text[:limit] + ("…" if len(text) > limit else "")


def _finding(fid, severity, file, line, title, detail, changed, stats):
    file = file or ""
    if file.startswith("/workspace/"):
        file = file[len("/workspace/"):]
    if file and changed is not None and file not in changed:
        stats["dropped_outside_change"] += 1
        return None
    try:
        line = int(line) if line not in (None, "") else None
    except (TypeError, ValueError):
        line = None
    return {"id": clean(fid, 120), "severity": clean(severity, 20).lower(), "file": clean(file, 200),
            "line": line, "title": clean(title, 200), "detail": clean(detail)}


def _semgrep(raw, changed, stats):
    out = []
    for r in json.loads(raw).get("results", [])[:500]:
        extra = r.get("extra") or {}
        out.append(_finding(r.get("check_id"), extra.get("severity"), r.get("path"), (r.get("start") or {}).get("line"),
                            r.get("check_id"), extra.get("message"), changed, stats))
    return out


def _trivy(raw, changed, stats):
    out = []
    for res in (json.loads(raw).get("Results") or [])[:200]:
        target = res.get("Target")
        for v in (res.get("Vulnerabilities") or [])[:200]:
            out.append(_finding(v.get("VulnerabilityID"), v.get("Severity"), target, None,
                                f"{v.get('PkgName')} {v.get('InstalledVersion')}: {v.get('Title') or v.get('VulnerabilityID')}",
                                f"fixed in {v.get('FixedVersion') or 'no fixed version'}", changed, stats))
        for m in (res.get("Misconfigurations") or [])[:200]:
            out.append(_finding(m.get("ID"), m.get("Severity"), target, (m.get("CauseMetadata") or {}).get("StartLine"),
                                m.get("Title"), m.get("Message"), changed, stats))
    return out


def _gitleaks(raw, changed, stats):
    out = []
    for g in (json.loads(raw) or [])[:200]:  # Secret and Match are never read
        out.append(_finding(g.get("RuleID"), "high", g.get("File"), g.get("StartLine"),
                            f"possible secret ({g.get('RuleID')})", g.get("Description"), changed, stats))
    return out


def _pr_agent(raw, changed, stats):
    """PR-Agent's Markdown review: kept as cleaned text (it's a review, not a list of findings)."""
    text = clean(raw, MAX_REVIEW)
    return [], text


def _opencode(raw, changed, stats):
    """OpenCode's JSON event stream: the text parts of the answer, in order."""
    parts = []
    for line in raw.splitlines()[:5000]:
        try:
            ev = json.loads(line)
        except ValueError:
            continue
        part = ev.get("part") if isinstance(ev, dict) else None
        if isinstance(part, dict) and part.get("type") == "text" and isinstance(part.get("text"), str):
            parts.append(part["text"])
    return [], clean("\n".join(parts), MAX_REVIEW)


PARSERS = {"semgrep": ("semgrep.json", _semgrep), "trivy": ("trivy.json", _trivy),
           "gitleaks": ("gitleaks.json", _gitleaks), "pr-agent": ("pr-agent.md", _pr_agent),
           "opencode": ("opencode.ndjson", _opencode)}
TOOLS = list(PARSERS)


def record(tool, raw, guest_status, run, changed, versions):
    """The one record for a tool. raw is the exported file's text, or None if it was missing."""
    stats = {"dropped_outside_change": 0}
    rec = {"run_id": run["run_id"], "tool": tool, "tool_version": versions.get(tool, ""), "head_sha": run["head_sha"],
           "started_at": None, "ended_at": None, "status": "missing", "findings": [], "review": None,
           "failure_reason": None}
    g = guest_status.get(tool) or {}
    rec["started_at"], rec["ended_at"] = clean(g.get("started_at"), 40) or None, clean(g.get("finished_at"), 40) or None
    if g.get("timed_out"):
        rec["status"], rec["failure_reason"] = "timeout", "passed the review deadline"
        return rec
    if raw is None or raw.strip() == "":
        rec["failure_reason"] = "no output file"
        return rec
    try:
        result = PARSERS[tool][1](raw, changed, stats)
    except Exception as e:  # not the format we expect: a failure, not an error in the host
        rec["status"], rec["failure_reason"] = "failed", f"unreadable output ({type(e).__name__})"
        return rec
    if isinstance(result, tuple):
        findings, review = result
        rec["review"] = review
        rec["status"] = "ok" if review else "failed"
        if not review:
            rec["failure_reason"] = "empty answer"
    else:
        findings = result
        rec["status"] = "findings" if [f for f in findings if f] else "ok"
    rec["findings"] = [f for f in findings if f][:MAX_FINDINGS]
    rec["dropped_outside_change"] = stats["dropped_outside_change"]
    return rec
