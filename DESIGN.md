---
name: Parity
description: Cupertino Pro-Video Darkroom — calibrated 120Hz visual & motion diff studio for macOS.
colors:
  apple-action-blue-dark: "#066ce1"
  apple-action-blue-light: "#0066db"
  reference-cobalt-dark: "#0a84ff"
  reference-cobalt-text-dark: "#68b7ff"
  build-signal-amber-dark: "#ff9f0a"
  build-signal-amber-light: "#b45309"
  critical-crimson-dark: "#ff453a"
  critical-crimson-light: "#c72020"
  pass-emerald-dark: "#30d158"
  pass-emerald-light: "#047857"
  xdr-darkroom-ground: "#111214"
  studio-daylight-ground: "#e8ebf0"
  frosted-chrome-dark: "#1c1d22"
  frosted-chrome-light: "#f7f8fa"
  translucent-sidebar-dark: "#191a1f"
  translucent-sidebar-light: "#f3f4f7"
  anodized-graphite: "#23252c"
  steel-matte-thumb: "#31343e"
  ink-primary-dark: "#f2f3f5"
  ink-secondary-dark: "#9ea3ae"
  ink-tertiary-dark: "#868c99"
  ink-primary-light: "#16181d"
  ink-secondary-light: "#525866"
  ink-tertiary-light: "#616774"
typography:
  display:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', sans-serif"
    fontSize: "23px"
    fontWeight: 600
    lineHeight: 1.18
    letterSpacing: "-0.02em"
  headline:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', sans-serif"
    fontSize: "19px"
    fontWeight: 600
    lineHeight: 1.24
    letterSpacing: "-0.015em"
  title:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', sans-serif"
    fontSize: "14px"
    fontWeight: 600
    lineHeight: 1.3
    letterSpacing: "-0.005em"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', sans-serif"
    fontSize: "12.5px"
    fontWeight: 400
    lineHeight: 1.45
    letterSpacing: "0em"
  label:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', sans-serif"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: 1.25
    letterSpacing: "0em"
  telemetry:
    fontFamily: "'SF Mono', ui-monospace, Menlo, monospace"
    fontSize: "10.5px"
    fontWeight: 500
    lineHeight: 1.2
    letterSpacing: "0em"
  metric-specimen:
    fontFamily: "'SF Mono', ui-monospace, Menlo, monospace"
    fontSize: "28px"
    fontWeight: 600
    lineHeight: 1.05
    letterSpacing: "-0.02em"
rounded:
  xs: "4px"
  sm: "6px"
  md: "8px"
  lg: "12px"
  pill: "9999px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "14px"
  lg: "20px"
  xl: "24px"
components:
  button-primary:
    backgroundColor: "{colors.apple-action-blue-dark}"
    textColor: "#ffffff"
    rounded: "{rounded.md}"
    padding: "9px 16px"
  button-primary-light:
    backgroundColor: "{colors.apple-action-blue-light}"
    textColor: "#ffffff"
    rounded: "{rounded.md}"
    padding: "9px 16px"
  button-secondary:
    backgroundColor: "rgba(255, 255, 255, 0.055)"
    textColor: "{colors.ink-primary-dark}"
    rounded: "{rounded.md}"
    padding: "8px 14px"
  segmented-control:
    backgroundColor: "rgba(255, 255, 255, 0.055)"
    textColor: "{colors.ink-secondary-dark}"
    rounded: "{rounded.md}"
    padding: "2.5px"
  segmented-thumb:
    backgroundColor: "{colors.steel-matte-thumb}"
    textColor: "{colors.ink-primary-dark}"
    rounded: "{rounded.sm}"
    padding: "5px 9px"
  source-pill:
    backgroundColor: "rgba(255, 255, 255, 0.055)"
    textColor: "{colors.ink-primary-dark}"
    rounded: "{rounded.pill}"
    padding: "3px 4px"
  floating-hud:
    backgroundColor: "rgba(30, 32, 38, 0.84)"
    textColor: "{colors.ink-secondary-dark}"
    rounded: "{rounded.pill}"
    padding: "4.5px 6px"
  vernier-pill:
    backgroundColor: "rgba(30, 32, 38, 0.84)"
    textColor: "{colors.ink-primary-dark}"
    rounded: "{rounded.sm}"
    padding: "3.5px 8.5px"
