# Parity — Agent & Contributor Guidelines

Parity is a commercial open-source macOS studio for 120Hz visual and motion QA (Swift 6, SwiftUI, AppKit, Metal, ScreenCaptureKit).

## Architecture Rules

1. **Keep `Sources/ParityCore` pure and headless-testable.** Never import AppKit, SwiftUI, Metal, or ScreenCaptureKit inside `ParityCore`. All pixel math, color ΔE, coordinate transforms, motion-onset alignment, and AI diff export live here.
2. **Respect the 120Hz GPU budget.** Live frame rendering belongs in `Sources/ParityApp/Metal/ParityShaders.msl` using zero-copy `CVMetalTextureCache` uploads. CPU diff metrics run throttled and off the main thread.
3. **Keep `ParityGPUUniforms` and `ParityUniforms` byte-identical.** Any layout change in `MetalComparisonRenderer.swift` must match `ParityShaders.msl` with explicit 16-byte alignment.
4. **Public repository hygiene.** Never commit personal paths, usernames, private project references, screenshots of private products, or credentials.

## Verification Commands

```bash
# Fast headless core tests
swift test

# Generate Parity.xcodeproj and compile Parity.app + Metal shaders
./scripts/build-app.sh Debug
```

Every change to diff metrics, coordinate mapping, motion alignment, or AI export format must include unit tests in `Tests/ParityCoreTests`.
