# Mac Volume Scroll

**Volume Scroll** is a lightweight, native macOS menu bar utility that lets you adjust system volume by scrolling anywhere along your **Dock** or **Menu Bar**.

<p align="center">
  <img src="assets/screenshot.png" alt="Volume Scroll menu bar dropdown" width="500" />
</p>

## Features

- **Scroll on the Dock** — Works with bottom, left, or right Dock placement, auto-hide, resizing, and multiple displays. Choose between **Dock Bar Only** or **Full Dock Edge**.
- **Scroll on the Menu Bar** — Optional toggle to adjust volume by scrolling anywhere along the top menu bar.
- **Live Volume Percentage in Menu Bar** — Displays a dynamic speaker icon + monospaced volume percentage that stays in sync even when you change volume with keyboard keys or Control Center.
- **Floating Volume HUD** — Translucent capsule HUD appears near the Dock or Menu Bar when scrolling (optional).
- **Smooth Trackpad & Mouse Wheel Support** — Handles both discrete scroll wheel notches and continuous trackpad gestures (with momentum filtering so flicks don't overshoot) plus customizable sensitivity and scroll direction inversion.
- **Zero Dependencies** — Pure Swift (`Cocoa`, `CoreAudio`, `AudioToolbox`, `ApplicationServices`, `ServiceManagement`).

## Download & Install (Releases)

1. Download the latest `Volume-Scroll-<version>.dmg` from the [Releases](https://github.com/NickLeDonne/Mac-Volume-Scroll/releases) page (Universal binary — works on both Apple Silicon and Intel Macs, macOS 13+).
2. Open the `.dmg` and drag **Volume Scroll** into your **Applications** folder.
3. Launch **Volume Scroll** from Applications.
   - *Note:* Because the app is ad-hoc signed (not notarized with an Apple Developer ID), macOS may warn that it's from an unidentified developer on first launch. Either **Right-click → Open** in Applications, or run:
     ```bash
     xattr -cr "/Applications/Volume Scroll.app"
     ```

## Build from Source

Requires macOS 13+ and Xcode Command Line Tools (`swiftc`).

```bash
git clone https://github.com/NickLeDonne/Mac-Volume-Scroll.git
cd Mac-Volume-Scroll
./build.sh --install
open "/Applications/Volume Scroll.app"
```

To build without installing into `/Applications`:

```bash
./build.sh
open "build/Volume Scroll.app"
```

To package a Universal `.dmg` for GitHub Releases:

```bash
./package-dmg.sh
```

The resulting `.dmg` will be created in `dist/Volume-Scroll-<version>.dmg`.

## Permissions

On first launch, macOS will prompt for **Accessibility** permission (`System Settings → Privacy & Security → Accessibility`). This is required to read the Dock's position and intercept scroll events over the Dock and Menu Bar. Once enabled, **Volume Scroll** activates automatically without needing a restart.

## License

MIT
