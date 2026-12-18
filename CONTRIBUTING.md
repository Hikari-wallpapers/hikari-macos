# Contributing to Hikari

Thank you for your interest in contributing to **Hikari**!

## Development Setup

- macOS 14.0+ (Sonoma or newer)
- Xcode 16+ / Swift 6 toolchain (builds in Swift 5 language mode)

```bash
swift build
swift test
./scripts/build-app.sh
```

## Code Style & Conventions

- Keep UI/Engine/Services `@MainActor`-isolated where appropriate.
- Maintain backward-compatible `Codable` decoding (`decodeIfPresent` with defaults) for `AppSettings`, `WallpaperItem`, and `WallpaperPlaylist`.
- Preserve **0% extra Core Image GPU overhead** when no Core Image filters are active.
- Add both Russian and English strings via `L10n.t(_:_:)` and/or `Localizable.xcstrings`.
- Write unit tests in `Tests/HikariTests/` for new core logic.

## Pull Requests

1. Fork the repository and create a branch from `main`.
2. Make sure `swift test` and `./scripts/build-app.sh` succeed with no new warnings.
3. Open a Pull Request describing what changed and how you verified it.

## Adding Wallpapers to the Catalog

Free/CC0 wallpaper submissions belong in the companion repository **`hikari-catalog`** (`hikari-catalog/catalog.json`).
