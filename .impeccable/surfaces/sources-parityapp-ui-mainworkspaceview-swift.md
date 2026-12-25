---
version: 1
slug: "sources-parityapp-ui-mainworkspaceview-swift"
primary_target: "Sources/ParityApp/UI/MainWorkspaceView.swift"
related_targets: ["Sources/ParityApp/UI/Theme.swift","Sources/ParityApp/UI/InspectorDrawerView.swift","Sources/ParityApp/UI/WelcomeOverlayView.swift","Sources/ParityApp/UI/MotionScrubberBar.swift","Sources/ParityApp/UI/StudioGuideSheet.swift","Sources/ParityApp/UI/SourcePickerSheet.swift"]
---

# Parity macOS Studio — Surface Brief

- **Scope:** Main Parity macOS desktop studio (`MainWorkspaceView`, `Theme`, `InspectorDrawerView`, `WelcomeOverlayView`, `MotionScrubberBar`, `StudioGuideSheet`, `SourcePickerSheet`)
- **Visitor Mode:** Operate (code-led)
- **Audience & Task:** macOS design engineers, frontend/iOS developers, and indie makers comparing Reference A (Figma/PNG/HTML/MP4) against Build B (live window/Simulator/localhost/MP4), inspecting 1px shifts, ΔE color/token drifts, WCAG/APCA contrast, and 120Hz spring lag, then exporting exact AI-ready fixes.
- **Constraints:** Preserve 100% of Parity's capabilities and shortcuts; authentic native Apple macOS SwiftUI + Metal craftsmanship (Dark & Light Mode, responsive down to 740px Split View, Reduce Motion, VoiceOver); zero AI-slop clichés.
- **Unresolved:** None (user approved Cupertino Pro-Video Darkroom concept, full-color preview, F1–F5 audit fixes, and full 120Hz ProMotion cadence).

## Direction contract

- **THESIS:** A calibrated Apple Pro-Video Darkroom (Final Cut Pro / Pro Display XDR / Xcode Instruments) where 85% of the window belongs to the compared designs on a color-neutral reference stage, refusing 16-icon web toolbars, nested Shadcn cards, dot-matrix welcome screens, and 2×2 bento guides.
- **OWN-WORLD:** Neutral D65 reference ground (`#111214` Dark / `#ECEEF2` Light) paired with true macOS `.sidebar` / `.bar` vibrancy (`#1C1D22` Dark / `#F5F6F8` Light), `0.5pt` machined hairlines, pure native SF Pro hierarchy with tabular SF Mono strictly for telemetry, and purposeful functional accents—Reference Cobalt `#0A84FF`, Build Signal Amber `#FF9F0A`, Critical `#FF453A`, Pass `#30D158`, plus Apple Blue `#007AFF` for the single primary CTA.
- **STORY:** Open Parity, immediately drop or connect Reference A and Build B onto a unified optical split-drop stage, sweep the magnetic A|B curtain or trigger Auto-Scan in one keystroke, inspect expandable hairline defect rows without visual clutter, and copy an exact AI fix prompt or export a standalone report.
- **FIRST VIEWPORT:** Top 52px native unified macOS toolbar with 3 calm zones (left compact `A ⇄ B` frosted pill, center native 4-mode segmented control `Split | Onion | Diff | Side-by-Side`, right `95.1%` match pill + Share + Inspector toggle); 85% neutral reference canvas holding the compared artwork with a floating bottom-center translucent tool HUD (`Loupe`, `Caliper`, `Annotate`, `Mask`, `Motion`) and magnetic split-track / QuickTime-style divergence scrubber; right 308px translucent `.sidebar` inspector with bold typographic `95.1%` header, clean inset hairline expandable defect list, and sticky Apple Blue `Copy AI Fix Prompt` primary action.
- **FORM:** Cupertino Pro-Video Darkroom (candidate 3 of 7, `seed:c85d6b5ac5f4b3d5`). Signature move: **Magnetic Split-Track & Live Optical Vernier**—the A|B split curtain and floating bottom divergence scrubber share one calibrated vernier grammar showing live shift/ΔE readout pinned to the divider/playhead only while scrubbing.
- **FINISH:** unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
