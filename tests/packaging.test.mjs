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
