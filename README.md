<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="TokenLens Icon" />
</p>

<h1 align="center">TokenLens</h1>

<p align="center">
  <strong>A lightweight macOS menu bar app & local MCP server that turns your screen into clean, low-token structured text for AI (with optional <code>0–1000</code> coordinates).</strong>
</p>

<p align="center">
  <strong>English</strong> | <a href="README.ko.md">한국어</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/MCP-stdio%20JSON--RPC%202.0-10B981" alt="MCP Ready" />
  <img src="https://img.shields.io/badge/License-MIT-blue" alt="MIT License" />
</p>

<p align="center">
  <img src="assets/comparison.png" width="100%" alt="TokenLens Before and After Comparison: macOS Screenshot (~1,600 vision tokens) vs TokenLens OCR Output (~210 text tokens, -87%)" />
</p>

---

## Why TokenLens?

Sending full macOS screenshots to an LLM burns thousands of tokens and leaks unrelated background windows. **TokenLens** captures your active window (or full screen) natively on macOS using **ScreenCaptureKit**, runs 100% offline **Apple Vision OCR**, and formats the output into compact, section-structured text — with optional normalized `0–1000` top-left coordinates when UI positioning or region cropping is needed.

- **Zero external dependencies** — pure native Swift (`AppKit`, `Carbon`, `ScreenCaptureKit`, `Vision`, `ServiceManagement`).
- **One permission only** — requires only macOS *Screen & System Audio Recording* (no Accessibility permission required).
- **Works two ways** — instant 2-key menu bar shortcuts for humans **and** a built-in headless `--mcp` server for AI agents (Claude Desktop, Antigravity, Cursor, etc.).

---

## Features

### 1. Instant Global Shortcuts (Menu Bar App)
- **`Option + X`** (`⌥X`) — Capture the **active window**, run local OCR, and copy to clipboard *(customizable in `Shortcuts...`)*.
- **`Option + Z`** (`⌥Z`) — Capture the **full screen** (display under cursor), run local OCR, and copy to clipboard *(customizable in `Shortcuts...`)*.
- **Optional `[x,y]` Coordinates Toggle** — Off by default for minimal tokens; toggle **`Include Coordinates ([x,y])`** in the menu bar whenever you need `0–1000` UI coordinates.
- **Launch at Login** — Native `SMAppService.mainApp` toggle right in the menu bar.
- **One-Click MCP Command Copy** — Copies `/Applications/TokenLens.app/Contents/MacOS/TokenLens --mcp` directly to your clipboard.
- **No Dock Icon** — Lives quietly in the macOS menu bar (`LSUIElement = true`) with a non-activating floating HUD toast.

### 2. Token-Efficient Layout Post-Processing
- **UI Icon Noise Filtering** — Drops low-confidence hits and 1–2 character icon misrecognitions while preserving meaningful short labels (Korean characters, digits, button names).
- **Same-Line Merging & Optional Coordinates** — Groups horizontally aligned blocks using `" | "` for wide column gaps. Omits `[x,y]` coordinates by default to save ~15–25% more tokens; when enabled, uses compact `[x,y]` coordinates and skips redundant coords on wrapped body paragraphs.
- **Multi-Pane Separation + Table Protection** — Detects vertical gutters to separate `[Top]` / `[Left]` / `[Main]` / `[Right]` / `[Bottom]` sections without shredding row-aligned tables.
- **Heading Hierarchy** — Automatically marks larger heading lines with `# `.
- **Localized UI** — Automatically switches menu bar & HUD labels between English and Korean based on your macOS language.

Example output copied to clipboard (default minimal-token mode):
```text
[App: Safari | Window: GitHub]
[Top]
github.com

[Left]
Home
Pull requests
Issues

[Main]
# Build and ship software
Enter your email | Sign up for GitHub
```

### 3. Built-in Local MCP Server (`--mcp`)
Run the exact same app binary with `--mcp` to expose 5 stdio JSON-RPC 2.0 tools (all logs go strictly to `stderr`, never polluting `stdout`):

| Tool | Description |
| :--- | :--- |
| `list_windows` | Lists open normal app windows (`window_id`, `app_name`, `window_title`) in front-to-back Z-order. |
| `read_active_window` | Captures the frontmost window and returns structured OCR text (supports `diff: true`, `coords: true`, `section: "main"`). |
| `read_full_screen` | Captures the primary display and returns structured OCR text (supports `diff`, `coords`, `section`). |
| `read_window` | Captures a specific window by `window_id` and returns structured OCR text (supports `diff`, `coords`, `section`). |
| `capture_window_image` | On-demand visual inspection: captures a window (or a cropped `0–1000` `region`) as a compact resized JPEG when charts, colors, or UI states require pixels. |

