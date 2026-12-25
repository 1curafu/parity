# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

- **Primary:** Design engineers, frontend developers, iOS/macOS developers, and indie makers working on macOS who compare Figma frames, static design specs, or motion prototypes (`Reference A`) against live desktop/web/Simulator builds (`Build B`), inspect sub-pixel and perceptual color/motion regressions, and hand structured fixes to coding agents (Claude Code, Cursor, Codex, Antigravity).

## Product Purpose

Parity is a native macOS visual and motion diff studio (plus headless CLI and MCP server) that replaces tedious manual "eyeballing" between design and implementation. Success means spotting 1px geometry shifts, perceptual CIE Lab (ΔE₇₆ / ΔE₀₀) color/token drifts, WCAG/APCA contrast regressions, and 120Hz animation/spring lag in seconds—and turning them into exact, actionable AI fix prompts or standalone shareable reports.

## Positioning

Real-time 120Hz Apple Silicon Metal visual and motion diffing unified with a 244-color Tailwind / CSS custom-property token mapper, WCAG + APCA W3 contrast auditing, direct Figma REST API frame import, bezel-free iOS Simulator capture, and a native zero-dependency `parity mcp` server—running 100% locally with zero cloud telemetry.

## Operating Context

- **Environment:** Native macOS 15+ SwiftUI + Metal desktop application (`Parity.app`, Apple Silicon & Intel) used side-by-side with Xcode, Figma, iOS Simulator, browsers, and terminals—including 50/50 MacBook Split View down to 740px wide, in both macOS Light Mode and Dark Mode.
- **Core Workflows:** Drag-and-drop or pick A/B sources (Figma URL, PNG/JPEG/HEIC, HTML/localhost URL, live ScreenCaptureKit window, iOS Simulator, MP4/MOV/GIF) → inspect via Split, Onion Skin, Diff Heatmap, Side-by-Side, Flicker, 8× Pixel Loupe, Pixel Caliper, Ignore Masks, and 120Hz Motion Scrubber → run Auto-Scan & Vision OCR → export AI Diff Prompt, standalone base64 `report.html`, `.parity` session, GIF/MP4, or automate via `parity` CLI / `parity mcp`.

## Capabilities and Constraints

- **Must preserve all existing capabilities:** Split / Onion / Diff / Side-by-Side modes, Auto-Scan defect clustering + spatial Auto-Align, 244-color Tailwind & CSS/JSON Design Token mapping, WCAG + APCA contrast, Vision OCR diff, 8× Pixel Loupe, Pixel Caliper, Ignore Masks, 120Hz Motion Scrubber + Live Recording, Figma / Window / URL / File / Simulator source picker, `.parity` session save/restore, Export (Markdown prompt, standalone HTML, PNG/GIF/MP4), CLI, and `parity mcp`.
- **Technical constraints:** Native macOS SwiftUI + AppKit + Metal (`MTKView`), zero third-party runtime dependencies, 100% offline/local (except explicit user-initiated Figma API / URL fetches), MIT-licensed commercial open-source.
- **Undecided:** First public GitHub Release / DMG distribution timing (intentionally deferred by user until redesign and remaining polish are complete).

## Brand Commitments

- **Name:** Parity.
- **Identity:** Dual-tone Reference A (blue) vs Build B (amber) comparison clarity.
- **Explicit binding visual commitment (user-stated):** Authentic native Apple macOS pro-app craftsmanship—calm, tactile, zero "AI-slop" or generic SaaS/web-template clichés.

## Evidence on Hand

- Working macOS app (`Sources/ParityApp/`), core engine (`Sources/ParityCore/`, 94.59% line coverage, 53/53 passing tests), headless CLI & MCP server (`Sources/ParityCLI/`), live verification screenshots (`docs/assets/parity-autoscan-dark.png`, `docs/assets/parity-heatmap-light.png`, `docs/assets/parity-playbook-dark.png`, `docs/assets/parity-demo.gif`), and live Figma `VaultFlow` test frame (`1440×1024 @2x`).
- **Absences not to fabricate:** No external customer logos, no third-party testimonials, no paid pricing tiers or sales benchmarks.

## Product Principles

1. **The compared designs are the hero:** Interface chrome must recede behind real macOS materials and typography so user UI colors and geometry read accurately without distraction.
2. **Progressive disclosure over dashboard noise:** Show only the immediate verdict and active mode controls by default; reveal deep optical/accessibility telemetry on demand.
3. **Native macOS muscle memory first:** Honor macOS windowing, unified toolbars, SF Symbols, keyboard shortcuts, and adaptive Light/Dark behavior instead of inventing web chrome.
4. **Honest measurement everywhere:** Every displayed metric (ΔE, MSSIM, shift px, token diff, contrast) must be real, deterministic, and reproducible across App, CLI, and MCP.

## Accessibility & Inclusion

- WCAG AA contrast (≥ 4.5:1 body text, ≥ 3:1 large text/controls) across both macOS Light and Dark Mode; full keyboard navigation; VoiceOver labels; macOS Reduce Motion compliance (`ParityMotion.reduceMotion`).
