# Hikari

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](https://github.com/Hikari-wallpapers/hikari-macos)
[![Swift 6](https://img.shields.io/badge/Swift-6%20(v5%20mode)-F05138?logo=swift&logoColor=white)](https://swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**Hikari** is a native, low-overhead macOS live wallpaper engine built with SwiftUI, AppKit, AVFoundation, Core Image, Metal, ScreenCaptureKit, WebKit, and Sparkle 2 auto-updates.

## Highlights

- **Shared Hardware Decoder** — 1 `AVQueuePlayer` + `AVPlayerLooper` per unique video URL across all displays (cuts GPU/CPU/RAM usage 2–3×).
- **9 Procedural Metal Shaders (60/120 fps)** — Aurora, Liquid Silk, Starfield, Nebula Drift, Rain on Glass, Ocean Caustics, Fireflies, Cyber Grid, and Minimal Waves with cursor-reactive `u.mouse` and native `ColorPicker` controls.
- **Universal Media** — MP4/MOV/M4V video, animated GIF/WebP/APNG (auto-converted to H.264 MP4), static images with Ken Burns motion, and HTML5/Three.js web wallpapers via `WKWebView`.
- **Smart Energy & Auto-Pause** — per-display fullscreen occlusion, excluded apps list, battery / Low Power Mode / Thermal State protection, and automatic Core Image filter bypass on battery.
- **Live Preview 2.0 & Effects** — interactive preview with draggable split-screen Before/After slider, dimming, blur, saturation, brightness, contrast, vignette, temperature/warmth, hue shift, tint overlay, and custom presets.
- **System Audio Visualizer** — reacts to system audio output via `ScreenCaptureKit` (no microphone needed) with graceful `AVAudioEngine` fallback.
- **Transition Engine** — Crossfade, Dip to Black, Zoom Blur, Slide, and Wipe transitions with race-condition protection.
- **Playlists 2.0 & Day Schedule** — drag-and-drop queue reordering, custom intervals, wake triggers, per-display playlists, and solar-aware Morning / Day / Sunset / Night automation.
- **Portable `.hikaripack` & Monitor Profiles** — share self-contained wallpaper packs and automatically remember setups for laptop vs external monitors.
- **Companion Screen Saver** — `scripts/build-screensaver.sh` compiles `HikariScreenSaver.saver` using the same Metal shaders.
- **macOS Integration** — `MenuBarExtra` popover, Carbon global hotkeys (with interactive key recorder!), `AppIntents` Shortcuts, `hikari://` URL scheme, Mission Control / Spaces static frame sync, and RU / EN localization.
- **Sparkle 2 Auto-Updates** — built-in updater powered by `appcast.xml` + EdDSA signing.

## Build & Install

```bash
git clone https://github.com/Hikari-wallpapers/hikari-macos.git
cd hikari-macos

swift test
./scripts/build-app.sh
./scripts/package-dmg.sh 1.2.0
./scripts/build-screensaver.sh
```

Copy `Hikari.app` to `/Applications/Hikari.app` to enable Launch at Login (`SMAppService`).

## URL Scheme (`hikari://`)

- `hikari://pause`, `hikari://resume`, `hikari://toggle`
- `hikari://next`, `hikari://shuffle`
- `hikari://mute`, `hikari://unmute`, `hikari://clean`
- `hikari://set?name=Aurora` or `hikari://set?id=<UUID>`
- `hikari://playlist?name=Night` or `hikari://playlist?action=stop`
- `hikari://preset?name=original|focus|night|cinema`

## Auto-Updates (Sparkle 2)

1. Generate an EdDSA keypair using Sparkle's `generate_keys` tool (keep the private key in your macOS Keychain or GitHub Secrets, never in Git).
2. Put your public key into `SPARKLE_PUBLIC_KEY` (passed into `Info.plist` as `SUPublicEDKey` by `scripts/build-app.sh`).
3. Set `SUFeedURL` to your hosted `appcast.xml` URL (e.g. GitHub Pages or Releases).
4. Run `.github/workflows/release.yml` on a `v*` tag or use `scripts/generate-appcast.sh`.

## Companion Catalog Repository

The open-source online catalog lives in the separate sibling repo **`hikari-catalog/`** (ignored by the main repo's `.gitignore`).

## License

[MIT](LICENSE)