#### What is Diff Mode (`diff: true`)?
When an AI agent watches the same window across multiple turns (for example, monitoring a terminal build, debugging a web app, or guiding you step-by-step), re-reading all 50 lines of the window every turn wastes tokens.

Think of it like showing a page of a book to your AI once, and then only mentioning **"here are the 2 new lines that just appeared"** on the next turn:

- **Turn 1 (`diff: true`)**: No previous snapshot exists yet → automatically returns the **full structured screen** (e.g., 29 lines / 1,660 chars).
- **Turn 2 (`diff: true`)**: Only a couple of lines changed → returns **only the added (`+`) and removed (`-`) lines** with their latest `[x, y]` coordinates (or a single `Diff: no changes` line if nothing changed — up to **~90% fewer tokens**):
  ```text
  [App: Terminal | Window: zsh | Diff: +2 / -1 lines]
  - [120, 620] Building...
  + [120, 620] Build failed (1 error)
  + [120, 650] Sources/App.swift:42: missing return
  ```
- **Scroll-safe & Auto-Fallback**: Compares by text so scrolling doesn't trigger false diffs, and if **more than 50% of the window changes** (such as switching tabs or opening a new page), it automatically falls back to a full snapshot.
- **Zero confusion for manual shortcuts**: Diff Mode is **MCP-only** for AI agents. Pressing `Option + X` or `Option + Z` manually **always** copies the full screen to your clipboard.

---

## Installation (Beginner-Friendly Guide)

### Step 1. Download & Copy to Applications
1. Go to the [Releases](https://github.com/choiminai/TokenLens/releases) page and download the latest **`TokenLens-*.dmg`**.
2. Double-click the downloaded `.dmg` file and drag **`TokenLens.app`** onto the **`Applications`** folder icon.

### Step 2. Allow First Launch (One-Time Setup)
Because TokenLens is a free, open-source app without a paid Apple Developer notarization ($99/yr), macOS blocks it the very first time you open it. You only need to run this safe one-line command once:

1. Press **`Command (⌘) + Space`** (Spotlight), type **`Terminal`**, and press **Enter**.
2. Copy and paste the line below into Terminal, then press **Enter**:
   ```bash
   xattr -cr /Applications/TokenLens.app
   ```
   *(Nothing prints when it succeeds — that's completely normal! You can now close Terminal.)*

### Step 3. Grant Screen Recording Permission & Start Using
1. Open **`TokenLens`** from your **Applications** folder (or Spotlight).
   - **No window or Dock icon will appear** — that's by design! Look at the **top-right menu bar** for the viewfinder icon (`[●]`).
2. Click the **TokenLens** menu bar icon → **`Open Screen Recording Settings...`**.
3. Turn ON the switch next to **`TokenLens`** (click **`Quit & Reopen`** if macOS prompts you, or quit from the menu bar and launch `TokenLens` again).
4. Done! Switch to any app and press **`Option + X`** (active window) or **`Option + Z`** (full screen), then paste (`⌘ + V`) anywhere.

### Troubleshooting / FAQ
- **Is the `xattr -cr` command safe?**
  Yes. It simply removes the macOS "downloaded from the internet" quarantine tag from `TokenLens.app`. The entire Swift source code is public in this repository and runs 100% offline using Apple's built-in Vision framework (zero network requests).
- **I launched TokenLens, but I don't see the menu bar icon (MacBook Pro notch).**
  If your menu bar has many icons, macOS may hide new icons behind the notch. Click a minimal app (like Desktop), find the TokenLens icon, then hold **`Command (⌘)` and drag** it further to the right so it stays permanently visible.
- **Shortcuts don't work after enabling permission.**
  macOS only applies Screen Recording permission after restarting the app. Click the menu bar icon → **Quit TokenLens**, then open `TokenLens` again from Applications.

---

## MCP Setup (Optional)

Add the following entry to your MCP client config (e.g., Antigravity `~/.gemini/config/mcp_config.json`, Claude Desktop, or Cursor):

```json
{
  "mcpServers": {
    "tokenlens": {
      "command": "/Applications/TokenLens.app/Contents/MacOS/TokenLens",
      "args": ["--mcp"]
    }
  }
}
```

> **Note on Permissions:** When an AI host app launches `TokenLens --mcp` as a child process, macOS requires **Screen & System Audio Recording** permission for the **host app** (e.g., Antigravity, Claude, Cursor) as well.

---

## Build from Source

Requires **macOS 14.0+** and **Xcode / Swift 6.0+**.

```bash
git clone https://github.com/choiminai/TokenLens.git
cd TokenLens

# Build release .app bundle (outputs build/TokenLens.app)
./scripts/build_app.sh

# Optionally create a distributable .dmg (outputs build/TokenLens-1.0.0.dmg)
./scripts/create_dmg.sh
```

---

## License

[MIT License](LICENSE) © 2026 choiminai
