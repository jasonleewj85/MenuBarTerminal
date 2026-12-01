<p align="center">
  <img src="assets/app-icon.png" width="96" height="96" alt="Mini Terminal App Icon" />
</p>

<h1 align="center">Mini Terminal (MenuBarTerminal)</h1>

<p align="center">
  A native macOS Menu Bar Terminal inspired by Apple's Control Center design, built with SwiftUI, AppKit, and <a href="https://github.com/migueldeicaza/SwiftTerm">SwiftTerm</a>.
</p>

<p align="center">
  <img src="assets/screenshot.png" width="780" alt="Mini Terminal Screenshot" />
</p>

## Download

Download the pre-built macOS (Apple Silicon) installer:

- **[Download MiniTerminal.dmg (v1.0.0)](https://github.com/jasonleewj85/MenuBarTerminal/releases/latest/download/MiniTerminal.dmg)** *(also available in [`dist/MiniTerminal.dmg`](dist/MiniTerminal.dmg))*

1. Open `MiniTerminal.dmg` and drag **MiniTerminal.app** into **Applications**.
2. Because the app is ad-hoc signed (not notarized with a paid Apple Developer ID), run this once in Terminal to clear the macOS quarantine flag:
   ```bash
   xattr -cr /Applications/MiniTerminal.app
   ```
3. Launch **Mini Terminal** from Applications (or Spotlight) and press **`⌃~`** anytime to toggle it.

## Features

- **Native Control Center Aesthetic**: 20pt continuous squircle translucent glass popover with native menu bar icon sizing and locked native highlight state while open.
- **Full Interactive Terminal**: Powered by SwiftTerm with a full interactive login `zsh` shell, 256-color ANSI support, native text selection highlighting, right-click context menu (Copy, Paste, Select All, Search Google, Clear Screen), and standard macOS shortcuts (`⌘C`, `⌘V`, `⌘A`).
- **Multi-Tab Workspace**: Create and close tabs with dynamic sequential numbering and real-time command status indicators (idle, running, success, failed).
- **Global Quake-Style Hotkey (`⌃~`)**: Press `Control + ~` (`⌃ + \``) anywhere on macOS to toggle the terminal instantly—even over full-screen apps.
- **1-Click Port Killer Inspector (`Ports`)**: View active listening TCP ports with process names and PIDs, and kill stuck ports with one click or by entering a port number directly.
- **Customizable Quick Action Chips (`+ Add`)**: Save frequently used one-liner commands to persistent quick action chips; right-click any chip to run or delete it.
- **27 Selectable Menu Bar Icons**: Switch between developer-focused SF Symbols directly from the in-app picker.
- **No Paid Developer Certificate Required**: Builds and ad-hoc signs locally via `codesign --sign -`.

## Requirements

- macOS 13.0 (Ventura) or later
- Xcode / Swift 5.9+ (for building from source)

## Build & Run

```bash
./build.sh
open MiniTerminal.app
```

`build.sh` compiles the release binary with SwiftPM, packages `MiniTerminal.app` with `Info.plist` and `AppIcon.icns`, and applies an ad-hoc signature.

### Regenerating the App Icon (Optional)

```bash
swift generate_icon.swift
iconutil -c icns AppIcon.iconset -o AppIcon.icns
```

## Running on Another Mac

Because `MiniTerminal.app` is ad-hoc signed rather than notarized with an Apple Developer ID, macOS Gatekeeper may quarantine the app after downloading. On the target Mac, copy `MiniTerminal.app` to `/Applications` and run once:

```bash
xattr -cr /Applications/MiniTerminal.app
```
