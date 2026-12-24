# Changelog

All notable changes to SceneGuard MCP are documented here.

## [0.2.0] - 2026-12-24

### Added

- Runtime bridge autoload (`runtime_bridge.gd`) for live running-game audits via `root: "running"`.
- One-command Godot addon installer: `sceneguard-mcp install-addon [project-dir]`.
- `sceneguard-mcp` CLI binary with `--help` and `--version`.
- Strict validation of Godot audit responses and issue payloads.
- Clear `INTERNAL` error when the bridge port is already in use.
- Read-only MCP tool annotations.
- npm package metadata, MCP Registry manifest (`server.json`), `llms.txt`, landing page, and docs.
- Automated tests for protocol routing, validation, port conflicts, and addon installation.

### Changed

- Editor scene audits ignore editor-internal signal connections and report scene file paths as roots.
- Runtime bridge answers while the game is paused and stays disabled in exported release builds unless `SCENEGUARD_ENABLE_RUNTIME=1`.
- Godot addon moved to standard `addons/sceneguard` layout.

### Fixed

- False-positive `SIG_MISSING_METHOD` issues from editor-internal connections.
- Freed/out-of-tree node handling in diagnostics.
- Stale MCP processes masking port conflicts as `NO_CONNECTION`.
