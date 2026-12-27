<div align="center">
  <img src="docs/assets/parity-icon.png" width="96" height="96" alt="Parity App Icon" />
  <h1>Parity</h1>
  <p><strong>See what changed between the design and the build. A native Mac app and a command line tool.</strong></p>

  <p>
    <a href="https://github.com/1curafu/parity/actions/workflows/ci.yml"><img src="https://github.com/1curafu/parity/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <img src="https://img.shields.io/badge/macOS-15%2B%20Apple%20Silicon-111216?logo=apple&logoColor=white" alt="macOS 15+ Apple Silicon" />
    <img src="https://img.shields.io/badge/Swift-6.0%20%C2%B7%20Metal-F05138?logo=swift&logoColor=white" alt="Swift 6 Metal" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-2563EB" alt="MIT License" /></a>
    <img src="https://img.shields.io/badge/Privacy-100%25%20Local%20%C2%B7%20Zero%20Telemetry-059669" alt="100% Local Zero Telemetry" />
  </p>

  <p>
    Put a design next to the finished screen. What matches fades away, what differs stays, and every difference is explained in plain words or in exact values.
  </p>
</div>

<p align="center">
  <a href="docs/assets/parity-film.mp4"><img src="docs/assets/parity-film.gif" alt="A design and its build put themselves together, what matches fades and what differs stays" width="100%" /></a>
</p>

---

## What it does

- **Finds every difference by itself.** Something moved, another color, another text, sharper corners, weaker contrast. Areas are named by the words in them, so the list says "Show ticket", not "Region 3".
- **Tells a move from a change.** A button that sits 6 points too far right is reported as moved, not as a different color.
- **Two ways to read it.** *Visual* writes sentences: "Moved 6 pt right and 4 pt down. Darker, with sharper corners." *Engineer* adds positions, hex values, design token names, ΔE76 and ΔE2000, WCAG and APCA contrast, SSIM and PSNR.
- **Sees movement too.** Compare two videos or recorded windows and learn that the build starts 50 ms late.
- **Keeps what you say.** Notes, ignored differences and a checklist stay with their place, also after a reload.
- **Passes it on.** A report as one HTML file, or the fixes as text for a coding agent.
- **Stays on your Mac.** No account, no upload, no telemetry.

<p align="center">
  <img src="docs/assets/parity-visual.png" alt="Visual mode: five differences in plain words, a line leads from the chosen one to its place in the build" width="100%" />
</p>
<p align="center">
  <img src="docs/assets/parity-engineer.png" alt="Engineer mode in the dark: position, color, corner radius and contrast of design and build in a table" width="49%" />
  <img src="docs/assets/parity-motion.png" alt="Motion: the build at one moment, and a blue outline where the design is" width="49%" />
</p>

---

## Install

Download the `.dmg` from the [latest release](https://github.com/1curafu/parity/releases/latest), open it and drag Parity to Applications. It needs macOS 15 or later on Apple Silicon.

**First steps:** open the example (`⇧⌘D`) and follow the short guide. Then drop a design on the left sheet and a finished screen on the right one. A picture, a video, a web page, a Figma link, the iOS Simulator or any open window will do.

For the command line tool open **Settings → Engineer** in the app and press **Install** beside *Command line tool*.

### Build it yourself

You need Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
git clone https://github.com/1curafu/parity.git
cd parity
swift test
./scripts/build-app.sh Debug
open .build/Parity.app
```

`./scripts/build-app.sh Release --dmg` makes an installer. Set `SIGN_IDENTITY` and `NOTARY_PROFILE` to sign and notarize it.

---

## The command line tool

```bash
# The built-in demo with an interactive report.html
parity demo --tokens tailwind --out /tmp/parity-demo

# One pair of pictures
parity diff design.png build.png --auto-align --auto-detect --tokens tailwind --fail-under 98.5 --format sarif --out ./qa-report

# Whole folders, with JUnit XML
parity batch ./baselines ./current --auto-align --fail-under 99.0 --format junit --out ./qa-batch

# A design against a web page or the booted iOS Simulator
parity diff ./card.png http://localhost:3000 --viewport 1440x900 --tokens ./globals.css --auto-align --auto-detect
parity diff ./mobile.png simulator://booted --auto-detect --out ./sim-qa

# Open a pair in the app
parity open ./card.png http://localhost:3000 --mode diff --auto-align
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

## In the app

| View | What it is for |
|---|---|
| **Differences** `1` | The build. What matches has faded, or switch to a heat map |
| **Split** `2` | Design and build in one picture with a line to drag |
| **Overlay** `3` | One on top of the other: blend, subtract or blink |
| **Side by side** `4` | Both at one size, zoomed and moved together |
| **Motion** `5` | Frame by frame, with a ruler that shows when both are furthest apart |

- **Sources:** pictures, videos, animated GIF and WebP, web pages and local HTML at a chosen screen size, Figma frames by link, the iOS Simulator, and live windows. Changed files reload by themselves.
- **Tools:** loupe, measuring, notes on a place, and areas that are not checked, such as a clock.
- **Adjust:** line up the pictures, crop window frames or by hand, skip smoothed edges, simulate color vision deficiencies, and read color names from Tailwind, CSS or W3C design token files.
- **Files:** a comparison is one `.parity` file with both pictures inside. Pictures, videos, GIFs and a folder with every file can be saved as well.

Scripts can open a comparison directly:

```bash
open "parity://demo"
open "parity://compare?a=/path/to/design.png&b=http://localhost:3000&mode=diff&autoAlign=1&tokens=tailwind"
```

---

## Sample command line report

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

## Keyboard

| Keys | Action |
|---|---|
| Hold `Space` | See the design |
| `1` to `5` | Change the view |
| `↑` `↓` / `I` | Previous, next difference / Ignore it |
| `Z` / `M` / `N` / `G` | Loupe / Measure / Note / Skip an area |
| `0` / `⌘=` / `⌘-` | Whole picture / Zoom in / Zoom out |
| `X` / `H` | Swap design and build / Turn the split line |
| `P` / `←` `→` / `R` | Play / One frame / Record live windows |
| `⌥` arrows / `⇧⌘G` | Move the build / Line up the pictures |
| `⌘O` / `⇧⌘O` | Choose the design / Choose the build |
| `⌥⌘V` / `⇧⌥⌘V` | Paste as design / Paste as build |
| `⌘R` / `⌥⌘R` | Reload the build / Reload the design |
| `⌘E` / `⇧⌘E` | Copy fixes for a coding agent / Send a report |
| `⌘S` / `⌥⌘O` | Save / Open a comparison |
| `⌥⌘E` / `⌘?` | Visual or Engineer / Help |

---

## Documentation &amp; Community

- [Architecture Overview](ARCHITECTURE.md)
- [Contributing Guide](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)
- [Security Policy](SECURITY.md)
- [Code of Conduct](CODE_OF_CONDUCT.md)

## License

MIT License — see [LICENSE](LICENSE).
