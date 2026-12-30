# SceneGuard MCP

SceneGuard MCP checks Godot 4 scenes for common UI and connection problems. Its `audit_scene` tool checks either the scene open in the editor or the running game. Two more read-only tools, `get_scene_tree` and `get_runtime_logs`, let your agent inspect the node tree and read recent errors and warnings from the running game. SceneGuard only reports; it does not change your project.

[![npm](https://img.shields.io/npm/v/sceneguard-mcp.svg)](https://www.npmjs.com/package/sceneguard-mcp)
[![CI](https://github.com/ONIONS-X/sceneguard-mcp/actions/workflows/ci.yml/badge.svg)](https://github.com/ONIONS-X/sceneguard-mcp/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Godot 4](https://img.shields.io/badge/Godot-4.3%2B-478cbf.svg)](https://godotengine.org/)
[![SceneGuard MCP on Glama](https://glama.ai/mcp/servers/ONIONS-X/sceneguard-mcp/badges/score.svg)](https://glama.ai/mcp/servers/ONIONS-X/sceneguard-mcp)

Site: https://onions-x.github.io/sceneguard-mcp/ · npm: https://www.npmjs.com/package/sceneguard-mcp
Glama: https://glama.ai/mcp/servers/ONIONS-X/sceneguard-mcp

Guides: [install](https://onions-x.github.io/sceneguard-mcp/guides/install.html) · [layout audits](https://onions-x.github.io/sceneguard-mcp/guides/layout-auditing.html) · [AI workflow](https://onions-x.github.io/sceneguard-mcp/guides/agent-workflow.html)

## Demo

![SceneGuard MCP demo: the Godot editor showing game.gd with a two-node scene tree, a running pixel-art idle game, and audit_scene reporting BAD_NODE_PATH, OVERFLOW, and SIG_MISSING_METHOD](https://raw.githubusercontent.com/ONIONS-X/sceneguard-mcp/main/docs/demo.gif)

The clip uses a small idle game whose entire HUD is created at runtime in `game.gd`. `main.tscn` saves only `Main` and `Backdrop`. While the game runs, the Peeler hire button works and the Onion Exec hire button does nothing. `audit_scene` with `root: "running"` returns the three real findings: a `mascot_path` pointing at a missing node, a `BEST VALUE` tag overflowing its card by 20px, and a hire button wired to a method that does not exist.

## What it checks

| Group | Codes | What it looks at |
| --- | --- | --- |
| `layout` | `OVERFLOW`, `OVERLAP`, `OFFSCREEN`, `NEG_SIZE`, `CLICK_BLOCKED`, `TEXT_CLIPPED` | Visible `Control` nodes: children outside their parent, overlapping siblings, controls fully offscreen, zero or negative sizes, interactive controls covered at their center, and clipped text |
| `signals` | `SIG_MISSING_TARGET`, `SIG_MISSING_METHOD` | Connections whose target was freed or whose method no longer exists |
| `paths` | `BAD_NODE_PATH` | Exported or script-level `NodePath` properties pointing at a missing node |

`CLICK_BLOCKED` samples the center of each visible, enabled interactive control and names the topmost control that would receive the click (`blocked_by`, `point`). `TEXT_CLIPPED` checks `Label` and button controls with `clip_text` enabled and overrun trimming off, plus `RichTextLabel` controls that do not fit their content, and reports the measured `content` size and clipped `axes` (`x`, `y`, or `xy`).

SceneGuard needs the Godot addon and a live connection: open the editor with the plugin enabled, or run the game with the runtime autoload. It cannot inspect `.tscn` files offline. The MCP server has three read-only tools and no tools for editing scenes, reading files, running shell commands, or taking screenshots.

## Requirements

- Godot 4.3 or newer (tested on 4.3, 4.4, and 4.8). `get_runtime_logs` needs Godot 4.5 or newer; older versions return `supported: false`.
- Node.js 20 or newer
- An MCP client that can run a local stdio server (OpenCode, Claude Desktop, Claude Code, Cursor, VS Code, and similar)

## Install

### 1. Add the Godot addon

From your project folder, or pass the folder as an argument:

```sh
npx -y sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

This copies `addons/sceneguard/`, enables the editor plugin, and adds the `SceneGuardRuntime` autoload. It leaves other `project.godot` settings alone. You can run it again safely.

Installing from GitHub works too:

```sh
npx -y github:ONIONS-X/sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

To install by hand, download the addon zip from the [latest release](https://github.com/ONIONS-X/sceneguard-mcp/releases/latest) and unpack it in your project folder. Enable **SceneGuard** under **Project → Project Settings → Plugins** for editor checks. For running-game checks, add `res://addons/sceneguard/runtime_bridge.gd` as an autoload named `SceneGuardRuntime`. You can enable either one or both.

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

Open a scene in Godot or run the game, then ask your MCP client:

> Audit the running game with `audit_scene`, group the issues by code, and suggest a fix for each.

You can also ask for the scene tree or recent runtime errors:

> Show me the running scene tree with `get_scene_tree`, then check `get_runtime_logs` for errors.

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

If the server cannot complete a check, it returns an error like this:

```json
{"ok":false,"error":{"code":"NO_CONNECTION","msg":"No Godot bridge connected on 127.0.0.1:6550"}}
```

Error codes: `NO_CONNECTION`, `MULTIPLE_CONNECTIONS`, `NO_SCENE`, `BAD_ROOT`, `TIMEOUT`, `BAD_RESPONSE`, `INTERNAL`.

### Scene tree output

Calling `get_scene_tree` with `{"root": "running", "depth": 2}` returns:

```json
{
  "ok": true,
  "root": "/root/Main",
  "source": "running",
  "nodes": [
    { "path": "Main", "class": "Node", "depth": 0, "script": "res://main.gd" },
    { "path": "UI", "class": "CanvasLayer", "depth": 1 },
    { "path": "UI/HUD", "class": "Control", "depth": 2, "visible": true }
  ],
  "stats": { "returned": 3, "truncated": false }
}
```

`visible` is included for `CanvasItem` nodes and reflects `is_visible_in_tree()`. `script` is included when the node has an attached script with a resource path.

### Runtime logs output

Calling `get_runtime_logs` with `{"limit": 2}` on a running game in Godot 4.5 or newer returns:

```json
{
  "ok": true,
  "supported": true,
  "entries": [
    {
      "level": "warning",
      "message": "CrewPanel has no hire handler",
      "function": "push_warning",
      "file": "core/variant/variant_utility.cpp",
      "line": 1034
    },
    {
      "level": "script",
      "message": "Attempt to call function 'hire' in base 'null instance' on a null instance.",
      "function": "_on_hire_pressed",
      "file": "res://ui/hud.gd",
      "line": 42
    }
  ],
  "stats": { "buffered": 2, "returned": 2, "dropped": 0, "capacity": 200 }
}
```

On Godot 4.3 or 4.4, the same call succeeds with `"supported": false`, a `reason`, empty `entries`, and zeroed `stats`. An editor connection alone is not enough: `get_runtime_logs` returns `NO_CONNECTION` and names `runtime_bridge.gd`.

## Parameters

### `audit_scene`

| Field | Default | Notes |
| --- | --- | --- |
| `root` | `"scene"` | `"scene"` is the scene open in the editor, `"running"` is `get_tree().current_scene` in the running game, and anything else is a node path (absolute or relative to the current scene). |
| `checks` | `["layout", "signals", "paths"]` | Any non-empty subset. |
| `depth` | `16` | 0 to 64. `0` scans only the root. |
| `max_issues` | `100` | 1 to 500. Results are sorted by a stable key and cut off at this count. |
| `project` | none | Project name filter, for when more than one editor or game is connected. |

Use `root: "scene"` to check the editor scene and `root: "running"` to check the running game. A node path checks the running game first, then the editor. If several Godot projects are connected, set `project` to choose one; otherwise SceneGuard returns `MULTIPLE_CONNECTIONS` with their names.

### `get_scene_tree`

| Field | Default | Notes |
| --- | --- | --- |
| `root` | `"scene"` | Same routing as `audit_scene`: editor scene, running game, or a node path. |
| `depth` | `8` | 0 to 64. `0` returns only the root. |
| `max_nodes` | `200` | 1 to 1000. `stats.truncated` is `true` only when this cap cuts nodes off. |
| `project` | none | Project name filter. |

### `get_runtime_logs`

| Field | Default | Notes |
| --- | --- | --- |
| `limit` | `50` | 1 to 100. Returns the most recent entries, oldest first. |
| `project` | none | Project name filter. |

`get_runtime_logs` talks only to the runtime bridge, never the editor. If several games are running, set `project`; otherwise SceneGuard returns `MULTIPLE_CONNECTIONS`.

## Things to know

- **Godot must be connected.** If neither the editor nor the game is connected, SceneGuard returns `NO_CONNECTION`. It does not read `.tscn` files offline.
- **Runtime UI needs a runtime check.** The editor sees the saved scene. To check UI created by GDScript, run the game and use `root: "running"`.
- **Overlap checks focus on controls that can collide.** Containers and controls with visible `Control` children are skipped. A leaf control that is not interactive (not a `BaseButton` and with `focus_mode` set to None) and has `mouse_filter` set to Ignore is treated as decoration and skipped. Interactive controls and leaves with Stop or Pass are still reported. To quiet an intentional overlap, add a control to the `sceneguard_ignore_overlap` group in Godot's **Node → Groups** panel, or use the `sceneguard_ignore` metadata below. Other layout checks still include it. Overflow and overlap checks allow 1px for rounding.
- **You can silence one code on one node.** Add metadata named `sceneguard_ignore` to a node in Godot's Inspector and set it to a code like `OVERLAP` or an array like `["OVERLAP", "TEXT_CLIPPED"]`. Matching ignores case and only skips the listed codes. For pair findings (`OVERLAP`, `CLICK_BLOCKED`), metadata on either control suppresses the finding.
- **Click blocking samples the center.** `CLICK_BLOCKED` compares each interactive control's center against the topmost visible control in draw order (`CanvasLayer`, effective `z_index`, then tree order). It skips hidden controls, disabled buttons, controls with `mouse_filter` set to Ignore, and regions clipped out by a parent. A control's own descendant only blocks it when a Stop control consumes the click before it reaches the target. A covered center does not prove the whole control is unclickable.
- **Text clipping only covers explicit clipping.** `TEXT_CLIPPED` looks at `Label` and button controls with `clip_text` on and overrun trimming off, and at `RichTextLabel` controls with `fit_content` off. Labels with `max_lines_visible` set are skipped. Width and height comparisons allow 1px, and custom fonts or drawing can make real rendering differ slightly.
- **Overlap scans have a safety limit.** SceneGuard checks at most 100,000 sibling pairs per audit. If a scene exceeds that limit, `stats.truncated` is `true` so you know the result may be incomplete.
- **This is a structural check, not a full QA suite.** It does not judge visual design, test multiple resolutions, or inspect gameplay logic, animations, rendering, or performance. Review reported issues in your project, and check the scene in Godot before calling it fixed.
- **Signals:** editor-internal connections (`Class::method`), custom callables, and (in editor audits) targets outside the edited scene are ignored.
- **Paths:** only script variables are checked, not built-in engine properties.
- **Scene tree reads are shallow by default.** `get_scene_tree` starts at depth 0 and walks breadth-first up to `depth` (default 8) and `max_nodes` (default 200). A depth limit is not reported as truncation, because you asked for it. Each node lists `path`, `class`, `depth`, `visible` for canvas items, and `script` when a script is attached.
- **Runtime logs cover errors and warnings only.** `get_runtime_logs` needs Godot 4.5 or newer, because it uses Godot's `Logger` API. On Godot 4.3 and 4.4 it returns `supported: false` with a `reason`. It keeps the last 200 engine messages from `push_error`, `push_warning`, script errors, and shader errors in a ring buffer; regular `print` output is skipped. Messages are clipped at 1000 characters, file paths at 300, and function names at 200. Lines and tabs are kept; other control characters are stripped. Watching the log starts when the runtime autoload starts.
- **Runtime logs can contain game text.** Messages come from your running game, so treat them like any other output your game produces. Entries are capped, plain data, and never contain file contents unless your game logged them.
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

- The MCP server exposes three read-only tools: `audit_scene`, `get_scene_tree`, and `get_runtime_logs`. There are no file, shell, editor, or screenshot tools.
- The bridge listens on `127.0.0.1` only. WebSocket handshakes that carry a browser `Origin` header are rejected, so a website you visit can't register itself as a Godot bridge and feed fake issues to your agent.
- Frames are capped at 1 MiB, and at most 32 bridge connections are allowed at once.
- Input strings have length limits, and hello/response messages from Godot are validated before they're returned.
- There is no shared secret. Any local process running as your user can connect without an `Origin` header; this is built for a single-user desktop.

## Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| `NO_CONNECTION` with `root: "scene"` | Godot isn't open, the SceneGuard plugin isn't enabled, or the MCP server hasn't finished starting. |
| `NO_CONNECTION` with `root: "running"` or `get_runtime_logs` | The game isn't running or `SceneGuardRuntime` isn't in the autoload list. `get_runtime_logs` never uses the editor bridge. |
| `get_runtime_logs` returns `supported: false` | The running game is on Godot 4.3 or 4.4. Runtime log capture needs Godot 4.5 or newer. |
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
  |-- tools: audit_scene, get_scene_tree, get_runtime_logs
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

`npm test` builds the TypeScript and runs the test suite: bridge routing for all three tools, response validation for every issue code, scene tree and runtime log payloads, port conflicts, browser-origin rejection, frame size limits, and the `install-addon` CLI. Tests use ports 17600-17621 so they don't clash with a server running on 6550.

The Godot audit core has an integration check that runs in CI on Godot 4.3, 4.4, 4.5, and 4.8. The runtime log collector is only exercised on Godot 4.5 and newer; older versions check the graceful unsupported path. Run it locally with Godot 4.3 or newer:

```sh
godot --headless --path . --script tests/godot/sceneguard_core_test.gd
```

## License

MIT. See [LICENSE](LICENSE).
