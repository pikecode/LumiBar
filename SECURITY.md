# Security Policy

## Local-Only Guarantee

LumiBar is 100% offline by design:
- No analytics, telemetry, or crash reporting.
- `ScreenCaptureKit` is invoked strictly on demand when rendering menu bar icon thumbnails for the floating bar; no images or text are persisted to disk or transmitted over the network.
- Update checks only query `https://api.github.com/repos/pikecode/LumiBar/releases/latest` over HTTPS when explicitly triggered by the user.

## Reporting a Vulnerability

If you discover a security issue, please open a private security advisory on GitHub (`pikecode/LumiBar`) or report it with minimal reproduction steps so it can be patched promptly.
