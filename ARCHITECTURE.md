# Parity Architecture

Parity separates its pure analytical engine (`ParityCore`) from the macOS rendering/capture studio (`Parity.app`) and the headless CI runner (`parity` CLI). Core math stays deterministic, multi-threaded, and headless-testable while the studio viewport runs at native 120Hz ProMotion on Apple Silicon.

```text
┌────────────────────────────────────────────────────────────────────────────┐
│                           Parity.app (macOS)                               │
│                                                                            │
│  ┌──────────────────────┐  ┌──────────────────────┐  ┌──────────────────┐  │
│  │  Capture & Loaders   │  │   Metal 120Hz GPU    │  │  SwiftUI Chrome  │  │
│  │  • ScreenCaptureKit  │─▶│  • ParityShaders.msl │─▶│  • Words & list  │  │
│  │  • WKWebView Proto   │  │  • On-Demand MTKView │  │  • One ruler     │  │
│  │  • AVAssetReader     │  │  • Ping-Pong Tex     │  │  • Tools, report │  │
│  │  • Apple Vision OCR  │  │  • CVD Simulation    │  │  • Loupe         │  │
│  └──────────┬───────────┘  └──────────────────────┘  │  • Guide, help   │  │
│             │                                        └────────┬─────────┘  │
└─────────────┼─────────────────────────────────────────────────┼────────────┘
              ▼                                                 ▼
┌────────────────────────────────────────────────────────────────────────────┐
│                     ParityCore (Pure Swift Package)                        │
│                                                                            │
│  • PixelBuffer & DiffAnalyzer  — EXIF load, multi-threaded CIE76/ΔE00/SSIM │
│  • DefectDetector              — 220-cell clustering, post-warp shift/color│
│  • SpatialAligner              — Coarse-to-fine 2D pixel shift solver      │
│  • DesignTokenMap              — W3C DTCG, Style Dictionary, Tailwind JSON │
│  • ColorMath                   — Alpha-safe ΔE, CIEDE2000, WCAG 2.1 ratio  │
│  • ViewportTransform           — Zoom, pan, trim insets, Scale × Offset    │
│  • MotionTimeline              — Dual tracks, auto-align onset, peak curve │
│  • AIPromptExporter            — Markdown, JSON, SARIF, JUnit, report.html │
└──────────────────────────────────────┬─────────────────────────────────────┘
                                       ▼
┌────────────────────────────────────────────────────────────────────────────┐
│                      parity CLI (Sources/ParityCLI)                        │
│  • parity diff   • parity batch (--update-baselines)   • parity demo       │
└────────────────────────────────────────────────────────────────────────────┘
```

## Module Boundaries

### 1. `Sources/ParityCore`
Zero AppKit, SwiftUI, Metal, or ScreenCaptureKit dependencies (uses Foundation + CoreGraphics/ImageIO only).
- **Deterministic & Fast:** Multi-threaded `DispatchQueue.concurrentPerform` analysis with exact CIE76 / CIEDE2000 Lab ΔE, alpha-aware PSNR, SSIM, corner-radius estimation, WCAG contrast measurement, ignore masks, and antialiasing filtering.
- **Post-Warp Disentanglement:** Local edge-gradient NCC recovers `±36px` element shifts and warps Build B before measuring color drift so pure spacing bugs never hallucinate wrong color tokens.
- **Testability:** All invariants run headlessly via `swift test` (unit, hardening & live Metal GPU tests in `Tests/ParityCoreTests`).

### 2. `Sources/ParityApp/Metal`
- **`ParityShaders.msl`** implements all GPU comparison modes in a 192-byte aligned uniform layout compiled on-device via `MTLDevice.makeLibrary(source:)`:
  - Differences: matching pixels fade to a pale trace, difference areas keep the build's color or become a heat map
  - Split (vertical/horizontal with crisp hairline divider)
  - Overlay (blend and subtract) and monotonic blinking between design and build
  - Exact D65 CIE76 L\*a\*b\* distance, identical to `ColorMath` in the core
  - Side-by-Side synchronized viewport
  - Real-time Machado color-vision deficiency (Protanopia, Deuteranopia, Tritanopia, Achromatopsia)
  - Clean studio backdrop outside image bounds (transparency checkerboard rendered strictly inside image bounds)
- **`MetalComparisonRenderer`** drives `MTKView` in `sRGB` with on-demand 120Hz cadence (0% idle GPU), ping-pong CPU texture ring buffers, and periodic `CVMetalTextureCacheFlush`.

### 3. `Sources/ParityApp/Sources`
- **`ScreenCaptureManager`:** Shadow-free (`ignoreShadowsSingleWindow = true`), strict `sRGB`, per-screen Retina DPI live window capture via `SCStream` with automatic resize/rotation reconfiguration and lock-guarded shutdown.
- **`WebPrototypeLoader`:** Isolated non-persistent `WKWebView` snapshots with guaranteed teardown, self-signed `localhost` HTTPS support, full-page scroll capture, `prefers-color-scheme` and `prefers-reduced-motion` emulation, and `document.fonts.ready` sync.
- **`MediaAssetLoader`:** EXIF-aware image decoding, multi-frame animated GIF/WebP decoding, sequential `AVAssetReader` video decoding up to 120fps, and animated GIF/MP4 comparison export.
- **`VisionOCRDiff`:** Offline Apple Vision text comparison running asynchronously off the main thread with confidence gating and upscaling to catch copy/truncation regressions without false positives.

### 4. Privacy & Local-First Guarantee
- 100% local execution on Apple Silicon — zero telemetry, zero analytics, zero cloud uploads.
- `ScreenCaptureKit` permission is requested only when the user opens the Live Window picker.
- Exported bundles, `.parity` sessions, and recordings are written only to locations explicitly chosen by the user.
