# Changelog

All notable changes to DMG are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project uses [Semantic Versioning](https://semver.org/).

## [1.0.1] - 2026-12-12

### Fixed

- Auto reset no longer clears the meter when you die, release, and walk back into the same dungeon
- Dungeon identity now uses map id when available so same-name instances stay distinct

### Changed

- Build script writes `DMG-<version>.zip` to the project root instead of `dist\`
- Smaller addon logo asset

## [1.0.0] - 2026-12-08

First public release. Standalone damage meter for WoW Forever, split out of Waynotes.

### Added

- Live damage meter driven by the client's built-in damage meter data (group and pets)
- Current fight / overall views, with auto and hold modes
- Class icons, class colors, and per-spell breakdown tooltips
- Style presets: Modern, Classic, Minimal
- Options for window size, scale, rows, fonts, colors, borders, and fading
- Fight timer, reset button, and drag-to-move title bar
- Session history saved on reset (zone, date, duration, per-player totals)
- Auto reset when entering a dungeon or starting a keystone run
- Docking with Waynotes when both addons are installed
- Slash commands: `/dmg` (aliases `/wdmg`, `/waydmg`)
- Addon icon and release zip via the build script

[1.0.1]: https://github.com/Konlet/WayDMG/releases/tag/v1.0.1
[1.0.0]: https://github.com/Konlet/WayDMG/releases/tag/v1.0.0
