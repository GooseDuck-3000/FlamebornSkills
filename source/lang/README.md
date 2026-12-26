# Translating Flameborn Skills

Thank you for helping. Each file here is one language, the ones Enshrouded itself offers:

| File | Language | File | Language |
|---|---|---|---|
| `de-de.json` | Deutsch | `ko-kr.json` | 한국어 |
| `fr-fr.json` | Français | `pt-br.json` | Português (Brasil) |
| `it-it.json` | Italiano | `th-th.json` | ไทย |
| `es-es.json` | Español | `tr-tr.json` | Türkçe |
| `ru-ru.json` | Русский | `zh-cn.json` | 简体中文 |
| `pl-pl.json` | Polski | `zh-tw.json` | 繁體中文 |
| `ja-jp.json` | 日本語 | `uk-ua.json` | Українська |

## How to translate

Open your language's file in any text editor (one that saves UTF-8, such as Notepad, Notepad++ or VS Code). Every text of
the mod is listed with its English (`en`) and an empty `text`. Write your translation into `text`, and change nothing else:

```json
"node:momentum": {
  "name": { "en": "Momentum", "text": "Schwung" },
  "description": { "en": "Each consecutive <b>hit</b> increases your damage by <b>2%%</b> ...", "text": "" }
}
```

- `node:...` is a skill in the skill tree (its name, its description, and `per_level`: the line for each level), `buff:...` an
  effect shown on the player or an enemy, `vanilla:...` a skill of the game whose text the mod changes.
- **Leave a text empty** if you are not sure: the game shows the English there. A file can be translated a part at a time.
- **Keep the markers exactly as in the English**, as many of each:
  - `%k`: the game puts a number there (keep it where it fits your sentence),
  - `%%`: a percent sign (write `%%`, never a single `%`),
  - `<b>` and `</b>`: bold text (keep them around the same words),
  - line breaks (`\n`).
  A translation with a different count is left out of the mod (the English shows), so a slip never breaks a tooltip.
- **Quotes inside a text** are written `\"`.
- Add your name to `"credits"` if you like: `"credits": ["Your Name"]`.

## Flags

- `"machine": true`: a machine translation. If you correct it, delete the flag (and its comma), so it is never replaced.
- `"stale": true`: the English changed since this was translated. Check the text against the new English, update it if
  needed, and delete the flag.

## Sending it in

Send the file back: on the mod's GitHub page (an issue with the file attached, or a pull request) or on its Nexus Mods page.
The next version of the mod carries it.

You never need to add or remove entries: each new version of the mod brings the files up to date with its texts, and keeps
every translation you wrote.