---

# Design System: Parity

## Overview

**Creative North Star: "Cupertino Pro-Video Darkroom"**

Parity is designed like an Apple optical grading and verification instrument—drawn from the craft lineage of Final Cut Pro, Pro Display XDR reference monitors, and Xcode Instruments. Because engineers and designers judge subtle CIE Lab color drifts and 1px geometry shifts inside the canvas, the surrounding interface must recede into a D65 color-neutral stage with authentic macOS translucency (`NSVisualEffectView`), machined `0.5pt` hairlines, and quiet SF Pro typography.

Every chrome decision is governed by restraint and progressive disclosure. Instead of dense web-style icon strips, stacked bordered cards, or decorative SaaS marketing patterns, Parity allocates ~85% of the window to the compared artwork, groups top-bar chrome into three calm zones, floats canvas tools in a translucent Preview/Freeform-style glass capsule, and reveals deep optical/accessibility telemetry only when a defect row is expanded or a mode requires it.

Parity explicitly rejects web/Electron dashboard conventions: no dot-matrix backdrops, no uppercase eyebrow kickers above headings, no nested cards inside inspector drawers or guide panes, no one-sided colored accent bars on rounded rows, and no rainbow or neon glow shadows.

**Key Characteristics:**
- Calibrated D65 neutral canvas ground in both macOS Dark Mode and Light Mode so compared UI colors read accurately.
- True macOS AppKit vibrancy (`NSVisualEffectView` with `.headerView`, `.sidebar`, and `.hudWindow` materials) paired with `0.5pt` machined hairlines.
- Pure SF Pro interface hierarchy with tabular SF Mono reserved strictly for measured coordinates, `#HEX`, `ΔE`, `MSSIM`, and 120Hz frame counters.
- Signature **Magnetic Optical Vernier**: the split curtain and 120Hz motion playhead share one floating frosted-glass readout grammar showing live position and divergence only where the eye is tracking.
- Tactile, critically damped 120Hz ProMotion micro-interactions (`ParityTactileButtonStyle` + Force Touch alignment haptics) that honor macOS Reduce Motion.

## Colors

Parity uses a color-neutral studio palette paired strictly with functional semantic accents—blue for primary actions and Reference A, amber for Build B, crimson for critical regressions, and emerald for verified matches.

### Primary
- **Apple Action Blue** (Dark `#066ce1` / Light `#0066db`): Reserved for the single primary call-to-action on any active screen (`Open Interactive Demo` on Welcome, `Copy AI Fix Prompt` when the Inspector is open, `Export` when the Inspector is collapsed, `Done` on modal sheets, and `Play` on the Motion Scrubber). Tuned deeper than stock `#007aff` to maintain ≥ 5.3:1 WCAG AA contrast under white text in both appearances.

### Secondary
- **Reference Cobalt** (`#0a84ff` strokes/dots; `#68b7ff` Dark text ink / `#0066db` Light): Identifies Reference A sources, active canvas tool selection pills, the 120Hz playhead needle, and verified contrast readouts. High-luminance Dark text ink ensures ≥ 7.2:1 contrast on blue-tinted dark surfaces.
- **Build Signal Amber** (`#ff9f0a` Dark / `#b45309` Light): Identifies Build B sources, spatial shift badges (`+6, +4px`), track B frame offset controls, and warning-band match gauges (`94%–98.9%`).

### Tertiary
- **Critical Crimson** (`#ff453a` Dark / `#c72020` Light): Flags critical visual regressions, heatmap peaks, live recording indicator, and WCAG/APCA contrast failures.
- **Pass Emerald** (`#30d158` Dark / `#047857` Light): Confirms `≥ 99%` match scores, `SAME` checklist verdicts, live stream connection dots, and below-threshold ΔE status.

