"""Check staged or public paths. Never print matching source or the contents of a private directory."""

from __future__ import annotations

import re
import subprocess
import sys

HOME = r"(?i)(?:/Users/|[a-z]:\\+Users\\+)(?!example(?![\w-]))[a-z0-9_][\w.-]*"
# Fake accounts used for path redaction, quoting, traversal and identity tests.
SYNTHETIC = {"someone", "someone2", "x", "x.rb", "Jo", "Shared", "private", "client", "secret", "zzyzx"}


def main(args: list[str]) -> int:
    names = subprocess.check_output(["git", "ls-files", "-z"]).split(b"\0")
    if any(b"_private" in name.lower().split(b"/") for name in names):
        print("lint-paths: unstage private files under _private/")
        return 1
    flags, paths = args[: args.index("--")], args[args.index("--") + 1 :]
    result = subprocess.run(
        ["git", "grep", *flags, "-InozP", HOME, "--", *paths, ":!src/ph_composer/vendor"],
        stdout=subprocess.PIPE,
        check=False,
    )
    if result.returncode != 0:
        return 0 if result.returncode == 1 else result.returncode
    failed = False
    remaining = result.stdout.decode(errors="replace")
    while remaining:
        path, number, rest = remaining.split("\0", 2)
        match, _, remaining = rest.partition("\n")
        if path.startswith(("tests/", "tools/hostkit/tests/")) and re.split(r"[/\\]", match)[-1] in SYNTHETIC:
            continue
        print(f"{path}:{number}: replace the home path with ~ or <repo>")
        failed = True
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
