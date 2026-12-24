# Godot Asset Library Submission Sheet

Use these values when submitting SceneGuard to https://godotengine.org/asset-library/asset/submit.

## Prerequisites

- Public GitHub repo with `LICENSE` at the root (MIT — present).
- Repository has no required submodules (none).
- A downloadable archive with `addons/sceneguard/...` at the top level: use the `sceneguard-addon.zip` asset from the latest GitHub Release, or the GitHub repo ZIP.
- A Godot account logged in at the Asset Library.

## Form fields

| Field | Value |
| --- | --- |
| Asset Name | `SceneGuard` |
| Category | `Tools` |
| Godot Version | `4.x` (compatible with 4.3+; tested on 4.8) |
| Version | `0.2.0` (match the release tag `v0.2.0`) |
| Repository URL | `https://github.com/ONIONS-X/sceneguard-mcp` |
| Download URL | `https://github.com/ONIONS-X/sceneguard-mcp/releases/download/v0.2.0/sceneguard-addon.zip` |
| Issues URL | `https://github.com/ONIONS-X/sceneguard-mcp/issues` |
| License | `MIT` |
| Icon | `addons/sceneguard/icon.png` (already inside the ZIP) |

## Description (copy/paste)

SceneGuard is the Godot bridge for SceneGuard MCP, a read-only Model Context Protocol server that gives AI coding agents deterministic diagnostics for Godot 4 scenes and UI.

It runs in two roles:

- Editor plugin (`addons/sceneguard/sceneguard.gd`) — audits the scene currently open in the editor.
- Runtime autoload (`addons/sceneguard/runtime_bridge.gd`) — audits the running game's scene tree, including UI generated at runtime, and answers while paused. Disabled in exported release builds unless SCENEGUARD_ENABLE_RUNTIME=1.

Checks reported:

- Layout: OVERFLOW, OVERLAP, OFFSCREEN, NEG_SIZE (visible Control nodes)
- Signals: SIG_MISSING_TARGET, SIG_MISSING_METHOD
- Paths: BAD_NODE_PATH

The addon connects as a WebSocket client to ws://127.0.0.1:6550 where the `sceneguard-mcp` Node.js server (npm package, run via `npx -y sceneguard-mcp`) is listening. The MCP server exposes one read-only tool, `audit_scene`, for OpenCode, Claude Desktop, Claude Code, Cursor, VS Code, and other MCP stdio clients. It never edits scenes, writes files, takes screenshots, or parses .tscn files without Godot running.

Easy install into any Godot project:

```sh
npx -y sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

or enable the SceneGuard plugin and add `res://addons/sceneguard/runtime_bridge.gd` as autoload `SceneGuardRuntime`.

Requires Node.js 20+ and an MCP client for the full AI integration. Documentation: https://github.com/ONIONS-X/sceneguard-mcp

## After approval

- Add the Asset Library link to the README badges and `docs/DISCOVERABILITY.md` checklist.
- Bump `plugin.cfg`, `package.json`, `server.json`, and the release tag together on every release.
