# Changelog

All notable changes to Parity are documented in this file.

## [1.0.0] - 2026-12-24

### Added
- **Precision Visual Diff Engine (`ParityCore`):**
  - Multi-threaded CIE76 & CIEDE2000 Lab diff engine with exact alpha handling, Structural Similarity (SSIM), PSNR, and deterministic `--threshold 0` exact matching.
  - Post-warp shift/color disentanglement so pure layout shifts never hallucinate color drift.
  - **Design Token Mapper** (`DesignTokenMap`): supports W3C DTCG (`$value`), Style Dictionary (`value`), nested Tailwind JSON, flat key-value hex/`rgb()`/`rgba()` JSON, and a built-in Tailwind preset.
  - **Automatic WCAG 2.1 Contrast & Corner-Radius Detection** inside annotated and auto-scanned regions.
  - Ignore Regions (`G` tool in Studio, `--ignore x,y,w,h` in CLI) and 1px Antialiasing Fringe filter (`--ignore-aa`).
  - Self-contained interactive `report.html` viewer in every exported bundle, **Batch index dashboard (`index.html`)**, **SARIF 2.1.0**, and **JUnit XML** CI output.
- **Parity Studio for macOS (`Parity.app`):**
  - 120Hz Metal GPU viewport with Split Curtain, Onion-Skin, Light-calibrated Diff Heatmap, Side-by-Side Sync, Flicker, Canvas Backdrops (`Auto`, `Dark`, `Light`, `Checker`), and real-time Color-Blindness simulation (Protanopia, Deuteranopia, Tritanopia, Achromatopsia).
  - Offline Apple Vision OCR text-regression detection inside defect boxes (non-blocking background enrichment).
  - Full `UndoManager` (`⌘Z` / `⇧⌘Z`) across annotations, ignore masks, calipers, alignment, trims, and checklist edits.
  - Multi-window studio support (`⌘N`), `.parity` Finder document association with embedded PNG assets, Recent Sessions, **`parity://` deep-links**, and 1-click **Install `parity` CLI** from bundled binary.
  - Animated GIF & MP4 comparison export, full-page scroll WKWebView captures with dark/light color-scheme emulation, automatic web reload on `Web Viewport` change, EXIF orientation handling, and animated GIF/WebP input decoding.
  - Contextual on-canvas Mode HUD, resizable Inspector drawer, defect search & severity filters, interactive **Parity Playbook** in-app guide (`⌘/`), and precision dual-tone `AppIcon.icns`.
- **Headless CLI (`parity 1.0.0`):**
  - Full `parity diff`, **`parity batch`** (recursive folder diff + `--update-baselines`), and `parity demo` commands with `--tokens`, `--ciede2000`, `--exact`, `--ignore-aa`, `--ignore`, `--auto-align`, `--auto-detect`, `--fail-under`, `--format text|json|sarif|junit|markdown`, and `--version`.
- **CI & Packaging:**
  - Updated GitHub Actions CI ([ci.yml](.github/workflows/ci.yml)), Release DMG workflow ([release.yml](.github/workflows/release.yml)), and CLI-bundling [build-app.sh](scripts/build-app.sh) (`--dmg`).