### Neutral
- **XDR Darkroom Ground / Studio Daylight Ground** (`#111214` Dark / `#e8ebf0` Light): Calibrated neutral canvas behind the 120Hz Metal viewport and detail panes.
- **Frosted Chrome** (`#1c1d22` at 88% over `.headerView` Dark / `#f7f8fa` at 86% Light): Top unified 48pt toolbar and sheet header bars.
- **Translucent Sidebar** (`#191a1f` at 90% over `.sidebar` Dark / `#f3f4f7` at 88% Light): Right-hand resizable Inspector drawer, Welcome split-drop bay, and Guide master sidebar.
- **Anodized Graphite & Steel Matte Thumb** (`#23252c` / `#31343e` Dark; `#ffffff` Light): Elevated surfaces and active segmented-control thumbs.
- **Primary / Secondary / Tertiary Ink** (`#f2f3f5` / `#9ea3ae` / `#868c99` Dark; `#16181d` / `#525866` / `#616774` Light): Engineered so even tertiary metadata clears WCAG AA (`≥ 4.9:1` on sidebar panels).

### Named Rules
- **The Single Primary Action Rule.** At most one solid Apple Action Blue fill appears in any viewport state. When the Inspector sidebar is open, `Copy AI Fix Prompt` carries the primary fill and toolbar `Export` steps down to a neutral frosted surface; when the Inspector closes, `Export` promotes to primary.
- **The Tinted Ink Contrast Rule.** Never render mid-blue `#0a84ff` text or symbols over a blue-tinted dark surface; use the high-luminance text token (`#68b7ff`) for ink while reserving `#0a84ff` for dots, strokes, and progress fills.

## Typography

**Display & UI Font:** SF Pro (`-apple-system`, system default)
**Telemetry Font:** SF Mono (`ui-monospace`, `.monospacedDigit()`)

**Character:** Pure Apple system typography. SF Pro handles every heading, control label, and description with crisp optical sizing; tabular SF Mono is strictly earned by quantitative studio measurements (pixel coordinates, `#HEX`, `ΔE`, `MSSIM`, `WCAG/APCA`, keyboard shortcuts, and 120Hz frame counters) and is never used as decorative "tech" flavor.

### Hierarchy
- **Display** (Semibold, 23pt, `-0.45pt` tracking): Welcome stage headline (`Compare Reference to Build`).
- **Headline** (Semibold, 19pt, `-0.3pt` tracking): Focused Parity Guide topic headings.
- **Metric Specimen** (Semibold SF Mono, 28pt, `.monospacedDigit()`): Open typographic `Parity Match` readout (`95.1%`) at the top of the Inspector—never enclosed in a bordered card.
- **Title** (Semibold, 13.5–14pt): Sheet titles, split-drop bay action headings, and expanded defect titles.
- **Body** (Regular/Medium, 12–13pt): Mode segmented tabs, sidebar items, defect titles, and descriptive guidance.
- **Label** (Medium/Semibold, 10.5–11.5pt): Floating HUD tool labels, section headers, and secondary controls.
- **Telemetry** (Medium SF Mono, 9.5–10.5pt, `.monospacedDigit()`): Vernier badges, `071/071 · 120fps`, `#HEX` swatches, pixel dimensions, and shortcut keycaps.

### Named Rules
- **The No-Eyebrow Rule.** Headings carry their own weight. Never place an all-caps monospaced kicker or eyebrow label above a section title or metric specimen.
- **The Tabular Numerals Rule.** Every live value that updates during scrubbing, zooming, or dragging (`50% · ΔE 2.9`, `071/071 · 120fps`, `95.1%`, `100%`) uses `.monospacedDigit()` so adjacent chrome never jitters horizontally.

## Layout

Parity is built around an 85/15 pro-app studio spatial split with strict responsive collapse down to a 50/50 MacBook Split View (`740×680pt`):

