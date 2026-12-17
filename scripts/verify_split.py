"""Check that a pure-refactor split lost no code.

Compares the multiset of non-blank lines of the original module(s) (taken from
git, default HEAD) with the current module and the new submodules. Lines that
disappeared are a bug until explained; added lines should only be glue
(require, aliases, exports, Bind/deps wiring).

Usage:
    python scripts/verify_split.py --orig src/server/Services/NPCService.luau \
        --new src/server/Services/NPCService.luau src/server/Services/NPC/*.luau
    python scripts/verify_split.py --orig A.luau --orig B.luau --new ... --rev HEAD~1
Exit code: 0 = no lost lines, 1 = some original lines are missing.
"""

from __future__ import annotations

import argparse
import glob
import subprocess
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def norm_lines(text: str) -> Counter:
    return Counter(ln.strip() for ln in text.splitlines() if ln.strip())


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--orig", action="append", required=True, help="original file path (read from git)")
    ap.add_argument("--new", nargs="+", required=True, help="current files (globs allowed)")
    ap.add_argument("--rev", default="HEAD")
    ap.add_argument("--show", type=int, default=40, help="max lines to print per section")
    a = ap.parse_args()

    orig = Counter()
    for p in a.orig:
        text = subprocess.run(
            ["git", "show", "{}:{}".format(a.rev, p.replace("\\", "/"))],
            cwd=ROOT, capture_output=True, text=True, encoding="utf-8", check=True,
        ).stdout
        orig += norm_lines(text)

    new = Counter()
    files = []
    for pattern in a.new:
        matched = glob.glob(str(ROOT / pattern)) or [str(ROOT / pattern)]
        files.extend(sorted(set(matched)))
    for f in dict.fromkeys(files):
        new += norm_lines(Path(f).read_text(encoding="utf-8"))

    lost = orig - new
    added = new - orig
    print("[SPLIT] orig {} lines, new {} lines ({} files); lost {}, added {}".format(
        sum(orig.values()), sum(new.values()), len(set(files)), sum(lost.values()), sum(added.values())))
    if lost:
        print("[LOST] original lines missing in new files:")
        for ln, c in list(lost.items())[: a.show]:
            print("  {}x {}".format(c, ln[:160]))
    if added:
        print("[ADDED] (should be glue only: require/aliases/exports/Bind):")
        for ln, c in list(added.items())[: a.show]:
            print("  {}x {}".format(c, ln[:160]))
        if len(added) > a.show:
            print("  ... +{} more distinct lines".format(len(added) - a.show))
    print("[RESULT] {}".format("OK: nothing lost" if not lost else "LOST LINES: explain each one"))
    return 1 if lost else 0


if __name__ == "__main__":
    sys.exit(main())
