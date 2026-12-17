# Типы Luau для проверки (`scripts/type_check.py`)

- `globalTypes.d.luau` — определения Roblox API для `luau-lsp` (источник: `https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.d.luau`, скачан 2026-12-17). Обновлять вместе с `luau-lsp` в `rokit.toml`, затем перепроверить `--update-baseline` только если число ошибок не выросло из-за кода.
- `baseline.json` — известные ошибки типов на момент подключения (241). Ключ: `файл | сообщение` без номера строки. Цель — уменьшать.
