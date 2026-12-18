"""Luau type check (luau-lsp analyze) with a baseline of known errors.

The project had ~240 type errors when the check was introduced. Fixing them is
separate work, so the check fails only on NEW errors: a (file, message) pair
that is not in types/baseline.json or appears more times than recorded.
Line numbers are not part of the key, so moving code does not trip it.

Usage:
    python scripts/type_check.py                    # compare with baseline (exit 1 on new errors)
    python scripts/type_check.py --update-baseline  # accept the current state (after fixing errors)
    python scripts/type_check.py --all              # list every current error (capped, see --max)
    python scripts/type_check.py --summary          # error counts per file and per message (compact)
    python scripts/type_check.py --all --file Raid  # only files whose path contains "Raid"
    python scripts/type_check.py --analyze X.luau   # analyze any file(s), e.g. a scratch spike
Options: --file <substr> (repeatable) filters --all/--summary; --max <n> caps --all (default 60).
Never call luau-lsp directly: this script already passes sourcemap, defs and ignores.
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
# Files outside the sourcemap (scratch spikes) print without the "[Instance]" part.
ANY_RE = re.compile(r"^(?P<path>.+?\.luau)(?: \[[^\]]*\])?\((?P<line>\d+),(?P<col>\d+)\): (?P<kind>\w+): (?P<msg>.*)$")
ERR_RE = re.compile(r"^(?P<path>.+?\.luau) \[[^\]]*\]\((?P<line>\d+),(?P<col>\d+)\): (?P<kind>\w+): (?P<msg>.*)$")


def tool(name: str) -> str:
    rokit = Path(os.environ.get("USERPROFILE", "~")).expanduser() / ".rokit" / "bin" / (name + ".exe")
    return str(rokit) if rokit.exists() else name


def run(targets: list[str] | None = None) -> list[tuple[str, int, str]]:
    subprocess.run([tool("rojo"), "sourcemap", "default.project.json", "-o", "sourcemap.json"],
                   cwd=ROOT, check=True, capture_output=True)
    proc = subprocess.run(
        [tool("luau-lsp"), "analyze", "--platform=roblox", "--sourcemap=sourcemap.json",
         "--defs=" + DEFS.relative_to(ROOT).as_posix(), "--ignore=src/server/Vendor/**"] + (targets or ["src"]),
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    errors = []
    for raw in (proc.stdout + "\n" + proc.stderr).splitlines():
        m = (ANY_RE if targets else ERR_RE).match(raw.strip())
        if not m:
            # --analyze: keep the rest of a multi-line message (baseline keys use only the first line)
            if targets and errors and raw.strip() and not raw.startswith("["):
                r, ln, msg = errors[-1]
                errors[-1] = (r, ln, msg + " " + raw.strip())
            continue
        path = m.group("path").replace("\\", "/")
        idx = path.lower().find("/src/")
        rel = path[idx + 1:] if idx >= 0 else path
        msg = "{}: {}".format(m.group("kind"), m.group("msg").strip())
        errors.append((rel, int(m.group("line")), msg))
    return errors


def key(rel: str, msg: str) -> str:
    return "{} | {}".format(rel, msg[:200])


def opt_values(name: str) -> list[str]:
    args = sys.argv[1:]
    return [args[i + 1] for i, a in enumerate(args[:-1]) if a == name]


def print_summary(errors: list[tuple[str, int, str]]) -> None:
    by_file = Counter(r for r, _, _ in errors)
    by_msg = Counter(m[:110] for _, _, m in errors)
    print("[TYPES] {} errors in {} files".format(len(errors), len(by_file)))
    for r, n in by_file.most_common():
        print("  {:3d} {}".format(n, r))
    print("Top messages:")
    for m, n in by_msg.most_common(15):
        print("  {:3d} {}".format(n, m))


def main() -> int:
    if not DEFS.exists():
        print("[TYPES] missing types/globalTypes.d.luau")
        return 1
    if "--analyze" in sys.argv:
        targets = sys.argv[sys.argv.index("--analyze") + 1:]
        found = run(targets)
        for r, ln, m in found:
            print("{}:{}: {}".format(r, ln, m[:600]))
        print("[TYPES] {} errors".format(len(found)))
        return 1 if found else 0
    errors = run()
    current = Counter(key(r, m) for r, _, m in errors)

    filters = opt_values("--file")
    shown_errors = [e for e in errors if not filters or any(f.lower() in e[0].lower() for f in filters)]
    if "--summary" in sys.argv:
        print_summary(shown_errors)
    if "--all" in sys.argv:
        cap = int((opt_values("--max") or ["60"])[0])
        for r, ln, m in shown_errors[:cap]:
            print("{}:{}: {}".format(r, ln, m[:200]))
        if len(shown_errors) > cap:
            print("... {} more (narrow with --file or raise --max)".format(len(shown_errors) - cap))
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
