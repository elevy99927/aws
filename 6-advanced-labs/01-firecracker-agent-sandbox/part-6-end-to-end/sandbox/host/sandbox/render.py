"""The one renderer on the host: it builds the pull request comment from the records, with or without the model's
summary. The header, the status table and the "not covered" lines are written here, never by the model."""
import re

from .normalize import TOOLS, clean

ICONS = {"ok": "ok", "findings": "findings", "failed": "failed", "timeout": "timeout", "missing": "missing"}


def check_summary(text, records, changed=()):
    """Size, allowed Markdown only (no HTML, no images, no links), and every file it names is in the records or
    in the pull request's changed-file list."""
    if not text or len(text) > 6000:
        return None, "empty or too long"
    if re.search(r"<[a-zA-Z/!]|!\[|\]\(|https?://", text):
        return None, "HTML, an image or a link"
    known = {f["file"] for r in records for f in r["findings"] if f.get("file")} | set(changed)
    for name in set(re.findall(r"`([^`\s]+\.(?:py|js|ts|json|ya?ml|toml|md|txt|sh|go|tf|cfg|ini|lock|env))`", text)):
        if name not in known and not any(name.endswith("/" + k) or k.endswith("/" + name) for k in known):
            return None, f"names a file not in the records ({clean(name, 60)})"
    return clean(text, 6000).replace("https[:]//", "https://"), None


def comment(run, records, summary, reason=None):
    marker = f"<!-- agents-sandbox run:{run['run_id']} -->"
    head = run["head_sha"]
    lines = [
        marker,
        f"**Agents Sandbox review** of `{head[:7]}` · {run['repo']} · PR #{run['pr']} · run `{run['run_id']}`",
        "",
        "| Tool | Status | Findings |",
        "|---|---|---|",
    ]
    by_tool = {r["tool"]: r for r in records}
    for t in TOOLS:
        r = by_tool.get(t)
        status = ICONS.get(r["status"], r["status"]) if r else "missing"
        count = len(r["findings"]) if r and r["status"] == "findings" else ("review" if r and r.get("review") else "-")
        lines.append(f"| {t} | {status} | {count} |")
    lines.append("")
    if summary:
        lines += ["### Summary", "", summary, ""]
    else:
        lines += [f"> partial: no AI summary ({clean(reason or 'unknown', 120)}). The table and the findings below come "
                  "from the tools alone.", ""]
        for r in records:
            for f in r["findings"][:10]:
                where = f"`{f['file']}`" + (f":{f['line']}" if f.get("line") else "") if f.get("file") else ""
                lines.append(f"- **{r['tool']}** {f['severity']} {where} {f['title']}")
        lines.append("")
    gaps = [t for t in TOOLS if not by_tool.get(t) or by_tool[t]["status"] in ("failed", "timeout", "missing")]
    if gaps:
        lines.append("Not covered: " + ", ".join(gaps) + ".")
    lines.append(f"Reviewed commit: `{head}`. Evidence: the run's folder in the artifacts bucket (AWS sign-in needed).")
    return "\n".join(lines) + "\n"
