"""Generate docs/CODEBASE_INDEX.md: line ranges of functions in large Luau files.

Shared by Antigravity and Claude Code: agents read this map first and then open
only the needed window (<= 150 lines) instead of reading 1-3k line modules.

Usage:
    python scripts/update_codebase_index.py          # rewrite the index
    python scripts/update_codebase_index.py --check  # exit 1 if the index is stale
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "src"
OUT = ROOT / "docs" / "CODEBASE_INDEX.md"

LARGE_FILE = 600  # files above this get a per-function map (also the module size limit)
MIN_LOCAL_LEN = 40  # local helpers shorter than this are omitted from the map
MIN_PUBLIC_LEN = 10  # short public wrappers/getters are omitted (grep finds them by name)
EXCLUDE = ("src/server/Vendor/",)

# Top-level (column 0) function starts. Public: function M.X / M:X. Local: local function X.
FUNC_RE = re.compile(r"^(local\s+)?function\s+([A-Za-z_][\w.:]*)\s*\(")
# Top-level function assigned to a table field: M.X = function(
ASSIGN_RE = re.compile(r"^([A-Za-z_][\w]*[.:][\w.:]+)\s*=\s*function\s*\(")
END_RE = re.compile(r"^end\b")

GROUPS = [
    ("Сервер — сервисы", "src/server/Services/"),
    ("Клиент — контроллеры", "src/client/Controllers/"),
    ("Shared", "src/shared/"),
    ("Точки входа", "src/"),
]


def scan(path: Path) -> tuple[int, list[tuple[str, int, int, bool]]]:
    lines = path.read_text(encoding="utf-8").splitlines()
    funcs: list[tuple[str, int, int, bool]] = []
    current: tuple[str, int, bool] | None = None
    for i, line in enumerate(lines, start=1):
        if current is None:
            m = FUNC_RE.match(line)
            if m:
                current = (m.group(2), i, m.group(1) is None)
                continue
            m = ASSIGN_RE.match(line)
            if m:
                current = (m.group(1), i, True)
                continue
        elif END_RE.match(line):
            name, start, public = current
            funcs.append((name, start, i, public))
            current = None
    return len(lines), funcs


def group_of(rel: str) -> str:
    for title, prefix in GROUPS:
        if rel.startswith(prefix):
            return title
    return GROUPS[-1][0]


def render() -> str:
    files = sorted(
        p for p in SRC.rglob("*.luau") if not any(p.as_posix().endswith(e) or e in p.relative_to(ROOT).as_posix() for e in EXCLUDE)
    )
    large: dict[str, list[str]] = {t: [] for t, _ in GROUPS}
    small: dict[str, list[str]] = {t: [] for t, _ in GROUPS}
    over_limit = 0
    total_lines = 0
    for path in files:
        rel = path.relative_to(ROOT).as_posix()
        count, funcs = scan(path)
        total_lines += count
        group = group_of(rel)
        if count <= LARGE_FILE:
            small[group].append("`{}` ({})".format(rel.split("/")[-1], count))
            continue
        over_limit += 1
        shown = [f for f in funcs if (f[2] - f[1] + 1) >= (MIN_PUBLIC_LEN if f[3] else MIN_LOCAL_LEN)]
        hidden = len(funcs) - len(shown)
        parts = []
        for name, start, end, public in shown:
            label = name if public else "~" + name
            parts.append("`{}` L{}–{}".format(label, start, end))
        if hidden:
            parts.append("+{} мелких".format(hidden))
        large[group].append("| `{}` | {} | {} |".format(rel, count, "; ".join(parts) or "—"))

    out = [
        "# Индекс кодовой базы (File & Line Map)",
        "",
        "> **Сгенерировано `python scripts/update_codebase_index.py` — не правь вручную.**",
        "> Открывай только нужный диапазон (`<= 150` строк). `~Name` — local-функция. Показаны публичные `>= {}` и local `>= {}` строк, остальные — «+N мелких» (ищи по имени).".format(MIN_PUBLIC_LEN, MIN_LOCAL_LEN),
        "> Назначение модулей и сигнатуры — `docs/ARCHITECTURE.md`. Вендорный `src/server/Vendor/` не индексируется.",
        "",
        "Всего: {} файлов, {} строк; превышают лимит {} строк: **{}**.".format(len(files), total_lines, LARGE_FILE, over_limit),
        "",
    ]
    for title, _ in GROUPS:
        if not large[title] and not small[title]:
            continue
        out.append("## " + title)
        out.append("")
        if large[title]:
            out.append("| Файл | Строк | Функции и диапазоны |")
            out.append("| --- | --- | --- |")
            out.extend(large[title])
            out.append("")
        if small[title]:
            out.append("Меньше {} строк (читать по grep сигнатур): {}.".format(LARGE_FILE, ", ".join(small[title])))
            out.append("")
    return "\n".join(out).rstrip() + "\n"


def main() -> int:
    text = render()
    if "--check" in sys.argv:
        current = OUT.read_text(encoding="utf-8") if OUT.exists() else ""
        if current != text:
            print("CODEBASE_INDEX.md is stale: run python scripts/update_codebase_index.py")
            return 1
        print("CODEBASE_INDEX.md is up to date")
        return 0
    OUT.write_text(text, encoding="utf-8", newline="\n")
    print("Wrote {} ({} lines)".format(OUT.relative_to(ROOT).as_posix(), text.count("\n")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