- **Top Unified Toolbar (`48pt` height):** Three calm zones separated by flexible breathing room—left traffic-light clearance (`68pt`) + unified `A ⇄ B` source capsule; center pure-text 4-mode segmented control (`Split | Onion | Diff | Side-by-Side`); right match indicator, Share/Export split pill, `</>` Engineer Mode toggle (`⌥⌘E`), Guide, Appearance toggle, and Inspector toggle.
- **Dual Studio Experience (`Visual` vs `Engineer`, `⌥⌘E`):** One shared 120Hz Metal engine and analyzer with two presentation layers—fresh GUI launches open in calm **Visual** mode (plain-language verdicts, 4-tool bottom HUD, 3-step `Strict | Balanced | Relaxed` sensitivity, `Export Visual Report…` primary CTA), while CLI / `parity://` / MCP deep links auto-activate **Engineer** mode (`ΔE`, `MSSIM`, `Tailwind/CSS` tokens, `WCAG/APCA Lc`, `Ignore Masks`, `Flicker`, `Copy AI Fix Prompt ⌘E`).
- **Reference Canvas Stage (`~85%` viewport):** Edge-to-edge 120Hz Metal viewport (`MTKView` with `CAMetalLayer.displaySyncEnabled = true`), overlaid by non-obstructive floating HUDs: contextual mode parameter pill bottom-left, centered tool HUD capsule bottom-center, and collapsible floating `MotionScrubberBar` docked beneath the stage with `12–14pt` outer breathing margins.
- **Resizable Right Inspector (`280–440pt`, default `308pt`):** Translucent `.sidebar` panel separated by a `0.5pt` interactive drag-resize hairline, organized into `Inspect | Adjust` flat hairline-divided sections with a sticky bottom action footer on `Inspect`.
- **Master-Detail Guide Sheet (`780×590pt`):** `214pt` translucent `.sidebar` topic list paired with a generous `24pt`-padded single-topic interactive stage.
- **Spacing Rhythm:** `4pt` micro gaps inside pills, `8pt` cluster spacing, `14pt` inspector section padding, `20–24pt` modal/stage margins.

## Elevation & Depth

Parity uses **native macOS material layering plus restrained ambient contact shadows**—never flat opaque box stacks and never colored neon glows. Depth is communicated by material hierarchy:

1. **Base Ground:** Calibrated opaque D65 Metal canvas (`#111214` / `#e8ebf0`).
2. **Docked Vibrancy Chrome:** `.headerView` toolbar and `.sidebar` Inspector separated strictly by `0.5pt` hairlines (`8.5%` white/black).
3. **Floating HUD Glass:** `.hudWindow` vibrancy (`hudGlassBG` tint + `0.65pt` `strongHairline` rim + soft neutral downward contact shadow) reserved for elements that float directly over live user artwork (`floatingCanvasToolHUD`, `contextualModeHUD`, `PixelLoupeHUD`, `MotionScrubberBar`, and split/playhead vernier capsules).

### Shadow Vocabulary
- **HUD Float (Dark / Light):** `0 5px 16px rgba(0,0,0,0.50)` Dark / `0 2px 6px rgba(0,0,0,0.10)` Light — lifts floating glass capsules cleanly off the Metal stage without creating light-mode halo bloom.
- **Primary Button Contact:** `0 1.5px 4px rgba(0,0,0,0.36)` Dark / `0 1.5px 4px rgba(0,0,0,0.14)` Light — subtle physical grounding under primary Apple Blue buttons.
- **Active Segmented Thumb:** `0 1px 2.5px rgba(0,0,0,0.32)` Dark / `0 1px 2.5px rgba(0,0,0,0.09)` Light — crisp macOS segmented-control lift.

