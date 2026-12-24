# Security Policy

## Local-Only Processing Guarantee

Parity performs **100% of image comparison, Metal GPU rendering, Apple Vision OCR, video decoding, and report generation locally on your Mac**. Parity contains no analytics SDKs, telemetry beacons, or remote upload endpoints.

- **ScreenCaptureKit:** Only captures windows you explicitly select in the Source Picker after granting macOS Screen Recording permission.
- **WebKit Prototype Captures:** Only fetches URLs you explicitly enter or drop into a slot; temporary `WKWebView` instances use non-persistent data stores (`WKWebsiteDataStore.nonPersistent()`) and are torn down immediately after snapshot capture.
- **Session Files (`.parity`):** Stored locally as plain JSON (with optional base64-encoded PNG snapshots). Treat `.parity` files and exported bundles containing screenshots of private designs with the same care as your design assets.

## Reporting a Vulnerability

If you discover a security issue in Parity or its CLI:

1. Please open a private security advisory on the project's repository (do not disclose exploits in public issues).
2. Include macOS version, Parity version, reproduction steps, and minimal test input.
3. We aim to acknowledge reports within 72 hours and coordinate a fix before public disclosure.
