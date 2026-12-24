# SceneGuard Godot addon

Godot 4 editor plugin and runtime autoload for [SceneGuard MCP](https://github.com/ONIONS-X/sceneguard-mcp).

## Install

The easiest way is the installer from the MCP package:

```sh
npx -y sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

Or copy this `sceneguard` folder into your project's `addons/` directory, then:

1. Enable **SceneGuard** under **Project → Project Settings → Plugins** (for editor scene audits).
2. Add `res://addons/sceneguard/runtime_bridge.gd` as an autoload named `SceneGuardRuntime` (for audits of the running game).

Both connect to `ws://127.0.0.1:6550` where the `sceneguard-mcp` Node process is listening. The runtime autoload stays off in exported release builds unless `SCENEGUARD_ENABLE_RUNTIME=1` is set.

The MCP server never edits scenes. It reads the scene tree and returns issues; fixes are left to your code or your agent.

Full docs: https://github.com/ONIONS-X/sceneguard-mcp

MIT license, see `LICENSE`.
