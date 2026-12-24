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

The MCP server reads the scene tree and reports issues. It does not edit scenes.

## Ignore intentional overlaps

SceneGuard may report controls that are meant to overlap, such as a button over an image. To suppress overlap reports for a control, add it to the `sceneguard_ignore_overlap` group in Godot's **Node → Groups** panel. This only skips that control in overlap checks; layout overflow, size, and offscreen checks still run.

To keep large scenes responsive, each audit checks up to 100,000 sibling pairs. If it reaches that limit, `stats.truncated` is `true`.

Full docs: https://github.com/ONIONS-X/sceneguard-mcp

MIT license, see `LICENSE`.
