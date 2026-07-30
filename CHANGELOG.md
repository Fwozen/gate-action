# Changelog

## v1.0.0 — 2026-07-30

Initial release.

- Fail-closed deploy gate against `GET /v1/freeze-state` (header-driven, 10s × 3 retries).
- Inputs: `token`, `repo`, `branch`, `pr-number`, `fail-on-frozen`, `api-url`, `fail-open`.
- Outputs: `frozen`, `reason`, `thaws-at`.
- Composite action: zero-install bash + curl (+ python3 for JSON output parsing only).
