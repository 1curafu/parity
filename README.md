<div align="center">
  <img src="docs/assets/parity-icon.png" width="96" height="96" alt="Parity App Icon" />
  <h1>Parity</h1>
  <p><strong>120Hz Visual &amp; Motion Diff Studio for macOS + Headless CI CLI</strong></p>

  <p>
    <a href="https://github.com/1curafu/parity/actions/workflows/ci.yml"><img src="https://github.com/1curafu/parity/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <img src="https://img.shields.io/badge/macOS-15%2B%20Apple%20Silicon-111216?logo=apple&logoColor=white" alt="macOS 15+ Apple Silicon" />
    <img src="https://img.shields.io/badge/Swift-6.0%20%C2%B7%20Metal-F05138?logo=swift&logoColor=white" alt="Swift 6 Metal" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-2563EB" alt="MIT License" /></a>
    <img src="https://img.shields.io/badge/Privacy-100%25%20Local%20%C2%B7%20Zero%20Telemetry-059669" alt="100% Local Zero Telemetry" />
  </p>

  <p>
    Compare any Figma frame, prototype, HTML page, or 3D render against a live app window (<code>iOS Simulator</code>, <code>Android Emulator</code>, <code>localhost</code>, or any macOS app) at native ProMotion speed — then automatically detect defect clusters, map design tokens, catch WCAG contrast &amp; corner-radius drift, and export structured AI fix prompts or CI reports.
  </p>
</div>

<p align="center">
  <img src="docs/assets/parity-demo.gif" alt="Parity 120Hz Split Curtain & CIE Lab Diff Heatmap Live Demo" width="100%" />
</p>

<p align="center">
  <img src="docs/assets/parity-autoscan-dark.png" alt="Parity Dark Studio — Auto-Scan Defects, Design Tokens, Corner Radius & WCAG/APCA Contrast" width="100%" />
</p>

<p align="center">
  <img src="docs/assets/parity-heatmap-light.png" alt="Parity Light Mode — Calibrated CIE Lab Diff Heatmap & Contextual HUD" width="49%" />
  <img src="docs/assets/parity-playbook-dark.png" alt="Parity Playbook — Interactive In-App Studio Guide" width="49%" />
</p>

---

## Why Parity?

Most visual diff tools either run in a slow browser tab, flood CI with subpixel font noise, or dump a red PNG that still forces you to manually describe every spacing, color, and animation regression to your coding agent.

**Parity is a native Swift 6 + Metal studio built for engineers and designers:**
- **Zero-lag 120Hz Metal GPU viewport** with Split Curtain, Onion-Skin, Light/Dark-calibrated CIE Lab Diff Heatmap, Side-by-Side sync, and Flicker A↔B.
- **Post-warp shift &amp; color disentanglement** — pure layout offsets (`+6, +4px`) never hallucinate fake color drift.
- **Design-system &amp; accessibility intelligence** — ships the full **244-color Tailwind palette** plus **W3C DTCG JSON &amp; CSS custom property (`globals.css` / `oklch()` / `hsl()`)** token parsing, measures both **WCAG 2.1** and polarity-aware **APCA W3 (`Lc`)** contrast regressions, estimates corner-radius changes (`~14px → ~10px`), and runs offline multi-language Apple Vision OCR text diffing.
- **Native MCP server, Figma import &amp; standalone HTML** — wire `parity mcp` directly into **Claude Code / Cursor** for closed-loop visual fixing, import frames straight from **Figma URLs** or bezel-free **iOS Simulator (`xcrun simctl`)**, export single-file base64 **`report.html`** (with Zoom/Pan &amp; Side-by-Side), or drop `uses: 1curafu/parity@v1` into GitHub Actions.
- **100% local on Apple Silicon** — zero cloud uploads, zero accounts, zero telemetry.

---

## Building from Source

> Pre-built `.dmg` releases are not published yet — building `Parity.app` and the `parity` CLI locally takes ~15 seconds.