### Named Rules
- **The Zero Nested-Card Rule.** Inside a translucent sidebar, inspector drawer, or guide pane, never place bordered cards inside bordered cards. Separate peer groups with `0.5pt` hairlines and distinguish nested wells with subtle translucent fill alone.
- **The Neutral Shadow Rule.** Every elevation shadow uses pure black alpha with a downward vertical offset. Colored shadows or zero-offset halos around buttons are prohibited.

## Shapes

Parity uses Apple continuous squircle corners (`style: .continuous`) scaled strictly by architectural tier:

- **Full Capsule (`9999px`):** Unified `A ⇄ B` source bar, floating bottom canvas tool HUD, contextual mode pill, split `A ↔ B` handle, and status/match indicators.
- **Stage Containers (`12px` continuous):** Welcome split-drop bay, floating `MotionScrubberBar`, and interactive Guide demo viewports.
- **Primary Controls & Grouped Lists (`8px` continuous):** Primary/secondary buttons, segmented-control tracks, expanded defect selection rows, and grouped shortcut lists.
- **Inline Controls & Vernier Pills (`6px` continuous):** Segmented thumbs, toolbar icon toggles, vernier readout capsules, dropdown menus, and A/B crop thumbnails.
- **Keycaps & Micro Badges (`4–4.5px` continuous):** Keyboard shortcut badges and inline hex token chips.
- **Dividers:** `0.5pt` full-bleed or `8–12pt`-inset hairlines everywhere (`ParityTheme.hairline`).

## Components

Every interactive control adopts `ParityTactileButtonStyle`: a crisp specular mini-border illumination on hover, subtle `0.5–0.75pt` physical press dip with critically damped spring recoil (`response: 0.21, dampingFraction: 0.72`), and macOS Force Touch alignment haptics—gracefully collapsing to a `60–80ms` opacity fade when Reduce Motion is active.

### Buttons
- **Shape:** Continuous rounded rectangle (`8px` radius) for full-width/modal CTAs; `6px` for inline toolbar/scrubber buttons.
- **Primary:** Solid Apple Action Blue (`#066ce1` Dark / `#0066db` Light) with crisp `#ffffff` label (`9px 16px` padding), neutral contact shadow, and subtle outer focus/recoil ring on hover/press.
- **Secondary / Surface:** Translucent `subtleFill` (`5.5%` white Dark / `4.5%` black Light) with `0.5–0.6pt` hairline border, elevating to `hoverStroke` specular border on hover.
- **Ghost:** Transparent at rest, illuminating into `hoverBG` with `0.85pt` hairline on hover.

### Segmented Controls
- **Style:** `2.5px` inset track in `subtleFill` (`8–8.5px` radius) with `0.5pt` hairline; active thumb glides via `matchedGeometryEffect` (`ParityMotion.tab`, `.snappy(duration: 0.20, extraBounce: 0)`) in `activePillBG` (`#31343e` Dark / `#ffffff` Light) with subtle bottom shadow.
- **Copy:** Pure SF Pro labels (`Split`, `Onion`, `Diff`, `Side-by-Side`; `Inspect`, `Adjust`) with zero redundant leading icons.

### Unified A ⇄ B Source Capsule
- **Style:** Single frosted capsule in toolbar Zone 1 holding Reference A dot + truncated title (`minWidth: 20pt`, `maxWidth: 148pt`), central swap button (`arrow.left.arrow.right`), and Build B dot + title, with native right-click context menu for Paste/Reload/Clear.

### Floating Canvas Tool HUD
- **Style:** Centered bottom `.hudWindow` glass capsule holding labeled SF Symbol + text toggles (`Loupe`, `Caliper`, `Annotate`, `Mask` | `Flicker`, `Motion` | `100%` + `Fit`). Active tools tint softly (`18%` Dark / `13%` Light) with WCAG-AA-compliant accent ink (`#68b7ff` Dark / `#0066db` Light).

