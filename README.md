# SceneGuard MCP

A read-only MCP server for Godot 4. It gives AI agents one tool, `audit_scene`, that reports UI layout problems, broken signal connections, and NodePaths that no longer resolve, in the scene open in the editor or in the running game.

[![npm](https://img.shields.io/npm/v/sceneguard-mcp.svg)](https://www.npmjs.com/package/sceneguard-mcp)
[![CI](https://github.com/ONIONS-X/sceneguard-mcp/actions/workflows/ci.yml/badge.svg)](https://github.com/ONIONS-X/sceneguard-mcp/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Godot 4](https://img.shields.io/badge/Godot-4.x-478cbf.svg)](https://godotengine.org/)

Site: https://onions-x.github.io/sceneguard-mcp/ · npm: https://www.npmjs.com/package/sceneguard-mcp

## What it checks

| Group | Codes | What it looks at |
| --- | --- | --- |
| `layout` | `OVERFLOW`, `OVERLAP`, `OFFSCREEN`, `NEG_SIZE` | Visible `Control` nodes: children sticking out of their parent, leaf siblings overlapping, controls fully offscreen, zero or negative sizes |
| `signals` | `SIG_MISSING_TARGET`, `SIG_MISSING_METHOD` | Connections whose target was freed or whose method no longer exists |
| `paths` | `BAD_NODE_PATH` | Exported or script-level `NodePath` properties pointing at a missing node |

The server has no editing, file, shell, or screenshot tools, and it doesn't parse `.tscn` files. It talks to a small Godot addon, so Godot has to be open with the editor plugin enabled, or running with the runtime autoload.

## Requirements

- Godot 4.x (tested on 4.8)
- Node.js 20 or newer
- An MCP client that can run a local stdio server (OpenCode, Claude Desktop, Claude Code, Cursor, VS Code, and similar)

## Install

### 1. Add the Godot addon

From your project folder, or pass the folder as an argument:

```sh
npx -y sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

This copies `addons/sceneguard/`, enables the editor plugin, and registers the `SceneGuardRuntime` autoload. It leaves the rest of `project.godot` alone and is safe to run again.

Installing from GitHub works too:

```sh
npx -y github:ONIONS-X/sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

Or do it by hand: grab the addon zip from the [latest release](https://github.com/ONIONS-X/sceneguard-mcp/releases/latest), unpack it in your project root, enable **SceneGuard** under **Project → Project Settings → Plugins**, and add `res://addons/sceneguard/runtime_bridge.gd` as an autoload named `SceneGuardRuntime`. You only need the plugin for editor audits and the autoload for running-game audits, so enabling just one is fine.

### 2. Point your MCP client at the server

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

### 3. Ask for an audit

Open the scene in Godot, or run the game for runtime UI, then ask something like:

> Audit the running game with `audit_scene`, group the issues by code, and suggest a fix for each.

## Example output

Calling `audit_scene` with `{"root": "running"}` returns:

```json
{
  "ok": true,
  "root": "/root/Main",
  "source": "running",
  "issues": [
    {
      "code": "OVERFLOW",
      "path": "UI/HUD/HealthBar/Fill",
      "parent": "UI/HUD/HealthBar",
      "overflow": [0, 0, 12, 0],
      "clipped": true,
      "rect": [24, 510, 212, 18],
      "parent_rect": [24, 510, 200, 18]
    }
  ],
  "stats": {
    "scanned": 241,
    "issues": 1,
    "truncated": false,
    "checks": ["layout", "signals", "paths"]
  }
}
```

Errors come back as:

```json
{"ok":false,"error":{"code":"NO_CONNECTION","msg":"No Godot bridge connected on 127.0.0.1:6550"}}
```

Error codes: `NO_CONNECTION`, `MULTIPLE_CONNECTIONS`, `NO_SCENE`, `BAD_ROOT`, `TIMEOUT`, `BAD_RESPONSE`, `INTERNAL`.

## Parameters

| Field | Default | Notes |
| --- | --- | --- |
| `root` | `"scene"` | `"scene"` is the scene open in the editor, `"running"` is `get_tree().current_scene` in the running game, and anything else is a node path (absolute or relative to the current scene). |
| `checks` | `["layout", "signals", "paths"]` | Any non-empty subset. |
| `depth` | `16` | 0 to 64. `0` scans only the root. |
| `max_issues` | `100` | 1 to 500. Results are sorted by a stable key and cut off at this count. |
| `project` | none | Project name filter, for when more than one editor or game is connected. |

`root: "scene"` goes to the editor plugin, `root: "running"` goes to the runtime autoload, and a node path prefers the running game with the editor as fallback. If several bridges match, pass `project`; otherwise you get `MULTIPLE_CONNECTIONS` with the connected project names.

## Things to know

- **It needs a live Godot connection.** If Godot isn't open (or the game isn't running), you get `NO_CONNECTION`. There is no offline `.tscn` parser.
- **Runtime-built UI only appears in runtime audits.** Editor audits see the saved scene; UI created in GDScript shows up with `root: "running"`.
- **`OVERLAP` is a heuristic.** Leaf siblings that are meant to sit on top of each other (a button over a decorative image, for example) will be reported. There is no ignore list yet. `OVERFLOW` allows 1px of rounding, and containers and controls with visible `Control` children are skipped for overlaps.
- **Signals:** editor-internal connections (`Class::method`), custom callables, and (in editor audits) targets outside the edited scene are ignored.
- **Paths:** only script variables are checked, not built-in engine properties.
- **One request at a time, 3 second timeout.** Very large scenes with expensive property getters can hit the limit; lower `depth` or run fewer checks.
- **The addon runs inside your project.** It reads nodes and script properties, and `node.get(prop)` can call GDScript getters the same way your own code would.
- **Runtime audits work while the game is paused,** since the autoload uses `PROCESS_MODE_ALWAYS`. In exported release builds the autoload does nothing unless `SCENEGUARD_ENABLE_RUNTIME=1` is set.

## Settings

| What | Default | How to change |
| --- | --- | --- |
| Bridge host | `127.0.0.1` | Fixed |
| Bridge port | `6550` | `SCENEGUARD_PORT` on the MCP server, and the `PORT` constant in `addons/sceneguard/sceneguard_core.gd` for both Godot scripts |
| Request timeout | 3000 ms | Fixed in `src/bridge.ts` |

## Security

- The MCP server exposes one read-only tool. There are no file, shell, editor, or screenshot tools.
- The bridge listens on `127.0.0.1` only. WebSocket handshakes that carry a browser `Origin` header are rejected, so a website you visit can't register itself as a Godot bridge and feed fake issues to your agent.
- Frames are capped at 1 MiB, and at most 32 bridge connections are allowed at once.
- Input strings have length limits, and hello/response messages from Godot are validated before they're returned.
- There is no shared secret. Any local process running as your user can connect without an `Origin` header; this is built for a single-user desktop.

## Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| `NO_CONNECTION` with `root: "scene"` | Godot isn't open, the SceneGuard plugin isn't enabled, or the MCP server hasn't finished starting. |
| `NO_CONNECTION` with `root: "running"` | The game isn't running or `SceneGuardRuntime` isn't in the autoload list. |
| `INTERNAL` mentioning the port | Something else (often an older SceneGuard MCP process) is using port 6550. Close it or set `SCENEGUARD_PORT` on both sides. |
| `MULTIPLE_CONNECTIONS` | More than one editor or game is connected. Pass `project` with the name from the error message. |
| `TIMEOUT` | The audit took more than 3 seconds. Lower `depth`, or run fewer checks. |
| `BAD_RESPONSE` | The bridge sent something that didn't match the protocol. Check the Godot console for script errors. |

## How it works

```text
MCP client (stdio)
      |
      v
sceneguard-mcp (Node.js)
  |-- tool: audit_scene
  `-- WebSocket server on 127.0.0.1:6550
            ^
            | first message: hello { role: "editor" | "runtime" }
   Godot 4  |
     |-- EditorPlugin (sceneguard.gd)
     `-- Autoload     (runtime_bridge.gd)
```

Godot connects out to the Node process, so Godot itself doesn't open a port. Logs go to stderr so stdout stays clean for MCP.

## Development

```sh
git clone https://github.com/ONIONS-X/sceneguard-mcp.git
cd sceneguard-mcp
npm install
npm test
npm start
```

`npm test` builds the TypeScript and runs the test suite: bridge routing, response validation, port conflicts, browser-origin rejection, frame size limits, and the `install-addon` CLI. Tests use ports 17600-17612 so they don't clash with a server running on 6550.

## License

MIT. See [LICENSE](LICENSE).
