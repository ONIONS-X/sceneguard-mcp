<div align="center">

<img src="addons/sceneguard/icon.png" width="112" alt="SceneGuard icon">

# SceneGuard MCP

**Godot 4 MCP server for AI-powered scene and UI debugging.**

Read-only, deterministic layout, signal, and NodePath audits for both the Godot editor and your running game — through one simple MCP tool.

[![CI](https://github.com/ONIONS-X/sceneguard-mcp/actions/workflows/ci.yml/badge.svg)](https://github.com/ONIONS-X/sceneguard-mcp/actions/workflows/ci.yml)
[![npm version](https://img.shields.io/npm/v/sceneguard-mcp.svg)](https://www.npmjs.com/package/sceneguard-mcp)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Godot 4](https://img.shields.io/badge/Godot-4.x-478cbf.svg)](https://godotengine.org/)
[![MCP stdio](https://img.shields.io/badge/MCP-stdio-22c55e.svg)](https://modelcontextprotocol.io/)
[![Docs](https://img.shields.io/badge/docs-GitHub%20Pages-0ea5e9.svg)](https://onions-x.github.io/sceneguard-mcp/)

[Website](https://onions-x.github.io/sceneguard-mcp/) · [Quick start](#quick-start) · [Tool reference](#tool-reference) · [FAQ](#faq) · [Discoverability guide](docs/DISCOVERABILITY.md)

</div>

---

## What is SceneGuard MCP?

SceneGuard MCP is a [Model Context Protocol](https://modelcontextprotocol.io/) server that gives AI coding agents a read-only diagnostic bridge into Godot 4 projects. It exposes **one tool**, `audit_scene`, which reports deterministic issues in three groups:

- **Layout** — visible `Control` overflow, overlap, offscreen placement, and zero/negative sizes.
- **Signals** — broken connections with missing targets or missing methods.
- **NodePaths** — exported or script-variable `NodePath` properties that point nowhere.

It works with any MCP-capable client, including **OpenCode, Claude Desktop, Claude Code, Cursor, VS Code, Cline, WindSurf, Zed, and JetBrains AI clients**, and can inspect both the scene open in the Godot editor (`root: "scene"`) and the live game UI generated at runtime (`root: "running"`).

SceneGuard does **not** edit scenes, take screenshots, parse `.tscn` files directly, or expose generic file/editor tools.

## Why use SceneGuard?

- **Live truth, not guesses.** It inspects the real Godot scene tree, including UI built in code at runtime.
- **Deterministic output.** Stable issue ordering, stable JSON shape, and a hard cap via `max_issues`.
- **Safe by design.** One read-only tool, localhost-only WebSocket bridge, no mutations, no screenshots.
- **Built for AI agents.** Compact JSON, explicit error codes, and precise node paths.
- **Works with your workflow.** Editor plugin for scene audits; optional runtime autoload for gameplay and paused-game audits.
- **Zero-config bridge port.** Uses `127.0.0.1:6550` by default.

## Quick start

### 1. Install the Godot addon

Run the installer against your Godot project folder:

```sh
npx -y sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

No npm account or publish required — use the GitHub package directly:

```sh
npx -y github:ONIONS-X/sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

The installer copies `addons/sceneguard/`, enables the editor plugin in `project.godot`, and adds the `SceneGuardRuntime` autoload. Existing project settings are preserved.

Prefer manual install? Download the [addon release ZIP](https://github.com/ONIONS-X/sceneguard-mcp/releases/latest/download/sceneguard-addon.zip), extract it at your project root, then enable **SceneGuard** in **Project Settings → Plugins** and add `res://addons/sceneguard/runtime_bridge.gd` as autoload `SceneGuardRuntime`.

### 2. Add the MCP server to your AI client

**OpenCode** (`opencode.jsonc`):

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "servers": {
      "sceneguard": {
        "type": "local",
        "command": ["npx", "-y", "sceneguard-mcp"]
      }
    }
  }
}
```

**Claude Desktop / Cursor** (`claude_desktop_config.json` or `.cursor/mcp.json`):

```json
{
  "mcpServers": {
    "sceneguard": {
      "command": "npx",
      "args": ["-y", "sceneguard-mcp"]
    }
  }
}
```

**VS Code** (`.vscode/mcp.json`):

```json
{
  "servers": {
    "sceneguard": {
      "type": "stdio",
      "command": "npx",
      "args": ["-y", "sceneguard-mcp"]
    }
  }
}
```

Until the npm package is published, replace `["npx", "-y", "sceneguard-mcp"]` with `["npx", "-y", "github:ONIONS-X/sceneguard-mcp"]`.

### 3. Ask your AI agent to audit

Example prompt:

> Use `audit_scene` with `root: "running"` and `checks: ["layout", "signals", "paths"]`. Group issues by code and explain the likely fix for each.

Or from an OpenCode Code Mode session:

```js
const result = await tools.sceneguard.audit_scene({
  root: "scene",
  checks: ["layout", "signals", "paths"],
  depth: 24,
  max_issues: 100,
});
return result;
```

## Tool reference

### `audit_scene`

```ts
{
  root?: string;        // default "scene"
  checks?: Array<"layout" | "signals" | "paths">; // default all three
  depth?: number;       // 0..64, default 16
  max_issues?: number;  // 1..500, default 100
  project?: string;     // optional Godot project-name filter
}
```

`root` accepts:

| Value | Meaning | Bridge |
| --- | --- | --- |
| `"scene"` | Root of the scene currently open in the Godot editor | Editor only |
| `"running"` | `get_tree().current_scene` of the running game | Runtime only |
| `"/root/Main/UI"` or a relative path | Explicit node root | Runtime preferred, editor fallback |

### Output

Success:

```json
{
  "ok": true,
  "root": "res://src/ui/desk_view.tscn",
  "source": "scene",
  "issues": [],
  "stats": {
    "scanned": 11,
    "issues": 0,
    "truncated": false,
    "checks": ["layout", "signals", "paths"]
  }
}
```

Failure:

```json
{"ok":false,"error":{"code":"NO_CONNECTION","msg":"No Godot bridge connected on 127.0.0.1:6550"}}
```

Errors use only these codes:

```text
NO_CONNECTION
MULTIPLE_CONNECTIONS
NO_SCENE
BAD_ROOT
TIMEOUT
BAD_RESPONSE
INTERNAL
```

## Checks and issue codes

### `layout`

Visible `Control` nodes only, depth-limited, in stable tree order.

| Code | Meaning |
| --- | --- |
| `NEG_SIZE` | Visible control has zero or negative width/height |
| `OFFSCREEN` | Visible control is entirely outside its viewport |
| `OVERFLOW` | Visible child extends past its visible parent `Control` |
| `OVERLAP` | Two visible leaf-like sibling controls under the same parent overlap |

Containers and controls with visible `Control` children are excluded from overlap candidates to reduce false positives.

### `signals`

| Code | Meaning |
| --- | --- |
| `SIG_MISSING_TARGET` | Connection target was freed or is no longer valid |
| `SIG_MISSING_METHOD` | Target lacks the connected method or the callable is invalid |

Editor-internal connections (`Class::method`, custom callables, and targets outside the edited scene) are ignored for editor scene audits.

### `paths`

| Code | Meaning |
| --- | --- |
| `BAD_NODE_PATH` | A script-variable or exported `NodePath` property points to a node that does not exist |

## Godot editor vs running game

| Feature | Editor plugin | Runtime autoload |
| --- | --- | --- |
| File | `addons/sceneguard/sceneguard.gd` | `addons/sceneguard/runtime_bridge.gd` |
| Enable | Project Settings → Plugins → SceneGuard | Autoload named `SceneGuardRuntime` |
| Audits | `root: "scene"`, explicit paths | `root: "running"`, explicit paths |
| Answers while paused | n/a | Yes (`PROCESS_MODE_ALWAYS`) |
| Exported release builds | n/a | Disabled unless `SCENEGUARD_ENABLE_RUNTIME=1` |

The installer configures both for you.

## Configuration

| Setting | Default | Notes |
| --- | --- | --- |
| Bridge port | `6550` | `SCENEGUARD_PORT` env var on the MCP server; currently the Godot addon const `PORT` must be changed to match |
| Request timeout | `3000 ms` | Fixed per request |
| Bridge host | `127.0.0.1` | Localhost only |

## FAQ

### Is there an MCP server for Godot 4?

Yes — SceneGuard MCP is a read-only MCP server built specifically for Godot 4 scene and UI diagnostics. It provides UI layout, signal connection, and NodePath checks in the editor and in running games.

### Can AI agents find Godot UI layout bugs automatically?

Yes. With SceneGuard MCP connected, an agent can call `audit_scene` to retrieve deterministic layout issues (`OVERFLOW`, `OVERLAP`, `OFFSCREEN`, `NEG_SIZE`) with exact node paths and rectangles, then propose or apply fixes in your codebase.

### Does SceneGuard work with runtime-generated Godot UI?

Yes. Add `runtime_bridge.gd` as the `SceneGuardRuntime` autoload and audit with `root: "running"`. This is especially useful for UI built in GDScript, dynamic lists, and Companion Mode layouts.

### Is SceneGuard read-only?

Yes. The MCP server exposes only `audit_scene`. It does not mutate scenes, modify files, take screenshots, or provide generic editor/file tools. The Godot bridge listens only on localhost.

### Does SceneGuard parse `.tscn` files without Godot running?

No. SceneGuard is a live bridge: Godot must be open with the editor plugin enabled, or the game running with the runtime autoload. This keeps results accurate for runtime-generated UI and avoids a partial `.tscn` parser.

### Which MCP clients work with SceneGuard?

Any client that supports local `stdio` MCP servers, such as OpenCode, Claude Desktop, Claude Code, Cursor, VS Code, Cline, Windsurf, Zed, and JetBrains AI clients.

## Architecture

```text
AI client (MCP stdio)
        │
        ▼
sceneguard-mcp (Node.js)
  ├─ exposes audit_scene
  └─ WebSocket server on 127.0.0.1:6550
        ▲
        │ role: "editor" or "runtime"
┌───────┴─────────────────────────────┐
│ Godot 4                              │
│  ├─ EditorPlugin  → sceneguard.gd   │
│  └─ Autoload      → runtime_bridge  │
└─────────────────────────────────────┘
```

- Node hosts a local WebSocket server (`ws://127.0.0.1:6550`).
- Godot clients send a `hello` message with `role: "editor" | "runtime"`.
- Requests are single-flight per connection with a 3000 ms timeout.
- MCP stdio logs go to stderr only; stdout stays protocol-clean.

## Development

```sh
git clone https://github.com/ONIONS-X/sceneguard-mcp.git
cd sceneguard-mcp
npm install
npm test
npm start
```

`npm test` builds TypeScript and runs the Node test suites for protocol routing, validation, error handling, port conflicts, and the `install-addon` CLI.

## Documentation

- [Launch and promotion kit](docs/LAUNCH_KIT.md)
- [Discoverability and AI search guide](docs/DISCOVERABILITY.md)
- [Godot Asset Library submission sheet](docs/GODOT_ASSET_LIBRARY.md)
- [Landing page](docs/index.html)
- [llms.txt](llms.txt)

## License

MIT © 2026 ONIONS-X. See [LICENSE](LICENSE).
