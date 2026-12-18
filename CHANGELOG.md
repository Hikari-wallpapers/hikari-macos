# Changelog

All notable changes to Hikari are documented in this file.

## [1.2.0] - 2026-12-19

### Added
- **Sparkle 2 Auto-Updates** (`SPUStandardUpdaterController`) wired into Settings & Menu Bar with `appcast.xml`, EdDSA signing helper, and GitHub Actions release pipeline.
- **Open-source readiness**: MIT `LICENSE`, `README.md`, `CONTRIBUTING.md`, `SECURITY.md`, CI/Release workflows, and companion **`hikari-catalog/`** repository.
- **Complete RU / EN localization parity** across all enums, menus, sheets, and `AppIntents`.
- **Interactive Global Hotkey Recorder** with live key capture, conflict detection, and Reset to Defaults.
- **System Audio Loopback (`ScreenCaptureKit`)** option in `AudioAnalyzerService` so the visualizer reacts directly to system audio (Spotify / Apple Music / browser) without requiring the microphone, with automatic fallback.
- **Live Preview 2.0**: draggable split-screen Before/After slider, accurate Core Image temperature/warmth preview, and optional live animated preview mode.
- **Metal Shaders 2.0**: 5 new procedural shaders (*Rain on Glass*, *Ocean Caustics*, *Fireflies*, *Cyber Grid*, *Minimal Waves*) — 9 total shaders, cursor-reactive `u.mouse` uniform, native `ColorPicker` editor with live mini shader preview, and real Metal offscreen snapshot rendering for thumbnails / Mission Control.
- **Video Trimmer 2.0**: interactive `AVPlayer` scrub preview with filmstrip thumbnails and visual loop-seam indicator.
- **`.hikaripack` package format** for exporting/importing self-contained wallpaper packs (media + tags + overrides + cover timestamp).
- **Monitor Layout Profiles** that remember and restore per-setup wallpaper/playlist assignments automatically.
- **Companion macOS Screen Saver (`HikariScreenSaver.saver`)** build script rendering Hikari's Metal shaders as a system screen saver.
- **WidgetKit scaffold (`HikariWidget/`)** plus automatic shared JSON state snapshots written by `WallpaperManager`.
- **Modern DMG packaging** via `diskutil image create from` plus optional `scripts/notarize.sh` helper and expanded unit tests.

### Fixed
- Removed duplicate stale `Hikari_Hikari.bundle` copy from `scripts/build-app.sh` (cuts ~36 MB from bundle & DMG).
- Fixed remaining hardcoded Russian strings when running in English locale.

## [1.1.0] - 2026-12-18
- Transition Engine, Core Image filter expansion, Metal shaders, WKWebView wallpapers, Desktop Clock, Parallax, Audio Visualizer, Discover tab, Playlists 2.0, Day Schedule, Per-Wallpaper Overrides, Video Trimmer/HEVC, Bookmarks import, Backup export/import, Global Hotkeys, Shortcuts/AppIntents, `hikari://` URL scheme, Onboarding, and `HikariTests`.