### Progressive-Disclosure Defect Rows
- **Collapsed State:** Flat `0.5pt`-hairline-separated rows displaying only numbered circular severity badge, single-line title, right-aligned `ΔE`, and a quiet second line of token/shift telemetry (`sky-400 → blue-600 · +6, +4px`).
- **Expanded / Selected State:** Smoothly expands in place with `selectionTint` (`16%` Dark / `11%` Light, `8px` radius, zero side bar) to reveal editable title, aligned A/B visual crops, severity menu, pixel bounds, `#HEX` swatches + `ΔE · match %`, corner-radius & WCAG/APCA contrast telemetry, Vision OCR diff, and editable AI note.

### Signature Component: Magnetic Optical Vernier & 120Hz Motion Scrubber
- **Split Curtain Vernier:** Frosted `.hudWindow` glass capsule (`6px` radius, `10pt` tabular SF Mono) pinned directly to the top of the vertical split hairline displaying live split percentage, spatial offset when non-zero, and mean `ΔE` (`50% · ΔE 2.9`), automatically yielding whenever a top banner or tool hint is active.
- **Motion Playhead Vernier & Scrubber:** Floating `12px`-radius `.hudWindow` QuickTime/Final Cut Pro dock housing 6 distilled controls (`Transport`, `071/071 · 120fps`, native `Speed` menu, `B - +0f +` stepper, native `Sync` menu, `Rec`) over a live divergence sparkline and dual A/B tracks. While scrubbing or playing, a matching floating glass vernier capsule (`F038 · Δ 2.7%`) rides cleanly above the Apple Blue playhead needle.

### Navigation & Sheets
- **Parity Guide (`780×590pt`):** Native Apple Tips master-detail sheet—`214pt` `.sidebar` topic list (`selectionTint` active highlight, quiet bottom `Install CLI & MCP…` and `Reload Demo` surface buttons) paired with a focused interactive detail stage and single Apple Action Blue `Done` button.
- **Source Picker (`580×500pt`):** `.headerView` translucent header with slot color dot, 4-tab `Window | URL | Figma | File` segmented switcher, and flat `.panelBG` content body over `canvasBG`.

## Do's and Don'ts

### Do:
- **Do** back toolbars, sidebars, and floating HUDs with real `NSVisualEffectView` materials (`.headerView`, `.sidebar`, `.hudWindow`) tinted cleanly over `canvasBG`.
- **Do** enforce WCAG AA contrast (`≥ 4.5:1`) in both macOS Light Mode and Dark Mode—specifically using `#68b7ff` (`refAccentText`) for blue text/glyphs on dark tinted surfaces and `#066ce1` / `#0066db` for white-on-blue primary buttons.
- **Do** keep at most one solid Apple Action Blue primary button per screen (`Copy AI Fix Prompt` vs `Export`, `Done` in sheets, `Open Interactive Demo` on Welcome).
- **Do** use native macOS `Menu` indicators (`.menuStyle(.borderlessButton)` without manual chevrons) and native `Picker` controls so controls never draw double chevrons.
- **Do** reserve `72pt` bottom clearance when clamping floating canvas overlays like `PixelLoupeHUD` so they never collide behind the bottom tool HUD.
- **Do** sync `MTKView.preferredFramesPerSecond` to `max(120, screen.maximumFramesPerSecond)` with `CAMetalLayer.displaySyncEnabled = true` and verify layout down to `740×680pt` MacBook Split View.

### Don't:
- **Don't** stack bordered cards inside translucent inspector drawers, `Adjust` tabs, or Guide panes—use `0.5pt` hairlines and flat inset wells instead.
- **Don't** place uppercase monospaced eyebrow/kicker labels above headings, numbered `01 / 02 / 03` bento grids, `VS` split circles, or dot-matrix backdrops anywhere in the app.
- **Don't** draw one-sided colored left borders or stripes on rounded rows or cards.
- **Don't** cast colored neon glow shadows around primary buttons or status chips; use subtle neutral black contact shadows only.
- **Don't** pack unlabeled icon strips into the top toolbar or expose 14+ micro-buttons in the Motion Scrubber—keep secondary parameters inside native macOS `Menu` popovers and the floating bottom tool HUD.
