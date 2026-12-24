# Contributing to Parity

Thanks for helping build **Parity**!

## Development Workflow

1. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) and Xcode 16+ (Swift 6).
2. Run core tests and version sync checks before opening a PR:
   ```bash
   ./scripts/bump-version.sh --check
   swift test
   ```
3. Build the full macOS app bundle (with bundled `parity` CLI):
   ```bash
   ./scripts/build-app.sh Debug
   ```

## Semantic Versioning & Conventional Commits

Parity follows [Semantic Versioning 2.0.0](https://semver.org/) and [Conventional Commits 1.0.0](https://www.conventionalcommits.org/). Pull request titles are validated automatically in CI and drive [Release Please](release-please-config.json):

| Prefix | SemVer Bump | Example |
|---|---|---|
| `fix:` | Patch (`1.0.0` → `1.0.1`) | `fix(metal): clamp zoom anchor on ultra-wide displays` |
| `feat:` | Minor (`1.0.0` → `1.1.0`) | `feat(cli): add --tokens flag for W3C DTCG JSON` |
| `feat!:` / `BREAKING CHANGE:` | Major (`1.0.0` → `2.0.0`) | `feat(core)!: upgrade session schema to v3` |
| `perf:` / `refactor:` / `docs:` / `ci:` / `chore:` / `test:` | Changelog / No bump | `docs(readme): add parity:// deep-link examples` |

All version numbers are kept in sync from [`VERSION`](VERSION). To bump manually:

```bash
./scripts/bump-version.sh 1.1.0
```

## Engineering Standards

- **Swift 6 strict concurrency:** keep `ParityCore` pure `Sendable` value types and UI state on `@MainActor`, compatible with Xcode 16.4+ (`macOS 15+` SDK).
- **Zero warnings policy:** CI enforces zero Swift compiler warnings in both Debug and Release builds.
- **120Hz budget:** never perform heavy pixel analysis on the main thread during drag/zoom/scrub interactions; keep per-frame rendering in Metal.
- **Tests first for `ParityCore`:** any change to diff math, alignment geometry, design tokens, motion-start detection, or export formats must have unit tests in `Tests/ParityCoreTests`.
- **Public repo hygiene:** never commit personal paths, API keys, binary `.app`/`.dmg` artifacts, or private screenshots.
