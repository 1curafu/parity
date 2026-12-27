# Changelog

All notable changes to Parity are documented in this file.

## [1.1.0](https://github.com/1curafu/parity/compare/v1.0.0...v1.1.0) (2026-12-27)


### Features

* add APCA W3 contrast, parity open CLI, composite GitHub Action & 94% coverage ([9ecf6ae](https://github.com/1curafu/parity/commit/9ecf6ae1dc69be3501604745c8e12f657a209ff5))
* add parity mcp server, Figma import, 244-color Tailwind/CSS tokens, standalone HTML & fix all audit bugs ([c8bcd5d](https://github.com/1curafu/parity/commit/c8bcd5d4f5086375b8b8682aaedccd35663df15d))
* rebuild the app around what differs ([#7](https://github.com/1curafu/parity/issues/7)) ([3fe7277](https://github.com/1curafu/parity/commit/3fe72777a10fe3966c6f4ebdfb91115c1b4bdb00))
* **ui:** add Visual and Engineer workspace modes (Option-Command-E) ([ff6cb66](https://github.com/1curafu/parity/commit/ff6cb66b43583c35d237c13e46353c0c80550818))
* **ui:** redesign macOS studio in Cupertino Pro-Video Darkroom + 120Hz ProMotion ([3cd0791](https://github.com/1curafu/parity/commit/3cd0791b9d9b6b79b399e5be797bc4838e628b78))


### Bug Fixes

* **ci:** exclude self-regex in ci.yml from hygiene scan ([0219884](https://github.com/1curafu/parity/commit/02198841384e4f86274ac1e944fa996aec1fe76e))
* **ci:** quote YAML step name containing colon in ci.yml ([6299bd7](https://github.com/1curafu/parity/commit/6299bd7212374984b92c2bf2f8a8365d04138a5a))
* harden live Figma import, single-window deep links, CLI HTML Retina scale, iCloud codesign & refresh v2 demo GIF ([76b4998](https://github.com/1curafu/parity/commit/76b4998722f1f7d67711f1e0f431a859cd2d03fc))
* **ui:** pass Sendable image data across drop continuation for Xcode 16.4 ([9a21cae](https://github.com/1curafu/parity/commit/9a21cae27b972d107c6293c3b767c94bee57dee2))
* **ui:** remove unused metrics binding warning in InspectorDrawerView ([38cc47b](https://github.com/1curafu/parity/commit/38cc47b0984aefc3d9cdcfdeb84ba6f75a5b3229))
* **ui:** resolve dual-agent Visual & Engineer mode audit findings ([7a95691](https://github.com/1curafu/parity/commit/7a95691a658ec99df5987078d863aeb2bc9089d3))
* **web:** extract Sendable CGImage inside snapshot continuation for Xcode 16.4 ([850d16c](https://github.com/1curafu/parity/commit/850d16cd6e248bdf8a988d50b4e4088ae4b7752e))


### CI & Build

* add multi-stage CI/CD pipeline, SemVer Release Please and Xcode 16.4 fixes ([b102fc3](https://github.com/1curafu/parity/commit/b102fc3d499b5cee9d764b1a6382f1d7280f05a6))
* expand to 7-stage pipeline with coverage, Xcode tests, live QA, DMG smoke & CodeQL ([cf62ac2](https://github.com/1curafu/parity/commit/cf62ac2573c2242cc753af57445a5fa9c81861dd))
* move CodeQL to action v4 ([#6](https://github.com/1curafu/parity/issues/6)) ([adf709a](https://github.com/1curafu/parity/commit/adf709a0975021be2c07ac1dd012ca0dc2c6afab))

## [1.0.0] - 2026-12-26

### Added
- **Precision Visual Diff Engine (`ParityCore`):**
  - Multi-threaded CIE76 & CIEDE2000 Lab diff engine with exact alpha handling, Structural Similarity (SSIM), PSNR, and deterministic `--threshold 0` exact matching.
  - Post-warp shift/color disentanglement so pure layout shifts never hallucinate color drift.
  - **Design Token Mapper** (`DesignTokenMap`): supports W3C DTCG (`$value`), Style Dictionary (`value`), nested Tailwind JSON, flat key-value hex/`rgb()`/`rgba()` JSON, and a built-in Tailwind preset.
  - **Automatic WCAG 2.1 Contrast & Corner-Radius Detection** inside annotated and auto-scanned regions.
  - Ignore Regions (`G` tool in Studio, `--ignore x,y,w,h` in CLI) and 1px Antialiasing Fringe filter (`--ignore-aa`).
  - Self-contained interactive `report.html` viewer in every exported bundle, **Batch index dashboard (`index.html`)**, **SARIF 2.1.0**, and **JUnit XML** CI output.
- **Parity for macOS (`Parity.app`):**
  - What matches fades, what differs keeps its color. Differences, Split, Overlay, Side by side and Motion views on a 120Hz Metal canvas, with a heat map and simulated color vision deficiencies.
  - Every difference is found, named by the words in it and explained: plain sentences in Visual mode, exact values, design tokens and contrast in Engineer mode.
  - Notes, ignored differences and importance stay with their place across reloads. Checklist, measuring, loupe, areas that are not checked, full undo.
  - Pictures, videos, web pages, Figma frames, the iOS Simulator and live windows as sources; changed files reload by themselves.
  - Motion: recorded windows or videos frame by frame, with the delay between design and build in milliseconds.
  - Reports as one HTML file, fixes as text for coding agents, `.parity` files with both pictures inside, picture, GIF and MP4 export, `parity://` links and the command line tool built in.
  - An example with a short guide, light and dark appearance, and a layout for narrow windows.
- **Headless CLI (`parity 1.0.0`):**
  - Full `parity diff`, **`parity batch`** (recursive folder diff + `--update-baselines`), and `parity demo` commands with `--tokens`, `--ciede2000`, `--exact`, `--ignore-aa`, `--ignore`, `--auto-align`, `--auto-detect`, `--fail-under`, `--format text|json|sarif|junit|markdown`, and `--version`.
- **CI & Packaging:**
  - Updated GitHub Actions CI ([ci.yml](.github/workflows/ci.yml)), Release DMG workflow ([release.yml](.github/workflows/release.yml)), and CLI-bundling [build-app.sh](scripts/build-app.sh) (`--dmg`).
