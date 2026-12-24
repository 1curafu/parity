# Contributing to Parity

Thanks for helping build Parity!

## Development Workflow

1. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) and Xcode 16+ (Swift 6).
2. Run core tests before and after changes:
   ```bash
   swift test
   ```
3. Build the full macOS app bundle:
   ```bash
   ./scripts/build-app.sh
   ```

## Standards

- **Swift 6 strict concurrency:** keep `ParityCore` pure `Sendable` value types and UI state on `@MainActor`.
- **120Hz budget:** never perform heavy pixel analysis on the main thread during drag/zoom/scrub interactions; keep per-frame rendering in Metal.
- **Tests first for `ParityCore`:** any change to diff math, alignment geometry, motion-start detection, or AI export format must have unit tests in `Tests/ParityCoreTests`.
- **Public repo hygiene:** never commit personal paths, API keys, or private screenshots.
