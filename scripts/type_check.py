"""Luau type check (luau-lsp analyze) with a baseline of known errors.

The project had ~240 type errors when the check was introduced. Fixing them is
separate work, so the check fails only on NEW errors: a (file, message) pair
that is not in types/baseline.json or appears more times than recorded.
Line numbers are not part of the key, so moving code does not trip it.

Usage:
    python scripts/type_check.py                    # compare with baseline (exit 1 on new errors)
    python scripts/type_check.py --update-baseline  # accept the current state (after fixing errors)
    python scripts/type_check.py --all              # list every current error
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASELINE = ROOT / "types" / "baseline.json"
DEFS = ROOT / "types" / "globalTypes.d.luau"
ERR_RE = re.compile(r"^(?P<path>.+?\.luau) \[[^\]]*\]\((?P<line>\d+),(?P<col>\d+)\): (?P<kind>\w+): (?P<msg>.*)$")


def tool(name: str) -> str:
    rokit = Path(os.environ.get("USERPROFILE", "~")).expanduser() / ".rokit" / "bin" / (name + ".exe")
    return str(rokit) if rokit.exists() else name


def run() -> list[tuple[str, int, str]]:
    subprocess.run([tool("rojo"), "sourcemap", "default.project.json", "-o", "sourcemap.json"],
                   cwd=ROOT, check=True, capture_output=True)
    proc = subprocess.run(
        [tool("luau-lsp"), "analyze", "--platform=roblox", "--sourcemap=sourcemap.json",
         "--defs=" + DEFS.relative_to(ROOT).as_posix(), "--ignore=src/server/Vendor/**", "src"],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    errors = []
    for raw in (proc.stdout + "\n" + proc.stderr).splitlines():
        m = ERR_RE.match(raw.strip())
        if not m:
            continue
        path = m.group("path").replace("\\", "/")
        idx = path.lower().find("/src/")
        rel = path[idx + 1:] if idx >= 0 else path
        msg = "{}: {}".format(m.group("kind"), m.group("msg").strip())
        errors.append((rel, int(m.group("line")), msg))
    return errors


def key(rel: str, msg: str) -> str:
    return "{} | {}".format(rel, msg[:200])


def main() -> int:
    if not DEFS.exists():
        print("[TYPES] missing types/globalTypes.d.luau")
        return 1
    errors = run()
    current = Counter(key(r, m) for r, _, m in errors)

    if "--all" in sys.argv:
        for r, ln, m in errors:
            print("{}:{}: {}".format(r, ln, m[:200]))
    if "--update-baseline" in sys.argv:
        BASELINE.write_text(json.dumps(dict(sorted(current.items())), ensure_ascii=False, indent=1) + "\n",
                            encoding="utf-8", newline="\n")
        print("[TYPES] baseline updated: {} errors".format(sum(current.values())))
        return 0

    base = Counter(json.loads(BASELINE.read_text(encoding="utf-8"))) if BASELINE.exists() else Counter()
    new = current - base
    fixed = sum((base - current).values())
    if not new:
        tail = "; fixed vs baseline: {} (run --update-baseline)".format(fixed) if fixed else ""
        print("[TYPES] OK: no new errors ({} known in baseline){}".format(sum(current.values()), tail))
        return 0
    new_keys = set(new)
    print("[TYPES] {} NEW type errors:".format(sum(new.values())))
    shown = 0
    for r, ln, m in errors:
        if key(r, m) in new_keys and shown < 30:
            print("  {}:{}: {}".format(r, ln, m[:200]))
            shown += 1
    return 1


if __name__ == "__main__":
    sys.exit(main())
