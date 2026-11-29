# POWERNET v3

[![npm](https://img.shields.io/npm/v/@mgp-studios/powernet?label=npm&color=cb0000)](https://www.npmjs.com/package/@mgp-studios/powernet)
[![crates.io](https://img.shields.io/crates/v/powernet?label=crates.io&color=orange)](https://crates.io/crates/powernet)
[![author](https://img.shields.io/badge/author-MGP%20STUDIOS%20BY%20gosha244-blue)](https://github.com/MGP-STUDIOS/powernet)
[![PowerShell](https://img.shields.io/badge/powershell-5.1-blue)](https://learn.microsoft.com/powershell/)
[![Node](https://img.shields.io/badge/node-%3E%3D20-green)](https://nodejs.org/)

**POWERNET v3** — Full Browser for AI Agents: parallel isolated Edge/Chrome sessions via CDP, MCP for agents, SSE viewer for humans. Rust daemon `powernetd` + thin Node clients. Author **MGP STUDIOS BY gosha244**.

## Install

```powershell
# npm (Node 20+)
npm i -g @mgp-studios/powernet
# or local
npm i @mgp-studios/powernet

# cargo (Rust)
cargo install powernet
# daemon binary is `powernetd`
powernetd --help
```

> Compat: `POWERNET.ps1` shim still works standalone without `powernetd` (fallback to local Edge CDP).

## Quick start

```
cd "C:\Users\GeGubarenkov\Desktop\POWERSHELL NET"
.\POWERNET https://example.com          # open site in Edge (GUI)
.\POWERNET --action info                # get current page info
.\POWERNET --action dom                 # get HTML
.\POWERNET --action text                # get readable text
.\POWERNET --action click --selector "button"
.\POWERNET --action type --selector "#email" --text "user@test.com"
.\POWERNET --action errors              # JS errors + console logs
.\POWERNET --action cookies             # browser cookies
.\POWERNET --action screenshot --path C:\Temp\page.png
.\POWERNET --action stop                # close Edge
```

## How AI (opencode) uses it

1. Run `.\POWERNET http://localhost:3000` to open your dev server
2. Then test it step by step:

```powershell
# Check page loaded
.\POWERNET --action info

# Fill a form
.\POWERNET --action type --selector "#name" --text "Test User"
.\POWERNET --action type --selector "#email" --text "test@test.com"
.\POWERNET --action click --selector "button[type=submit]"

# Wait and verify
.\POWERNET --action wait
.\POWERNET --action text
.\POWERNET --action errors

# Screenshot
.\POWERNET --action screenshot --path C:\Temp\result.png
```

## Commands

| Action | Parameters | Description |
|--------|-----------|-------------|
| `info` | — | URL, title, readyState |
| `open` | `--url URL` | Navigate to URL |
| `click` | `--selector CSS` | Click element |
| `type` | `--selector CSS --text "..."` | Type into input |
| `js` | `--script "..."` | Execute JS |
| `dom` | — | Get full HTML |
| `text` | — | Readable text + links |
| `wait` | `[--timeout N]` | Wait for page to load |
| `errors` | — | JS errors + console + network |
| `cookies` | — | All browser cookies |
| `screenshot` | `--path FILE` | Save PNG screenshot |
| `stop` | — | Close Edge |

Options: `--port N` (CDP port, default 9223), `--no-start` (don't start Edge), `--clean` (clear profile)

## Headless mode (v1 compat)

```
.\POWERNET https://example.com --text
.\POWERNET https://example.com --json
.\POWERNET https://example.com --screenshot C:\Temp\page.png
```

## Requirements

- Windows 10/11, PowerShell 5.1
- Microsoft Edge (pre-installed)
