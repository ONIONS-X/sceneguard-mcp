# Changelog

All notable changes to SceneGuard MCP are documented here.

## [0.4.0] - 2026-12-30

### Added

- Add the `CLICK_BLOCKED` layout issue for visible, enabled interactive controls whose center is covered by another control in draw order, with `blocked_by` and sampled `point` fields.
- Add the `TEXT_CLIPPED` layout issue for `Label` and button controls with `clip_text` enabled and no overrun trimming, and for non-scrolling `RichTextLabel` controls that do not fit their content, with measured `content` size and `axes` (`x`, `y`, or `xy`).
- Add per-node `sceneguard_ignore` metadata. Set it to one issue code or an array of codes, case-insensitively, to silence only those codes on that node. For `OVERLAP` and `CLICK_BLOCKED`, metadata on either participant suppresses the finding.
- Add Godot 4.3 and 4.4 to the CI test matrix alongside 4.8.

### Changed

- Overlap checks now skip non-interactive leaf controls with `mouse_filter` set to Ignore, while interactive controls and leaves with Stop or Pass are still reported. Containers, controls with visible `Control` children, and the `sceneguard_ignore_overlap` group behave as before.
- Support Godot 4.3 and newer (tested on 4.3, 4.4, and 4.8).
- Document the new layout codes, overlap rules, and ignore metadata in the README, addon README, website guides, and `llms.txt`.

## [0.3.2] - 2026-12-24

### Fixed

- Match the MCP Registry server namespace to the canonical GitHub account casing so registry publishing can authorize it.

## [0.3.1] - 2026-12-24

### Fixed

- Normalize the npm CLI `bin` path so npm keeps the `sceneguard-mcp` executable when packing and publishing.

## [0.3.0] - 2026-12-24

### Added

- Add the `sceneguard_ignore_overlap` group to suppress intentional overlap reports for selected controls.
- Limit overlap checks to 100,000 sibling pairs per audit and set `stats.truncated` when the limit is reached.
- Add Godot 4.8 integration tests for overlap checks, NodePaths, signal methods, and large sibling groups.
- Run the Godot core integration test in CI.

### Changed

- Clarify that SceneGuard checks scene structure and does not provide visual, gameplay, animation, rendering, performance, or multi-resolution QA.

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

### Security

- Reject WebSocket connections that carry a browser `Origin` header, so a visited web page cannot register as a fake Godot bridge.
- Cap WebSocket frames at 1 MiB and bridge connections at 32.
- Limit input path/project lengths, reject control characters in paths, and validate hello/error strings from the bridge.
- Validate `SCENEGUARD_PORT` before using it.
