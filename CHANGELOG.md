# Changelog

All notable changes to Hikari are documented in this file.

## [3.5.0] - 2026-12-20

### Added
- **Performance Guard (`PerformanceGuardService`)**: thermal, low-power mode, battery, and CPU pressure evaluator with `Ultra`, `Balanced`, and `Battery Saver` policies; computes dynamic FPS caps, resolution scale, particle allowance, and pause recommendations. Wired into `SystemSettingsView`.
- **Smart Collections (`SmartCollectionEngine`)**: non-destructive rule-based collections (`AND`/`OR`) with built-in presets (*Favorites*, *Metal Shaders*, *Dark & Calm*, *4K+ Videos*, *Recently Added*) and resolution width parsing (`4K`/`8K`/`WxH`).
- **Typed Deep-Link Router (`HikariURLRouter`)**: centralized parser & URL builder for `hikari://` commands (`next`, `prev`, `pause`, `resume`, `toggle`, `mute`, `unmute`, `preset/<name>`, `wallpaper/<id>`, `hud`, `sync-icloud`, `clean-cache`, `diagnostics`).
- **Library Integrity Scanner (`LibraryIntegrityService`)**: detects missing files, exact byte-size + SHA-256 duplicates with reclaimable size calculation, and orphan files in the media directory. Wired as a one-click *Scan Health* button in `SystemSettingsView`.
- **Shader Mood Presets & Source Validator (`ShaderPresetLibrary`)**: 5 curated shader mood presets (*Calm Night*, *Neon Pulse*, *Minimal Ambient*, *Golden Hour*, *Arctic Mint*) and static source safety checks for `fragment` entry points, balanced braces, `while` loops, and `discard_fragment()`.
- Expanded `HikariCoreTests` to **40 unit tests**.

## [3.0.0] - 2026-12-20

### Added
- **v2.1 Core Completion**: real battery % from IOKit, AND/OR combined rules in `RulesEngine`, native translucent `SwitchHUDWindow`, live Combine bindings for Weather/NowPlaying widgets, Open-Meteo city geocoding search, and `iCloudSyncService`.
- **v2.2 Audio & Media**: real `Accelerate` FFT (`vDSP_fft_zrip`) with Bass/Mid/Treble split, AGC, and beat detection; `ShaderRecorderService` 2.0 (720p–4K + iPhone 9:16 + H.264/HEVC + progress); `BatchOptimizerService` savings estimator.
- **v2.3 Safety & Diagnostics**: sandboxed `WKWebView` (popup blocking, network toggle, `window.hikariUpdateState`), privacy-safe Markdown `DiagnosticsService` report for GitHub Issues.
- **v2.4 Ecosystem**: `scripts/hikari-cli.sh` CLI wrapper, 4 new community `.metal` shaders (*Black Hole*, *Liquid Gold*, *Polar Radar*, *Aurora Forest* → **9 community / 18 total catalog entries**), weekly cron URL validation in `hikari-catalog`, expanded `hikari-raycast` scripts.
- **v3.0 Interactive Web**: bilingual RU/EN landing page with live animated shader preview canvas on `hikari-wallpapers.github.io`.
- Expanded `HikariCoreTests` to **33 unit tests** compiling all 9 community `.metal` shaders in real Metal.

## [2.0.0] - 2026-12-20

### Added
- **Multi-Layer Scenes (`HikariScene`)** and **Automation Rules Engine** (`ScenesAndRulesView`) with If → Then rules for battery, night time, external displays, and active apps.
- **3D LUT (`.cube`) support** (`CubeLUTParser` → Core Image `CIColorCube` filter).
- **Desktop Mini-Widgets** (`DesktopWidgetsOverlayView`): System Metrics (CPU/RAM), Weather (Open-Meteo, zero API key), and Now Playing (Apple Music / Spotify via `DistributedNotificationCenter`).
- **Smooth Sun Interpolation** (`sunDarknessFactor`) blending dimming & warmth from sunset into night.
- **Shader Recorder** (`ShaderRecorderService`): exports any built-in or custom `.metal` shader directly to MP4 video.
- **Safe Mode crash guard** (`SafeModeService`) and **LRU disk cache eviction** (`CacheEvictionService`, configurable 128 MB–1 GB).
- **Live CPU sparkline chart** (`CPUHistorySparkline`) in `SystemSettingsView` and optional iCloud Drive sync setting.
- **Companion ecosystem**: `hikari-raycast` Script Commands + `hikari-site/docs.html`.
- Expanded `HikariCoreTests` to **28 unit tests**.

## [1.5.0] - 2026-12-19

### Added
- **1-click community `.metal` shader downloads** directly inside `DiscoverView` with live Metal compilation validation before adding to Gallery.
- **4 new community shaders** in `hikari-catalog/shaders/` (*Prism Waves*, *Matrix Rain*, *Orbital Rings*, *Northern Ember*) alongside *Sunset Pulse* (**5 total community shaders**, 14 entries in `catalog.json`).
- **Branded Retina Aurora DMG background** generator (`scripts/generate-dmg-bg.swift`) integrated into `scripts/package-dmg.sh`.
- **Landing page v1.5.0** in `hikari-site` with copy-to-clipboard Homebrew command and updated showcase.
- Added automated Metal compilation test covering all community `.metal` shaders when present.

## [1.4.0] - 2026-12-19

### Added
- **Atmospheric Particles Overlay** (`DesktopParticlesLayer`): Snow, Rain, Fireflies, and Bokeh via `CAEmitterLayer` with density/speed sliders and zero GPU overhead when disabled/paused.
- **Custom `.metal` Shader Editor** (`CustomShaderEditorSheet`): import `.metal` files, live Metal compilation error output, color pickers, live preview, and save into Gallery.
- **Adaptive Shader FPS** (`shaderFPSOnAC` / `shaderFPSOnBattery`): automatically scales Metal shader frame rate on battery power.
- **Full 9-Shader Screen Saver Sync**: `HikariScreenSaver.saver` now renders whichever of the 9 Metal shaders is active in Hikari via `shared_widget_state.json`.
- **Automated Homebrew tap updates** in `.github/workflows/release.yml` (env-gated by `HOMEBREW_TAP_TOKEN`).
- **URL reachability check** (`--check-urls`) in `hikari-catalog/scripts/validate.py`.
- Expanded `HikariCoreTests` to **20 unit tests** including 100-cycle `SharedPlayerPool` leak/stress test.

## [1.3.0] - 2026-12-19

### Added
- **Live video preview** in `EffectsAndDisplayView` when Live Preview is enabled (supports both `.shader` and `.video` wallpapers with filters).
- **Seamless Loop Seam Preview** button in `VideoTrimmerSheet` (plays `end - 2s` → loops back to `start`).
- **Active playlist indicators** directly on monitor cards in `DisplayArrangementMapView`.
- **Dynamic Screen Saver palette sync**: `HikariScreenSaver.saver` reads the active wallpaper shader palette & speed from `shared_widget_state.json`.
- **Custom `.metal` shader source** support in `ShaderWallpaperConfig` and `MetalShaderWallpaperView`.
- **CI/CD & Open-Source hardening**: automatic `hdiutil` fallback in `package-dmg.sh`, auto-patching `appcast.xml` in `generate-appcast.sh`, GitHub Issue/PR templates, `CODE_OF_CONDUCT.md`.
- **Companion scaffolds**: `homebrew-tap/` Cask and `hikari-site/` landing page for GitHub Pages.
- Expanded `HikariCoreTests` to **16 unit tests**.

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
