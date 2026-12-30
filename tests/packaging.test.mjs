import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const manifest = JSON.parse(fs.readFileSync(path.join(root, "package.json"), "utf8"));

test("npm CLI entry is included, executable, and reports the package version", () => {
  const entry = manifest.bin[manifest.name];
  assert.equal(entry, "dist/cli.js", "bin paths should use npm's normalized form");
  const entryPath = path.join(root, entry);
  assert.ok(fs.existsSync(entryPath), "bin target should exist in the package");
  assert.ok(fs.readFileSync(entryPath, "utf8").startsWith("#!/usr/bin/env node"));

  const result = spawnSync(process.execPath, [entryPath, "--version"], {
    cwd: root,
    encoding: "utf8",
  });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout.trim(), manifest.version);
});

test("release metadata and addon versions stay in sync with package.json", () => {
  const pluginCfg = fs.readFileSync(path.join(root, "addons", "sceneguard", "plugin.cfg"), "utf8");
  const pluginVersion = pluginCfg.match(/^version="([^"]+)"$/m)?.[1];
  assert.equal(pluginVersion, manifest.version, "plugin.cfg version should match package.json");

  const core = fs.readFileSync(path.join(root, "addons", "sceneguard", "sceneguard_core.gd"), "utf8");
  const coreVersion = core.match(/^const VERSION := "([^"]+)"$/m)?.[1];
  assert.equal(coreVersion, manifest.version, "sceneguard_core.gd VERSION should match package.json");

  const server = JSON.parse(fs.readFileSync(path.join(root, "server.json"), "utf8"));
  assert.equal(server.version, manifest.version, "server.json version should match package.json");
  assert.equal(server.packages[0].version, manifest.version, "server.json package version should match package.json");
  assert.equal(server.name, manifest.mcpName, "server.json name should match package.json mcpName");

  const changelog = fs.readFileSync(path.join(root, "CHANGELOG.md"), "utf8");
  assert.ok(changelog.includes(`## [${manifest.version}]`), "CHANGELOG should have an entry for the current version");

  for (const file of [
    "plugin.cfg",
    "sceneguard.gd",
    "sceneguard_core.gd",
    "runtime_bridge.gd",
    "runtime_logs.gd",
    "README.md",
    "LICENSE",
  ]) {
    assert.ok(fs.existsSync(path.join(root, "addons", "sceneguard", file)), `addon file missing: ${file}`);
  }
  assert.ok(manifest.files.includes("addons/sceneguard"), "npm package should ship the addon folder");
});
