import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const cli = path.join(repoRoot, "dist", "cli.js");

function makeProject(projectGodot) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "sceneguard-install-"));
  fs.writeFileSync(path.join(dir, "project.godot"), projectGodot, "utf8");
  return dir;
}

function runCli(args) {
  return execFileSync(process.execPath, [cli, ...args], {
    cwd: repoRoot,
    encoding: "utf8",
  });
}

test("cli --help and --version work without starting MCP", () => {
  const help = runCli(["--help"]);
  assert.match(help, /install-addon/);
  assert.match(help, /npx -y sceneguard-mcp/);
  const version = runCli(["--version"]).trim();
  assert.match(version, /^\d+\.\d+\.\d+$/);
});

test("install-addon copies addon and preserves existing project.godot settings", () => {
  const project = makeProject(
    [
      "config_version=5",
      "",
      "[application]",
      "",
      'config/name="Test Game"',
      "",
      "[autoload]",
      "",
      'SaveManager="*res://src/state/save_manager.gd"',
      "",
      "[editor_plugins]",
      "",
      'enabled=PackedStringArray("res://addons/other/plugin.cfg")',
      "",
    ].join("\n"),
  );
  try {
    const out = runCli(["install-addon", project]);
    assert.match(out, /SceneGuard addon installed/);
    assert.match(out, /editor plugin: enabled/);
    assert.match(out, /runtime autoload: configured/);

    const addon = path.join(project, "addons", "sceneguard");
    for (const file of [
      "plugin.cfg",
      "sceneguard.gd",
      "sceneguard_core.gd",
      "runtime_bridge.gd",
      "runtime_logs.gd",
    ]) {
      assert.equal(fs.existsSync(path.join(addon, file)), true, `${file} should exist`);
    }

    const updated = fs.readFileSync(path.join(project, "project.godot"), "utf8");
    assert.match(updated, /^SaveManager="\*res:\/\/src\/state\/save_manager\.gd"$/m);
    assert.match(updated, /^SceneGuardRuntime="\*res:\/\/addons\/sceneguard\/runtime_bridge\.gd"$/m);
    assert.match(
      updated,
      /^enabled=PackedStringArray\("res:\/\/addons\/other\/plugin\.cfg", "res:\/\/addons\/sceneguard\/plugin\.cfg"\)$/m,
    );
    assert.match(updated, /^config\/name="Test Game"$/m);

    // Running again is idempotent.
    const again = runCli(["install-addon", project]);
    assert.match(again, /editor plugin: already enabled/);
    assert.match(again, /runtime autoload: already configured/);
    const updatedAgain = fs.readFileSync(path.join(project, "project.godot"), "utf8");
    assert.equal(updatedAgain.match(/SceneGuardRuntime=/g)?.length, 1);
    assert.equal(updatedAgain.match(/res:\/\/addons\/sceneguard\/plugin\.cfg/g)?.length, 1);
  } finally {
    fs.rmSync(project, { recursive: true, force: true });
  }
});

test("install-addon creates missing sections and supports opt-out flags", () => {
  const project = makeProject('config_version=5\n\n[application]\n\nconfig/name="Bare Game"\n');
  try {
    runCli(["install-addon", project, "--no-plugin", "--no-autoload"]);
    const skipped = fs.readFileSync(path.join(project, "project.godot"), "utf8");
    assert.doesNotMatch(skipped, /\[editor_plugins\]/);
    assert.doesNotMatch(skipped, /\[autoload\]/);
    assert.equal(fs.existsSync(path.join(project, "addons", "sceneguard", "plugin.cfg")), true);

    const project2 = makeProject('config_version=5\n\n[application]\n\nconfig/name="Bare Game"\n');
    try {
      runCli(["install-addon", project2]);
      const created = fs.readFileSync(path.join(project2, "project.godot"), "utf8");
      assert.match(created, /\[autoload\]/);
      assert.match(created, /SceneGuardRuntime="\*res:\/\/addons\/sceneguard\/runtime_bridge\.gd"/);
      assert.match(created, /\[editor_plugins\]/);
      assert.match(created, /enabled=PackedStringArray\("res:\/\/addons\/sceneguard\/plugin\.cfg"\)/);
    } finally {
      fs.rmSync(project2, { recursive: true, force: true });
    }
  } finally {
    fs.rmSync(project, { recursive: true, force: true });
  }
});

test("install-addon fails clearly when project.godot is missing", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "sceneguard-no-project-"));
  try {
    assert.throws(() => runCli(["install-addon", dir]), /No project\.godot found/);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