### Prerequisites
- **macOS 15.0 (Sequoia)** or later on Apple Silicon (Metal GPU)
- **Xcode 16.0+** (Swift 6 toolchain)
- **[XcodeGen](https://github.com/yonaskolb/XcodeGen)** (`brew install xcodegen`)

### Quick Start

```bash
git clone https://github.com/1curafu/parity.git
cd parity

# 1. Run all 53 unit, APCA, EXIF, hardening & live Metal GPU tests (94.7% ParityCore coverage)
swift test

# 2. Build Parity.app (bundles the release 'parity' CLI inside the app)
./scripts/build-app.sh Debug
open .build/Parity.app
```

Inside `Parity.app`, choose **File → Install 'parity' Command Line Tool…** (or click **Install CLI** in the in-app Playbook `⌘/`) to link `parity` into your `PATH`.

You can also open [Parity.xcodeproj](Parity.xcodeproj) directly in Xcode, or run the headless CLI straight via SwiftPM:

```bash
# Built-in Retina UI demo with Tailwind token mapping + interactive report.html
swift run parity demo --tokens tailwind --out /tmp/parity-demo

# Single image pair with CIEDE2000, AA filtering, auto-align & SARIF output
swift run parity diff reference.png build.png \
  --auto-align --auto-detect --tokens tailwind --ciede2000 --ignore-aa \
  --fail-under 98.5 --format sarif --out ./qa-report

# Recursive screenshot directory batch runner with JUnit XML & baseline updates
swift run parity batch ./baselines ./current \
  --auto-align --tokens ./tokens.json --fail-under 99.0 \
  --format junit --out ./qa-batch

# Compare a Figma PNG directly against localhost or a booted iOS Simulator (bezel-free!)
parity diff ./figma-card.png http://localhost:3000 --viewport 1440x900 --tokens ./globals.css --auto-align --auto-detect
parity diff ./figma-mobile.png simulator://booted --tokens tailwind --auto-detect --out ./sim-qa

# Open a local screenshot vs live localhost directly in Parity.app
parity open ./figma-card.png http://localhost:3000 --mode diff --auto-align --auto-scan --tokens tailwind
```

---

## Native MCP Server (`parity mcp`) for Claude Code &amp; Cursor

Let your coding agent close the visual QA loop automatically — no manual Markdown copy-paste. Add `parity mcp` to Claude Code, Cursor, or Antigravity:

```json
{
  "mcpServers": {
    "parity": {
      "command": "parity",
      "args": ["mcp"]
    }
  }
}
```

Exposed MCP tools:
- **`parity_diff`** — compare local images, `http(s)://` URLs, or `simulator://booted` with CIEDE2000, AA filtering, Tailwind/CSS/JSON design tokens, WCAG + APCA `Lc` contrast, corner radius, and standalone base64 `report.html` export.
- **`parity_batch`** — run recursive visual regression across screenshot directories.
- **`parity_capture_simulator`** — capture clean, bezel-free PNGs from the booted Xcode iOS Simulator.
- **`parity_open`** — launch `Parity.app` directly onto a comparison via `parity://`.

---

## GitHub Actions Integration

Drop Parity into any macOS CI workflow with the built-in composite action ([action.yml](action.yml)) — writes Markdown tables directly to the GitHub Job Summary and emits interactive `report.html`, `junit.xml`, and `SARIF 2.1.0`:

```yaml
- name: Visual Regression Check
  uses: 1curafu/parity@v1
  with:
    mode: batch
    reference: ./baselines
    build: ./screenshots
    tokens: tailwind
    ciede2000: "true"
    ignore-aa: "true"
    auto-align: "true"
    fail-under: "99.0"
    out: ./parity-report
```

---

## Feature Highlights

### 120Hz GPU Viewport &amp; Modes
- **Split Curtain (`1`, `H`)** — vertical or horizontal divider with trackpad haptics at 50% and zero-lag Metal rendering.
- **Onion-Skin (`2`) &amp; Flicker (`F`)** — Alpha &amp; Difference blending plus timed A↔B blink with a contextual on-canvas opacity/Hz HUD.
- **Perceptual Diff Heatmap (`3`)** — exact D65 CIE L\*a\*b\* ΔE GPU shader calibrated for both Dark and Light Mode with an inline `0 → 60` ΔE legend bar.
- **Side-by-Side Sync (`4`)** — synchronized pan &amp; cursor-anchored zoom up to 16× with nearest-neighbor pixel rendering.
- **Color-Blindness Simulation (CVD)** — real-time Metal Protanopia, Deuteranopia, Tritanopia, and Achromatopsia filters + configurable **Canvas Backdrop** (`Auto`, `Dark`, `Light`, `Checker`).

### Precision Inspection &amp; Automatic Analysis
- **Auto-Scan Defects (`⇧⌘A`)** — multi-threaded connected-component clustering over CIE Lab ΔE with ranked defect cards and inline cropped A/B previews.
- **Design Token Mapper (`--tokens`)** — ships the full **244-color Tailwind palette** and parses **CSS custom properties (`globals.css` with `#hex`, `rgb()`, `hsl()`, `oklch()`)**, W3C DTCG (`$value`), Style Dictionary (`value`), nested Tailwind JSON, or flat JSON.
- **Figma URL Import, Live Window Thumbnails &amp; Clean Simulator Capture** — paste any `figma.com/design/...?node-id=...` link with `⌘R` refresh, pick open windows with live visual thumbnails, capture clean bezel-free iOS Simulator screens via `xcrun simctl`, enter custom `W×H` viewports, and fine-tune custom crop edges.
- **WCAG 2.1 + APCA W3 Contrast &amp; Corner Radius Detection** — automatically measures foreground/background contrast drops (both WCAG ratio and polarity-aware APCA `Lc`) plus rounded-rect radius drift.
- **Offline Multi-Language Apple Vision OCR Diff** — non-blocking background text diffing with automatic language detection inside defect regions.
- **Ignore Masks (`G`) &amp; Antialiasing Filter** — exclude dynamic regions (clocks, cursors, banners) and suppress 1px subpixel font fringes.
- **Spatial Auto-Align (`⇧⌘G`)**, **Pixel Caliper (`M`)** with `Shift` axis-lock, and **8× Pixel Loupe (`Z`)**.

### 120Hz Motion &amp; Spring Scrubber
- Dual synchronized tracks from live `ScreenCaptureKit` recording (`R`), `.mp4`/`.mov` videos (`AVAssetReader` up to 120fps), or animated GIF/WebP.
- Per-frame divergence sparkline, **Peak** overshoot jump, **In/Out** loop markers (`I`/`O`/`L`), **Sync Start** (`⇧⌘M`) motion-onset alignment, and **Animated GIF / MP4 Export**.

### Studio Workflow &amp; Deep Links
- **Full Undo / Redo (`⌘Z` / `⇧⌘Z`)**, **Multi-Window (`⌘N`)**, self-contained **`.parity` Sessions** with embedded PNGs, **Recent Sessions**, **Live File Watcher**, and interactive **Parity Playbook (`⌘/`)**.
- **Deep Links (`parity://`)** for launching comparisons directly from scripts, CI logs, or Raycast:

```bash
open "parity://demo"
open "parity://compare?a=/path/to/ref.png&b=http://localhost:3000&mode=diff&autoAlign=1&autoScan=1&tokens=tailwind"
```

---

## Sample AI Diff Prompt

```markdown
# Parity Visual Diff Report

- **Overall Match:** 95.06% (4.94% pixels changed at ΔE ≥ 2.5 · mean ΔE 2.87 · PSNR 24.9 dB · SSIM 0.879)

### #1 [CRITICAL] Bottom-center shift & color
- **Region:** `x:241, y:436, 486×77px`
- **Detected Local Shift:** Build B element is shifted `+6px right, +4px down` relative to Reference A
- **Changed Color Token:** Reference `#38BDF8` (`sky-400`) → Build `#2563EB` (`blue-600`) (ΔE 63.9)
- **Corner Radius:** `~14px → ~10px`
- **Contrast:** WCAG 8.86:1 (AAA) → 5.08:1 (AA) · APCA Lc +61 (UI) → -79 (Body)
```

---

## Headless CLI Reference

```text
parity diff  <reference> <build> [options]      # files, http(s):// URLs, or simulator://booted
parity batch <reference-dir> <build-dir> [options]
parity open  <reference> <build> [--mode <m>] [--auto-align] [--auto-scan] [--tokens <spec>] [--print-url]
parity open  demo [--tokens <file|tailwind>] [--print-url]
parity mcp                                      # Native stdio JSON-RPC 2.0 MCP server
parity demo  [--out <dir>] [--tokens <file|tailwind>] [--format <fmt>]

  --threshold <ΔE>          CIE Lab ΔE threshold (default: 2.5; 0 = exact pixel match)
  --ciede2000               Use CIEDE2000 across global summary, Auto-Scan & heatmap
  --exact                   Disable subsampling stride for 1:1 full-resolution scan
  --ignore-aa               Suppress 1px antialiasing edge fringes
  --ignore <x,y,w,h>        Normalized [0..1] or pixel ignore rect (repeatable)
  --tokens <file|tailwind>  244-color Tailwind preset, W3C DTCG/JSON, or .css (hsl/oklch)
  --viewport <WxH>          Logical viewport for URL capture (default: 1440x900)
  --scale <1..4>            Pixel scale factor for URL capture (default: 2.0)
  --auto-align              Solve global 2D alignment offset before diffing
  --auto-detect             Detect and rank defect clusters automatically (--auto-scan alias)
  --mode <mode>             (open) Initial viewport mode: split | onion | diff | side-by-side
  --print-url               (open) Print parity:// URL without launching Parity.app
  --update-baselines        (batch) Copy new or changed build images into <reference-dir>
  --fail-under <percent>    Exit with code 2 when match % is below threshold
  --format <fmt>            text | json | sarif | junit | markdown
  --out <directory>         Write DIFF_REPORT.md, standalone base64 report.html, JSON, JUnit & crops
  -v, --version             Print parity CLI version
```

---

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `1` / `2` / `3` / `4` | Split Curtain / Onion-Skin / Diff Heatmap / Side-by-Side |
| `F` / `H` | Toggle Flicker (A↔B) / Toggle Vertical–Horizontal Split |
| `Z` / `M` / `A` / `G` | 8× Pixel Loupe / Pixel Caliper / Annotate Box / Ignore Mask (`Esc` exits) |
| `X` / `V` | Swap A ↔ B / Show or hide overlays |
| `0` / `⌘=` / `⌘-` / Double-click | Reset fit / Zoom In–Out / Toggle 2.5× cursor zoom |
| `Arrows` (`⇧` ×10) | Nudge Build B alignment by 1 px (or 10 px) |
| `⌘Z` / `⇧⌘Z` | Undo / Redo studio edit |
| `⇧⌘A` / `⇧⌘G` | Auto-Scan visual defects / Spatial Auto-Align Build B |
| `⌘N` / `⌘O` / `⇧⌘O` | New Window / Choose Reference A / Choose Build B |
| `⌘V` / `⇧⌘V` | Paste clipboard image or URL into Reference A / Build B |
| `Space` / `,` / `.` | Play–Pause / Step `-1` / `+1` frame |
| `I` / `O` / `L` / `R` / `⇧⌘M` | Loop In / Out / Clear / Record Live Motion / Sync Motion Start |
| `⌘E` / `⇧⌘E` | Copy AI Diff Prompt / Export Full Bundle + `report.html` |
| `⌘S` / `⌥⌘C` | Save rendered PNG / Copy rendered image to clipboard |
| `⇧⌘S` / `⌥⌘O` | Save `.parity` Session / Open `.parity` Session |
| `⌥⌘I` / `⇧⌘L` / `⌘/` | Toggle Inspector / Toggle Light–Dark Mode / Open Parity Playbook |

---

## Documentation &amp; Community

- [Architecture Overview](ARCHITECTURE.md)
- [Contributing Guide](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)
- [Security Policy](SECURITY.md)
- [Code of Conduct](CODE_OF_CONDUCT.md)

## License

MIT License — see [LICENSE](LICENSE).
