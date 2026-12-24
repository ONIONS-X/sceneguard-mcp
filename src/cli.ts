#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { installAddon } from "./install.js";

function readVersion(): string {
  try {
    const packageFile = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "package.json");
    const parsed = JSON.parse(fs.readFileSync(packageFile, "utf8")) as { version?: unknown };
    return typeof parsed.version === "string" ? parsed.version : "0.0.0";
  } catch {
    return "0.0.0";
  }
}

function printHelp(): void {
  console.log(`SceneGuard MCP v${readVersion()}

Usage:
  sceneguard-mcp                 Start the MCP stdio server
  sceneguard-mcp install-addon [project-dir] [--no-plugin] [--no-autoload]
                                 Copy the Godot addon and configure project.godot
  sceneguard-mcp --help          Show this help
  sceneguard-mcp --version       Print the version

Examples:
  npx -y sceneguard-mcp install-addon "D:/MyGame"
  npx -y sceneguard-mcp

MCP client command:
  command: npx
  args: ["-y", "sceneguard-mcp"]

The Godot bridge listens on 127.0.0.1:6550 by default. Set SCENEGUARD_PORT to override it on both the MCP server and the Godot addon.`);
}

function runInstallAddon(args: string[]): void {
  let projectDir = ".";
  let enablePlugin = true;
  let enableAutoload = true;
  let projectArgSeen = false;

  for (const arg of args) {
    if (arg === "--no-plugin") {
      enablePlugin = false;
    } else if (arg === "--no-autoload") {
      enableAutoload = false;
    } else if (arg === "--help" || arg === "-h") {
      printHelp();
      return;
    } else if (arg.startsWith("-")) {
      throw new Error(`Unknown option: ${arg}`);
    } else if (!projectArgSeen) {
      projectDir = arg;
      projectArgSeen = true;
    } else {
      throw new Error(`Unexpected argument: ${arg}`);
    }
  }

  const result = installAddon(projectDir, { enablePlugin, enableAutoload });
  console.log(`SceneGuard addon installed: ${result.addonDir} (${result.copiedFiles} files)`);
  if (enablePlugin) {
    console.log(`  editor plugin: ${result.pluginEnabled ? "enabled" : "already enabled"}`);
  } else {
    console.log("  editor plugin: skipped (--no-plugin)");
  }
  if (enableAutoload) {
    console.log(`  runtime autoload: ${result.autoloadConfigured ? "configured" : "already configured"}`);
  } else {
    console.log("  runtime autoload: skipped (--no-autoload)");
  }
  console.log("Next:");
  console.log("  1. Open the project in Godot. The SceneGuard plugin loads automatically.");
  console.log('  2. Add the MCP server command "npx -y sceneguard-mcp" to your MCP client.');
  console.log("  3. Run the game from Godot for live runtime audits (root: \"running\").");
}

async function main(): Promise<void> {
  const [command, ...rest] = process.argv.slice(2);
  if (!command) {
    await import("./index.js");
    return;
  }
  if (command === "install-addon" || command === "install") {
    runInstallAddon(rest);
    return;
  }
  if (command === "--help" || command === "-h" || command === "help") {
    printHelp();
    return;
  }
  if (command === "--version" || command === "-v") {
    console.log(readVersion());
    return;
  }
  console.error(`[sceneguard] unknown command: ${command}`);
  printHelp();
  process.exitCode = 2;
}

main().catch((err) => {
  const msg = err instanceof Error ? err.message : String(err);
  console.error(`[sceneguard] ${msg}`);
  process.exitCode = 1;
});
