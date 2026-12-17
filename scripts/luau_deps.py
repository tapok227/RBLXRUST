"""Dependency map of a Luau module's top-level declarations.

Lets an agent plan a module split WITHOUT reading the whole file: for every
top-level declaration it prints its line range, which other top-level names it
uses, and which top-level locals it reassigns (shared mutable state).

Usage:
    python scripts/luau_deps.py src/server/Services/NPCService.luau
    python scripts/luau_deps.py <file> --only buildGuardModel,stepRangedGuard   # subset
    python scripts/luau_deps.py <file> --users spawnNpcInternal                 # who uses a name

Heuristic (regex, not a parser): comments and string literals are stripped
before matching, identifiers are matched on word boundaries. Field access like
`x.name` is not counted as a use of top-level `name`.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

FUNC_LOCAL = re.compile(r"^local\s+function\s+([A-Za-z_]\w*)\s*\(")
FUNC_FIELD = re.compile(r"^function\s+([A-Za-z_]\w*)[.:]([A-Za-z_]\w*)\s*\(")
LOCAL_VAR = re.compile(r"^local\s+([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)\s*(?::[^=]*)?(=|$)")
TYPE_DECL = re.compile(r"^(?:export\s+)?type\s+([A-Za-z_]\w*)")
FIELD_ASSIGN = re.compile(r"^([A-Za-z_]\w*)\.([A-Za-z_]\w*)\s*=")
IDENT = re.compile(r"(?<![\w.:])([A-Za-z_]\w*)")
LONG_STR = re.compile(r"\[(=*)\[.*?\]\1\]", re.S)
SHORT_STR = re.compile(r"\"(?:\\.|[^\"\\])*\"|'(?:\\.|[^'\\])*'")


def strip_code(text: str) -> str:
    text = re.sub(r"--\[(=*)\[.*?\]\1\]", "", text, flags=re.S)
    text = LONG_STR.sub('""', text)
    out = []
    for line in text.split("\n"):
        line = SHORT_STR.sub('""', line)
        i = line.find("--")
        out.append(line[:i] if i >= 0 else line)
    return "\n".join(out)


def opener_depth(line: str) -> int:
    """Net open brackets on a line (for multi-line local tables / calls)."""
    return line.count("{") + line.count("(") - line.count("}") - line.count(")")


def parse(path: Path):
    raw = path.read_text(encoding="utf-8").split("\n")
    code = strip_code("\n".join(raw)).split("\n")
    decls = []  # (kind, name, start, end)
    i = 0
    n = len(code)
    while i < n:
        line = code[i]
        start = i + 1
        m = FUNC_LOCAL.match(line) or FUNC_FIELD.match(line)
        if m:
            name = m.group(1) if FUNC_LOCAL.match(line) else "{}.{}".format(m.group(1), m.group(2))
            j = i + 1
            while j < n and not re.match(r"^end\b", code[j]):
                j += 1
            decls.append(("fn", name, start, j + 1))
            i = j + 1
            continue
        m = TYPE_DECL.match(line)
        if m:
            depth = opener_depth(line)
            j = i
            while depth > 0 and j + 1 < n:
                j += 1
                depth += opener_depth(code[j])
            decls.append(("type", m.group(1), start, j + 1))
            i = j + 1
            continue
        m = LOCAL_VAR.match(line) or FIELD_ASSIGN.match(line)
        if m:
            if FIELD_ASSIGN.match(line) and not LOCAL_VAR.match(line):
                fm = FIELD_ASSIGN.match(line)
                names = ["{}.{}".format(fm.group(1), fm.group(2))]
                kind = "field"
            else:
                names = [x.strip() for x in m.group(1).split(",")]
                kind = "var"
            depth = opener_depth(line)
            j = i
            if "function" in line and depth <= 0 and re.search(r"=\s*function\s*\(", line):
                while j + 1 < n and not re.match(r"^end\b", code[j + 1]):
                    j += 1
                j += 1
            while depth > 0 and j + 1 < n:
                j += 1
                depth += opener_depth(code[j])
            for nm in names:
                decls.append((kind, nm, start, j + 1))
            i = j + 1
            continue
        i += 1
    return raw, code, decls


def short(name: str) -> str:
    return name.split(".")[-1] if "." in name else name


def analyze(path: Path):
    raw, code, decls = parse(path)
    locals_ = {d[1] for d in decls if d[0] in ("fn", "var", "type")}
    module_tables = {d[1].split(".")[0] for d in decls if "." in d[1]}
    result = []
    for kind, name, start, end in decls:
        body = "\n".join(code[start - 1 : end])
        uses, writes, fields = set(), set(), set()
        for m in IDENT.finditer(body):
            ident = m.group(1)
            if ident in locals_ and ident != name:
                uses.add(ident)
        for mt in module_tables:
            for m in re.finditer(r"(?<![\w.])" + re.escape(mt) + r"[.:]([A-Za-z_]\w*)", body):
                full = "{}.{}".format(mt, m.group(1))
                if full != name:
                    fields.add(full)
        if kind == "fn":
            inner = code[start : end - 1]
            declared_inside = set()
            for ln in inner:
                lm = re.match(r"^\s+local\s+(?:function\s+)?([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)", ln)
                if lm:
                    declared_inside.update(x.strip() for x in lm.group(1).split(","))
            for ln in inner:
                # `x = v`, `x[k] = v`, `x += 1`; skip table-constructor fields (`Name = v,`)
                wm = re.match(r"^\s+([A-Za-z_]\w*)\s*(\[[^\]]*\])?\s*(?:\+|-|\*|/|\.\.)?=(?!=)", ln)
                if not wm or ln.rstrip().endswith((",", ";", "{")):
                    continue
                if wm.group(1) in locals_ and wm.group(1) not in declared_inside:
                    writes.add(wm.group(1) + ("[]" if wm.group(2) else ""))
        result.append((kind, name, start, end, sorted(uses), sorted(fields), sorted(writes)))
    return raw, result


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not args:
        print(__doc__)
        return 2
    path = Path(args[0])
    only = None
    users_of = None
    for k, a in enumerate(sys.argv):
        if a == "--only" and k + 1 < len(sys.argv):
            only = set(sys.argv[k + 1].split(","))
        if a == "--users" and k + 1 < len(sys.argv):
            users_of = sys.argv[k + 1]
    if only:
        args = args[:1]
    raw, rows = analyze(path)

    if users_of:
        print("Users of `{}` in {}:".format(users_of, path.as_posix()))
        for kind, name, s, e, uses, fields, writes in rows:
            if users_of in uses or users_of in fields or any(w.rstrip("[]") == users_of for w in writes):
                tag = " (writes)" if any(w.rstrip("[]") == users_of for w in writes) else ""
                print("  {} L{}-{}{}".format(name, s, e, tag))
        return 0

    vars_ = [r for r in rows if r[0] in ("var", "type")]
    print("# {} ({} lines)".format(path.as_posix(), len(raw)))
    print()
    print("## Top-level locals and types")
    shared = {}
    for r in rows:
        for w in r[6]:
            shared.setdefault(w.rstrip("[]"), []).append((r[1], w.endswith("[]")))
    simple = []
    for kind, name, s, e, uses, fields, writes in vars_:
        if only and name not in only:
            continue
        mark = ""
        if name in shared:
            reassigned = [f for f, idx in shared[name] if not idx]
            mark = " **REASSIGNED by: {}**".format(", ".join(reassigned)) if reassigned else " (mutated by index)"
        span = "L{}".format(s) if s == e else "L{}-{}".format(s, e)
        simple.append("`{}` {}{}".format(name, span, mark))
    print("; ".join(simple))
    print()
    print("## Functions: range | uses top-level | module fields | writes top-level")
    for kind, name, s, e, uses, fields, writes in rows:
        if kind not in ("fn", "field"):
            continue
        if only and name not in only and short(name) not in only:
            continue
        line = "- `{}` L{}-{} ({})".format(name, s, e, e - s + 1)
        if uses:
            line += " | uses: " + ", ".join(uses)
        if fields:
            line += " | fields: " + ", ".join(fields)
        if writes:
            line += " | WRITES: " + ", ".join(writes)
        print(line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
