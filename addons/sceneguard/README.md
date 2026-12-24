# SceneGuard Godot Addon

Godot 4 editor plugin and runtime autoload for [SceneGuard MCP](https://github.com/ONIONS-X/sceneguard-mcp).

## Install

Easiest: run the installer from the SceneGuard MCP package:

```sh
npx -y sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

Or copy this `sceneguard` folder into your project's `addons/` directory, then:

1. Enable **SceneGuard** in **Project Settings → Plugins** (editor audits).
2. Add `res://addons/sceneguard/runtime_bridge.gd` as an autoload named `SceneGuardRuntime` (running-game audits).

The bridge connects as a WebSocket client to `ws://127.0.0.1:6550`. Exported release builds stay disconnected unless `SCENEGUARD_ENABLE_RUNTIME=1` is set.

Full documentation, MCP client configs, and issue codes: [github.com/ONIONS-X/sceneguard-mcp](https://github.com/ONIONS-X/sceneguard-mcp).

License: MIT. See `LICENSE`.
