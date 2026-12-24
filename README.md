# SceneGuard MCP

A read-only MCP server for Godot 4 that lets an AI agent inspect the UI inside the editor or the running game.

AI coding agents are good at writing scenes and UI code, but they can't see whether the result actually fits on screen, whether a signal still points at a method that exists, or whether a `NodePath` resolves. SceneGuard exposes one tool, `audit_scene`, that reports those things with exact node paths and rectangles.

[![npm](https://img.shields.io/npm/v/sceneguard-mcp.svg)](https://www.npmjs.com/package/sceneguard-mcp)
[![CI](https://github.com/ONIONS-X/sceneguard-mcp/actions/workflows/ci.yml/badge.svg)](https://github.com/ONIONS-X/sceneguard-mcp/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Godot 4](https://img.shields.io/badge/Godot-4.x-478cbf.svg)](https://godotengine.org/)

Docs and FAQ: https://onions-x.github.io/sceneguard-mcp/ · npm: https://www.npmjs.com/package/sceneguard-mcp

## What it checks

| Group | Issue codes | What it looks at |
| --- | --- | --- |
| `layout` | `OVERFLOW`, `OVERLAP`, `OFFSCREEN`, `NEG_SIZE` | Visible `Control` nodes: children sticking out of their parent, leaf siblings overlapping, controls fully outside the viewport, zero or negative sizes |
| `signals` | `SIG_MISSING_TARGET`, `SIG_MISSING_METHOD` | Signal connections whose target was freed or whose method no longer exists |
| `paths` | `BAD_NODE_PATH` | Exported or script-level `NodePath` properties pointing at a node that isn't there |

It does not edit the scene, write files, take screenshots, or parse `.tscn` files on its own. Godot has to be open with the addon loaded (editor) or the game running (runtime).

## Requirements

- Godot 4.x (tested on 4.8)
- Node.js 20 or newer
- An MCP client that can run a local `stdio` server (OpenCode, Claude Desktop, Claude Code, Cursor, VS Code, etc.)

## Install

### 1. Add the Godot addon

Run this from your project folder (or pass the folder as an argument):

```sh
npx -y sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

The installer copies `addons/sceneguard/`, turns on the editor plugin, and registers the `SceneGuardRuntime` autoload. It leaves the rest of `project.godot` alone and is safe to run again.

You can also install straight from GitHub if you prefer:

```sh
npx -y github:ONIONS-X/sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

To install by hand, grab the addon ZIP from the [latest release](https://github.com/ONIONS-X/sceneguard-mcp/releases/latest), unpack it in your project root, enable **SceneGuard** under **Project → Project Settings → Plugins**, and add `res://addons/sceneguard/runtime_bridge.gd` as an autoload named `SceneGuardRuntime`. Both pieces are optional: the plugin handles editor audits, the autoload handles running-game audits.

### 2. Point your MCP client at it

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

Open the scene you want to check in Godot (or run the game for runtime UI), then ask something like:

> Audit the running game with `audit_scene`, group the issues by code, and suggest a fix for each one.

## What the output looks like

Input:

```json
{
  "root": "running",
  "checks": ["layout", "signals", "paths"],
  "depth": 16,
  "max_issues": 100
}
```

Output (trimmed):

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

An error looks like this:

```json
{"ok":false,"error":{"code":"NO_CONNECTION","msg":"No Godot bridge connected on 127.0.0.1:6550"}}
```

The full list of error codes is `NO_CONNECTION`, `MULTIPLE_CONNECTIONS`, `NO_SCENE`, `BAD_ROOT`, `TIMEOUT`, `BAD_RESPONSE`, `INTERNAL`.

## Tool reference

`audit_scene` takes:

| Field | Default | Notes |
| --- | --- | --- |
| `root` | `"scene"` | `"scene"` audits the scene open in the editor. `"running"` audits `get_tree().current_scene` in the running game. Anything else is treated as a node path, absolute (`/root/Main/UI`) or relative to the current scene. |
| `checks` | `["layout", "signals", "paths"]` | Any non-empty subset. |
| `depth` | `16` | 0 to 64. `0` scans only the root. |
| `max_issues` | `100` | 1 to 500. Results are sorted by a stable key and truncated at this count. |
| `project` | none | Project name filter, useful when more than one editor or game is connected. |

Which bridge answers a request:

| `root` | Editor plugin | Runtime autoload |
| --- | --- | --- |
| `"scene"` | yes | no |
| `"running"` | no | yes |
| node path | fallback | preferred |

When several bridges match, pass `project` to pick one. Otherwise you get `MULTIPLE_CONNECTIONS` with the connected project names.

## How the checks behave

**Layout** only looks at visible `Control` nodes inside the tree. `OVERFLOW` compares a child's global rect with its parent `Control` and allows 1px of rounding. `OVERLAP` compares sibling controls under the same parent, but skips `Container` nodes and any control that has visible `Control` children. That removes most container and background noise, though a deliberate overlay (a `Button` on top of a decorative `TextureRect`, for example) will still show up as an overlap.

**Signals** skips editor-internal connections (`Class::method`), custom callables, and (for editor scene audits) connections whose target lives outside the edited scene. That keeps the Godot editor's own wiring out of the results.

**Paths** only checks `NodePath` properties marked as script variables (exported or plain `var`). Built-in engine properties are ignored.

## Editor vs running game

| | Editor plugin | Runtime autoload |
| --- | --- | --- |
| File | `addons/sceneguard/sceneguard.gd` | `addons/sceneguard/runtime_bridge.gd` |
| Enabled by | Project Settings → Plugins → SceneGuard | Autoload `SceneGuardRuntime` |
| Answers `root: "scene"` | yes | no (returns its current scene for `"running"`) |
| Answers `root: "running"` | no | yes |
| Works while paused | n/a | yes (`PROCESS_MODE_ALWAYS`) |
| Exported release builds | n/a | off unless `SCENEGUARD_ENABLE_RUNTIME=1` is set |

`install-addon` sets up both. The `--no-plugin` and `--no-autoload` flags skip either half.

## Settings

| What | Default | How to change |
| --- | --- | --- |
| Bridge host | `127.0.0.1` | Fixed |
| Bridge port | `6550` | `SCENEGUARD_PORT` on the MCP server, and the `PORT` constant in `addons/sceneguard/sceneguard_core.gd` for both Godot roles |
| Request timeout | 3000 ms | Fixed in `src/bridge.ts` |

One request per bridge connection is allowed at a time, and an audit times out after 3 seconds. Very large scenes with expensive script getters can hit that limit.

## Things to know

- **It's a live bridge.** If Godot isn't open (or the game isn't running), you get `NO_CONNECTION`. There is no offline `.tscn` parser.
- **Runtime-generated UI only appears in runtime audits.** A scene open in the editor shows only what is saved in that scene; UI built in GDScript shows up with `root: "running"`.
- **Overlap is a heuristic.** Leaf siblings that intentionally sit on top of each other will be reported. There is no ignore list yet.
- **Godot must be trusted.** The addon runs inside your project and reads nodes and script properties; `node.get(prop)` can invoke GDScript property getters just like normal game code would.

## Security notes

- The MCP server exposes one read-only tool. There are no file, shell, editor, or screenshot tools.
- The WebSocket server binds to `127.0.0.1` only. WebSocket handshakes that carry a browser `Origin` header are rejected, so a website you visit can't register itself as a Godot bridge and feed fake issues to your agent.
- Frames are capped at 1 MiB and at 32 concurrent bridge connections.
- Input strings are length-limited, and hello/response messages from Godot are validated before being returned.
- Any local process running as your user can still connect without an `Origin` header. There is no shared-secret authentication; this is meant for a single-user desktop machine.
- The runtime bridge stays disconnected in exported release builds unless `SCENEGUARD_ENABLE_RUNTIME=1` is set in the environment.

## Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| `NO_CONNECTION` with `root: "scene"` | Godot isn't open, the SceneGuard plugin isn't enabled, or the MCP server hasn't finished starting. |
| `NO_CONNECTION` with `root: "running"` | The game isn't running or `SceneGuardRuntime` isn't in the autoload list. |
| `INTERNAL` mentioning the port | Something else (often an older SceneGuard MCP process) is using port 6550. Close it or set `SCENEGUARD_PORT` on both sides. |
| `MULTIPLE_CONNECTIONS` | More than one editor/game is connected. Pass `project` with the name from the error message. |
| `TIMEOUT` | The audit took over 3 seconds. Lower `depth`, or run fewer checks. |
| `BAD_RESPONSE` | The connected bridge sent something that didn't match the protocol. Check the Godot console for script errors. |

## How it's put together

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

Godot connects out to the Node process, so no port is opened inside Godot itself. Logs go to stderr so stdout stays clean for MCP.

## Development

```sh
git clone https://github.com/ONIONS-X/sceneguard-mcp.git
cd sceneguard-mcp
npm install
npm test
npm start
```

`npm test` compiles the TypeScript and runs the test suite: routing between editor and runtime bridges, response validation, port conflicts, browser-origin rejection, frame size limits, and the `install-addon` CLI. The tests use ports 17600-17612 so they don't collide with a running server on 6550.

## License

MIT. See [LICENSE](LICENSE).
