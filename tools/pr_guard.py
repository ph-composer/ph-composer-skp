"""Read-only PR checks. Run the merge check from the trusted base checkout."""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys

from ci_scope import INLINE_CODE, prose
from githooks.staged_checks import has_signoff

PANEL = "src/ph_composer/html/"
IMAGE = re.compile(
    r"""(?<!\\)!\[[^\]]*\]\(<?https://[^\s)>]+>?(?:\s+["'][^"']*["'])?\)|<img\b[^>]*\ssrc\s*=\s*["']https://[^"']+["']""",
    re.I,
)


def embedded_image(text: str) -> bool:
    visible = re.sub(r"<!--.*?(?:-->|$)", "", text, flags=re.DOTALL)
    return any(IMAGE.search(INLINE_CODE.sub("", line)) for _, line in prose(visible))


def body_errors(body: str) -> list[str]:
    """What the squash commit and a later revert are read by. A placeholder does not count as an answer."""
    visible = re.sub(r"<!--.*?(?:-->|$)", "", body, flags=re.DOTALL)
    answers = dict.fromkeys(("risk", "rollback"), "")
    for _, line in prose(visible):
        match = re.match(r"\W*(risk|rollback)\W*:\s*(.*)", re.sub(r"[*`]", "", line), re.I)
        if match and not re.search(r"<(?:why|how)\b", match[2]):
            answers[match[1].lower()] = match[2].strip()
    errors = []
    if not re.match(r"(?:Low|Medium|High)\b(?!\s*\|)", answers["risk"], re.I):
        errors.append("Add a line to the PR body: `Risk: Low`, `Risk: Medium` or `Risk: High`, then why in brackets")
    if not answers["rollback"]:
        errors.append("Add a line to the PR body: `Rollback:` and how to undo the change")
    return errors


def read(*args: str) -> str:
    return subprocess.check_output(args, text=True)


def merge_errors(paths: list[str], messages: list[str], nonvisual: bool) -> list[str]:
    errors = []
    if not nonvisual and any(path.startswith(PANEL) for path in paths) and not any(embedded_image(t) for t in messages):
        errors.append("Embed a synthetic screenshot in the PR body or a comment, or verify a nonvisual change")
    return errors


def check_merge(number: int, head: str, nonvisual: bool) -> list[str]:
    pr = json.loads(read("gh", "pr", "view", str(number), "--json", "author,baseRefOid,headRefOid,body,state"))
    if pr["headRefOid"] != head or pr["state"] != "OPEN":
        return ["Expected an open PR at the reviewed commit"]
    base = pr["baseRefOid"]
    paths = read("git", "diff", "--no-renames", "--name-only", "-z", f"{base}...{head}").split("\0")
    # One JSON string per comment keeps each body whole, so a code fence left open in one comment does
    # not change how the next is read.
    endpoint = f"repos/{{owner}}/{{repo}}/issues/{number}/comments"
    lines = read("gh", "api", "--paginate", endpoint, "--jq", ".[].body | tojson")
    # Split on LF only: gh leaves U+2028, U+2029 and U+0085 raw inside a JSON string, and splitlines() breaks there.
    comments = [json.loads(line) for line in lines.split("\n") if line]
    errors = merge_errors(paths, [pr["body"], *comments], nonvisual)
    return errors if pr["author"].get("is_bot") else [*errors, *body_errors(pr["body"])]


def dco_errors(base: str, head: str) -> list[str]:
    # Use the actual PR range. GitHub's synthetic merge commit is not a contributor commit.
    errors = []
    for commit in read("git", "rev-list", "--no-merges", f"{base}..{head}").splitlines():
        if not has_signoff(read("git", "show", "-s", "--format=%B", commit)):
            errors.append(f"{commit[:12]}: missing DCO sign-off, use git commit -s")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--dco-base")
    mode.add_argument("--pr", type=int)
    parser.add_argument("--head", required=True)
    parser.add_argument("--reviewed-nonvisual", action="store_true")
    args = parser.parse_args()
    errors = (
        dco_errors(args.dco_base, args.head)
        if args.dco_base
        else check_merge(args.pr, args.head, args.reviewed_nonvisual)
    )
    for error in errors:
        print(error, file=sys.stderr)
    return int(bool(errors))


if __name__ == "__main__":
    raise SystemExit(main())
