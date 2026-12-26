<p align="center">
  <img src="docs/icon.png" width="112" height="112" alt="Sigla app icon" />
</p>

<h1 align="center">Sigla</h1>

<p align="center">
  A quiet, native Markdown scratchpad for macOS.<br />
  Zero Electron. Zero external dependencies. Zero network calls.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey.svg" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/built%20with-Swift%20%2B%20AppKit-orange.svg" alt="Swift and AppKit" />
</p>

---

Press a hotkey from anywhere, open a blank sheet, paste or write Markdown, and see it formatted right away. Toggle between the clean formatted view and raw Markdown syntax whenever you want, open as many windows as you need, and save `.md` files with persistent **Open Recent** history.

*Sigla* (Latin for the shorthand marks scribes used in manuscripts) is a companion to [Dictum](https://github.com/intelligencebyintent/dictum-public), our local-only push-to-talk dictation app for macOS.

## Screenshots

| Light Paper (Formatted) | Dark Ink (Formatted) |
| --- | --- |
| ![Sigla Formatted Light Paper](docs/screenshots/formatted-light.png) | ![Sigla Formatted Dark Ink](docs/screenshots/formatted-dark.png) |

<details>
<summary>Textual (Raw Markdown) view</summary>

![Sigla Textual View](docs/screenshots/textual-light.png)

</details>

## Features

- **Blank sheet on launch:** Opening Sigla opens a fresh window ready for typing or pasting Markdown immediately (also accepts drag-and-drop `.md` and `.txt` files).
- **Live Formatted view (TextKit 1):** New York serif headings, SF Pro body text, bold/italic/strikethrough, inline code chips, clickable links, accent-bar blockquotes, syntax-highlighted code cards, nested bullets, ordered lists, interactive task checkboxes, horizontal rules, and rendered GFM table cards (click a table to edit raw Markdown, click outside to render again).
- **Textual view (Raw Markdown):** Crisp monospace source view with softly dimmed `#`, `**`, `*`, `` ` ``, `>`, and table separator syntax markers.
- **Toggle anywhere:** macOS **View** menu (`⌘E`, `⌘1`, `⌘2`), the top-right **menu bar icon**, or the **`Textual | Formatted`** titlebar pill.
- **Multiple windows:** `⌘N`, the header `+` button, or **New Blank Window** in the menu bar icon menu.
- **Save & Open Recent history:** `⌘S` / `⇧⌘S` saves UTF-8 `.md` files (suggesting a filename from the first heading). Tracks up to 15 recently opened and saved files across **File > Open Recent**, the menu bar icon, and the window `⋯` menu, with duplicate-filename disambiguation, automatic cleanup of missing files, and **Clear Menu**.
- **Smart Copy & Export:** In **Formatted** view, `⌘C` (and the header **Copy** button) copies clean semantic HTML + RTF + stripped plain text so pasting into Substack, Google Docs, Gmail, Notion, or Word preserves headings, bold, italics, links, blockquotes, lists, code blocks, and tables without raw `#` or `**` symbols. In **Textual** view, copying outputs raw Markdown. You can also use `⌥⌘C` (Rich Text), `⇧⌥⌘C` (HTML), or **File > Export** for standalone HTML/PDF.
- **Global hotkey (`⌃⌥M`):** Opens a blank Markdown sheet from any app via Carbon `RegisterEventHotKey`, with no Accessibility permission required. Customizable in **Settings** (`⌘,`), along with appearance (`Match System` / `Light Paper` / `Dark Ink`), menu bar icon visibility, and optional Launch at Login.

## Privacy

Everything runs locally on your Mac. Sigla has no external packages, no accounts, no analytics, no telemetry, and no update checks. It only opens an external URL if you click a link inside a document (restricted to `http://`, `https://`, and `mailto:`). Exported HTML sanitizes link schemes as well.

## Keyboard Shortcuts

| Action | Shortcut |
| --- | --- |
| New Blank Window (global) | `⌃⌥M` (customizable in Settings) |
| New Blank Window (in app) | `⌘N` |
| Toggle Formatted / Textual | `⌘E` |
| Formatted / Textual directly | `⌘1` / `⌘2` |
| Save / Save As | `⌘S` / `⇧⌘S` |
| Open | `⌘O` |
| Copy as Rich Text / HTML | `⌥⌘C` / `⇧⌥⌘C` |
| Larger / Smaller / Actual Text | `⌘+` / `⌘-` / `⌘0` |
| Settings & Hotkey | `⌘,` |

## Build From Source

Requires macOS 14+ and Xcode Command Line Tools (`xcode-select --install`). No full Xcode install needed.

```bash
git clone https://github.com/intelligencebyintent/sigla.git
cd sigla
swift test
./scripts/build_app.sh
```

Then install the built bundle:

```bash
ditto build/Sigla.app "$HOME/Applications/Sigla.app"
open -a "$HOME/Applications/Sigla.app"
```

Because you build and ad-hoc sign Sigla locally, macOS Gatekeeper does not quarantine it.

## Scope & Status

Sigla is a small, single-purpose personal utility (~728 KB release binary) kept intentionally minimal. It is shared under the MIT License as-is, without a formal roadmap or promise of new features.

## License

[MIT License](LICENSE) &copy; 2026 Intelligence by Intent
