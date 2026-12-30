import test from "node:test";
import assert from "node:assert/strict";
import path from "node:path";
import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const READ_ONLY_ANNOTATIONS = {
  readOnlyHint: true,
  destructiveHint: false,
  idempotentHint: true,
  openWorldHint: false,
};

function startServer(port) {
  const child = spawn(process.execPath, ["dist/index.js"], {
    cwd: repoRoot,
    env: { ...process.env, SCENEGUARD_PORT: String(port) },
    stdio: ["pipe", "pipe", "pipe"],
  });

  let buffer = "";
  const pending = new Map();
  child.stdout.on("data", (chunk) => {
    buffer += chunk.toString();
    let index;
    while ((index = buffer.indexOf("\n")) >= 0) {
      const line = buffer.slice(0, index);
      buffer = buffer.slice(index + 1);
      if (!line.trim()) continue;
      const msg = JSON.parse(line);
      const handler = pending.get(msg.id);
      if (handler) {
        pending.delete(msg.id);
        handler(msg);
      }
    }
  });
  child.on("exit", (code) => {
    for (const [, handler] of pending) handler({ error: { exitCode: code } });
    pending.clear();
  });

  function send(obj) {
    child.stdin.write(JSON.stringify(obj) + "\n");
  }

  function call(id, method, params) {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        pending.delete(id);
        reject(new Error(`Timed out waiting for ${method}`));
      }, 5000);
      pending.set(id, (msg) => {
        clearTimeout(timer);
        if (msg.error && msg.error.exitCode !== undefined) {
          reject(new Error(`Server exited with code ${msg.error.exitCode} during ${method}`));
        } else {
          resolve(msg);
        }
      });
      send({ jsonrpc: "2.0", id, method, params });
    });
  }

  return { child, send, call };
}

test("stdio server exposes three read-only tools and returns structured errors", async () => {
  const server = startServer(17621);
  try {
    const init = await server.call(1, "initialize", {
      protocolVersion: "2025-06-18",
      capabilities: {},
      clientInfo: { name: "sceneguard-test", version: "0.0.0" },
    });
    assert.equal(init.result.serverInfo.name, "sceneguard-mcp");
    server.send({ jsonrpc: "2.0", method: "notifications/initialized" });

    const list = await server.call(2, "tools/list", {});
    const tools = list.result.tools;
    assert.deepEqual(
      tools.map((tool) => tool.name).sort(),
      ["audit_scene", "get_runtime_logs", "get_scene_tree"],
    );
    for (const tool of tools) {
      assert.deepEqual(tool.annotations, READ_ONLY_ANNOTATIONS, `${tool.name} annotations`);
    }
    const byName = Object.fromEntries(tools.map((tool) => [tool.name, tool]));
    assert.deepEqual(Object.keys(byName.audit_scene.inputSchema.properties).sort(), [
      "checks",
      "depth",
      "max_issues",
      "project",
      "root",
    ]);
    assert.deepEqual(Object.keys(byName.get_scene_tree.inputSchema.properties).sort(), [
      "depth",
      "max_nodes",
      "project",
      "root",
    ]);
    assert.deepEqual(Object.keys(byName.get_runtime_logs.inputSchema.properties).sort(), [
      "limit",
      "project",
    ]);

    const logs = await server.call(3, "tools/call", {
      name: "get_runtime_logs",
      arguments: {},
    });
    assert.equal(logs.result.isError, undefined);
    const logsPayload = JSON.parse(logs.result.content[0].text);
    assert.equal(logsPayload.ok, false);
    assert.equal(logsPayload.error.code, "NO_CONNECTION");

    const tree = await server.call(4, "tools/call", {
      name: "get_scene_tree",
      arguments: { root: "scene" },
    });
    const treePayload = JSON.parse(tree.result.content[0].text);
    assert.equal(treePayload.ok, false);
    assert.equal(treePayload.error.code, "NO_CONNECTION");
  } finally {
    server.child.kill();
    server.child.stdin.end();
  }
});
