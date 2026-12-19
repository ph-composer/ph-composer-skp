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


def read(*args: str) -> str:
    return subprocess.check_output(args, text=True)


def protected_paths(rubric: str) -> list[str]:
    section = rubric.split("## Always require human merge", 1)[-1].split("\n## ", 1)[0]
    paths = re.findall(r"^- `([^`]+)`\s*$", section, re.MULTILINE)
    if "## Always require human merge" not in rubric or not paths:
        raise ValueError("Cannot locate human merge paths in base REVIEW.md")
    return paths


def merge_errors(paths: list[str], rubric: str, messages: list[str], nonvisual: bool) -> list[str]:
    errors = []
    for rule in protected_paths(rubric):
        if any(path.startswith(rule) if rule.endswith("/") else path == rule for path in paths):
            errors.append(f"Human merge required by REVIEW.md for {rule}")
    if not nonvisual and any(path.startswith(PANEL) for path in paths) and not any(embedded_image(t) for t in messages):
        errors.append("Embed a synthetic screenshot in the PR body or a comment, or verify a nonvisual change")
    return errors


def check_merge(number: int, head: str, nonvisual: bool) -> list[str]:
    pr = json.loads(read("gh", "pr", "view", str(number), "--json", "baseRefOid,headRefOid,body,state"))
    if pr["headRefOid"] != head or pr["state"] != "OPEN":
        return ["Expected an open PR at the reviewed commit"]
    base = pr["baseRefOid"]
    rubric = read("git", "show", f"{base}:REVIEW.md")
    paths = read("git", "diff", "--no-renames", "--name-only", "-z", f"{base}...{head}").split("\0")
    comments = read("gh", "api", "--paginate", f"repos/{{owner}}/{{repo}}/issues/{number}/comments", "--jq", ".[].body")
    return merge_errors(paths, rubric, [pr["body"], comments], nonvisual)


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
