# SceneGuard Godot addon

Godot 4 editor plugin and runtime autoload for [SceneGuard MCP](https://github.com/ONIONS-X/sceneguard-mcp).

## Install

The simplest way is the installer from the MCP package:

```sh
npx -y sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

Or copy this `sceneguard` folder into your project's `addons/` directory, then:

1. Enable **SceneGuard** under **Project → Project Settings → Plugins** for editor scene checks.
2. Add `res://addons/sceneguard/runtime_bridge.gd` as an autoload named `SceneGuardRuntime` for checks on the running game.

Both connect to `ws://127.0.0.1:6550`, where the `sceneguard-mcp` Node process listens. The runtime autoload does nothing in exported release builds unless `SCENEGUARD_ENABLE_RUNTIME=1` is set.

The MCP server reads the scene tree and reports issues. It does not edit scenes. The addon is tested on Godot 4.3, 4.4, and 4.8.

## What the tools use

- `audit_scene` works through the editor plugin for `root: "scene"` and through the runtime autoload for `root: "running"`.
- `get_scene_tree` works through either bridge using the same `root` routing.
- `get_runtime_logs` uses the runtime autoload only. It needs Godot 4.5 or newer, where `Logger` and `OS.add_logger()` exist. On Godot 4.3 and 4.4 it returns `supported: false` with a reason instead of an error. The autoload keeps the last 200 engine errors and warnings (`push_error`, `push_warning`, script errors, shader errors) in memory; regular `print` output is not collected.

Runtime log capture starts when the `SceneGuardRuntime` autoload starts and stops when it leaves the tree. It is off in exported release builds along with the rest of the runtime bridge unless `SCENEGUARD_ENABLE_RUNTIME=1` is set.

## Ignore intentional overlaps

SceneGuard skips containers and controls with visible `Control` children in overlap checks. It also skips leaf controls that cannot take clicks: non-interactive controls (not a `BaseButton` and with `focus_mode` set to None) with `mouse_filter` set to Ignore. Interactive controls and leaves with Stop or Pass are still reported when they overlap.

To suppress overlap reports for a specific control, add it to the `sceneguard_ignore_overlap` group in Godot's **Node → Groups** panel. This only skips that control in overlap checks; layout overflow, size, and offscreen checks still run.

To keep large scenes responsive, each audit checks up to 100,000 sibling pairs. If it reaches that limit, `stats.truncated` is `true`.

## Ignore one code on a node

Any node can carry metadata named `sceneguard_ignore`. In the Inspector, open the Metadata section, choose Add Metadata, and enter `sceneguard_ignore`. Set it to a single issue code like `OVERLAP`, or an array of codes like `["OVERLAP", "TEXT_CLIPPED"]`.

```gdscript
node.set_meta("sceneguard_ignore", "OVERLAP")
node.set_meta("sceneguard_ignore", ["OVERLAP", "CLICK_BLOCKED"])
```

Matching is case-insensitive and only silences the listed codes; every other check still runs on that node. For pair findings (`OVERLAP` and `CLICK_BLOCKED`), metadata on either participant suppresses the finding.

Full docs: https://github.com/ONIONS-X/sceneguard-mcp

MIT license, see `LICENSE`.
