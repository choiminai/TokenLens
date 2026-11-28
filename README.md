<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="TokenLens Icon" />
</p>

<h1 align="center">TokenLens</h1>

<p align="center">
  <strong>A lightweight macOS menu bar app & local MCP server that turns your screen into clean, low-token text with <code>0–1000</code> coordinates for AI.</strong>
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

---

## Why TokenLens?

Sending full Retina screenshots to an LLM burns thousands of tokens and leaks unrelated background windows. **TokenLens** captures your active window (or full screen) natively on macOS using **ScreenCaptureKit**, runs 100% offline **Apple Vision OCR**, and formats the output into compact, structured text with normalized `0–1000` top-left coordinates.

- **Zero external dependencies** — pure native Swift (`AppKit`, `Carbon`, `ScreenCaptureKit`, `Vision`, `ServiceManagement`).
- **One permission only** — requires only macOS *Screen & System Audio Recording* (no Accessibility permission required).
- **Works two ways** — instant 2-key menu bar shortcuts for humans **and** a built-in headless `--mcp` server for AI agents (Claude Desktop, Antigravity, Cursor, etc.).

---

## Features

### 1. Instant Global Shortcuts (Menu Bar App)
- **`Option + X`** (`⌥X`) — Capture the **active window**, run local OCR, and copy to clipboard.
- **`Option + Z`** (`⌥Z`) — Capture the **full screen** (display under cursor), run local OCR, and copy to clipboard.
- **Launch at Login** — Native `SMAppService.mainApp` toggle right in the menu bar.
- **One-Click MCP Command Copy** — Copies `/Applications/TokenLens.app/Contents/MacOS/TokenLens --mcp` directly to your clipboard.
- **No Dock Icon** — Lives quietly in the macOS menu bar (`LSUIElement = true`) with a non-activating floating HUD toast.

### 2. Token-Efficient Layout Post-Processing
- **UI Icon Noise Filtering** — Drops low-confidence hits and 1–2 character icon misrecognitions while preserving meaningful short labels (Korean characters, digits, button names).
- **Same-Line Merging** — Groups horizontally aligned blocks, keeps a single leftmost `[x, y]` coordinate per row, and uses `" | "` for wide column gaps.
- **Multi-Pane Separation + Table Protection** — Detects vertical gutters to separate `[Top]` / `[Left]` / `[Main]` / `[Right]` / `[Bottom]` sections without shredding row-aligned tables.
- **Heading Hierarchy** — Automatically marks larger heading lines with `# `.
- **Localized UI** — Automatically switches menu bar & HUD labels between English and Korean based on your macOS language.

Example output copied to clipboard:
```text
[App: Safari | Window: GitHub]
[Top]
[545, 29] github.com

[Left]
[91, 140] Home
[100, 172] Pull requests
[85, 204] Issues

[Main]
[499, 250] # Build and ship software
[286, 424] Enter your email | Sign up for GitHub
```

### 3. Built-in Local MCP Server (`--mcp`)
Run the exact same app binary with `--mcp` to expose 5 stdio JSON-RPC 2.0 tools (all logs go strictly to `stderr`, never polluting `stdout`):

| Tool | Description |
| :--- | :--- |
| `list_windows` | Lists open normal app windows (`window_id`, `app_name`, `window_title`) in front-to-back Z-order. |
| `read_active_window` | Captures the frontmost window and returns structured OCR text + `0–1000` coordinates. |
| `read_full_screen` | Captures the primary display and returns structured OCR text + `0–1000` coordinates. |
| `read_window` | Captures a specific window by `window_id` and returns structured OCR text + coordinates. |
| `capture_window_image` | On-demand visual inspection: captures a window (or a cropped `0–1000` `region`) as a compact resized JPEG when charts, colors, or UI states require pixels. |

---

## Installation

### Download Release (`.dmg`)
1. Download the latest **`TokenLens-*.dmg`** from [Releases](https://github.com/choiminai/TokenLens/releases).
2. Open the `.dmg` and drag **`TokenLens.app`** into **`Applications`**.
3. Because this free open-source build is not notarized with a paid Apple Developer ID, clear the quarantine attribute once in Terminal before opening:
   ```bash
   xattr -cr /Applications/TokenLens.app
   ```
4. Launch **TokenLens** from Applications, click the menu bar icon → **`Open Screen Recording Settings...`**, enable **TokenLens**, and relaunch the app.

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
