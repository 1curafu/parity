# Changelog

All notable changes to Parity are documented in this file.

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
