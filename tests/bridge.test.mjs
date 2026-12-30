import test from "node:test";
import assert from "node:assert/strict";
import { WebSocket, WebSocketServer } from "ws";
import { GodotBridge } from "../dist/bridge.js";
import {
  AuditSceneInputSchema,
  RuntimeLogsInputSchema,
  SceneTreeInputSchema,
  isAuditResponseMessage,
  isRuntimeLogsResponseMessage,
  isSceneTreeResponseMessage,
} from "../dist/schema.js";

const BASE_INPUT = {
  root: "scene",
  checks: ["layout", "signals", "paths"],
  depth: 16,
  max_issues: 100,
};

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function withBridge(port, fn) {
  const bridge = new GodotBridge(port);
  try {
    return await fn(bridge, port);
  } finally {
    await bridge.close();
  }
}

async function openGodot(port, hello = {}) {
  const ws = new WebSocket(`ws://127.0.0.1:${port}`);
  await new Promise((resolve, reject) => {
    ws.once("open", resolve);
    ws.once("error", reject);
  });
  ws.send(
    JSON.stringify({
      type: "hello",
      plugin: "sceneguard",
      version: "0.3.0",
      godot: "4.8-test",
      project: "TestGame",
      role: "editor",
      ...hello,
    }),
  );
  await sleep(30);
  return ws;
}

async function closeWs(ws) {
  if (!ws || ws.readyState === WebSocket.CLOSED) return;
  await new Promise((resolve) => {
    ws.once("close", resolve);
    ws.close();
    setTimeout(() => {
      try {
        ws.terminate();
      } catch {
        // ignore
      }
      resolve();
    }, 500);
  });
}

function onAuditRequest(ws, handler) {
  ws.on("message", (data) => {
    const msg = JSON.parse(String(data));
    if (msg.type === "audit_scene") {
      handler(msg);
    }
  });
}

function okResponse(msg, overrides = {}) {
  return {
    type: "audit_result",
    id: msg.id,
    ok: true,
    result: {
      root: "res://main.tscn",
      source: "scene",
      issues: [],
      stats: {
        scanned: 1,
        issues: 0,
        truncated: false,
        checks: msg.checks,
      },
      ...overrides,
    },
  };
}

test("no connection returns NO_CONNECTION", async () => {
  await withBridge(17600, async (bridge) => {
    const res = await bridge.audit(BASE_INPUT);
    assert.equal(res.ok, false);
    assert.equal(res.error.code, "NO_CONNECTION");
  });
});

test("successful audit with project filter and valid issues", async () => {
  await withBridge(17601, async (bridge, port) => {
    const ws = await openGodot(port, { project: "MyGame" });
    onAuditRequest(ws, (msg) => {
      ws.send(
        JSON.stringify(
          okResponse(msg, {
            issues: [{ code: "NEG_SIZE", path: "Main/Box", rect: [0, 0, 0, 40] }],
            stats: { scanned: 2, issues: 1, truncated: false, checks: msg.checks },
          }),
        ),
      );
    });
    try {
      const res = await bridge.audit({ ...BASE_INPUT, project: "MyGame" });
      assert.equal(res.ok, true);
      assert.equal(res.root, "res://main.tscn");
      assert.equal(res.issues.length, 1);
      assert.equal(res.issues[0].code, "NEG_SIZE");
      assert.equal(res.stats.issues, 1);
      assert.equal(res.stats.truncated, false);
    } finally {
      await closeWs(ws);
    }
  });
});

test("malformed ok:true response returns BAD_RESPONSE", async () => {
  await withBridge(17602, async (bridge, port) => {
    const ws = await openGodot(port);
    onAuditRequest(ws, (msg) => {
      ws.send(
        JSON.stringify({
          type: "audit_result",
          id: msg.id,
          ok: true,
          result: { root: "res://main.tscn", source: "scene" },
        }),
      );
    });
    try {
      const res = await bridge.audit(BASE_INPUT);
      assert.equal(res.ok, false);
      assert.equal(res.error.code, "BAD_RESPONSE");
    } finally {
      await closeWs(ws);
    }
  });
});

test("invalid issue shape returns BAD_RESPONSE", async () => {
  await withBridge(17603, async (bridge, port) => {
    const ws = await openGodot(port);
    onAuditRequest(ws, (msg) => {
      ws.send(
        JSON.stringify(
          okResponse(msg, {
            issues: [{ code: "NEG_SIZE", path: "Main/Box" }],
            stats: { scanned: 1, issues: 1, truncated: false, checks: msg.checks },
          }),
        ),
      );
    });
    try {
      const res = await bridge.audit(BASE_INPUT);
      assert.equal(res.ok, false);
      assert.equal(res.error.code, "BAD_RESPONSE");
    } finally {
      await closeWs(ws);
    }
  });
});

test("malformed audit_result matching pending id returns BAD_RESPONSE", async () => {
  await withBridge(17604, async (bridge, port) => {
    const ws = await openGodot(port);
    onAuditRequest(ws, (msg) => {
      ws.send(JSON.stringify({ type: "audit_result", id: msg.id, ok: "nope" }));
    });
    try {
      const res = await bridge.audit(BASE_INPUT);
      assert.equal(res.ok, false);
      assert.equal(res.error.code, "BAD_RESPONSE");
    } finally {
      await closeWs(ws);
    }
  });
});

test("non-JSON response returns BAD_RESPONSE", async () => {
  await withBridge(17605, async (bridge, port) => {
    const ws = await openGodot(port);
    onAuditRequest(ws, () => {
      ws.send("not json at all");
    });
    try {
      const res = await bridge.audit(BASE_INPUT);
      assert.equal(res.ok, false);
      assert.equal(res.error.code, "BAD_RESPONSE");
    } finally {
      await closeWs(ws);
    }
  });
});

test("multiple connections require project filter", async () => {
  await withBridge(17606, async (bridge, port) => {
    const wsA = await openGodot(port, { project: "GameA" });
    const wsB = await openGodot(port, { project: "GameB" });
    try {
      const res = await bridge.audit(BASE_INPUT);
      assert.equal(res.ok, false);
      assert.equal(res.error.code, "MULTIPLE_CONNECTIONS");
      assert.match(res.error.msg, /GameA/);
      assert.match(res.error.msg, /GameB/);
    } finally {
      await closeWs(wsA);
      await closeWs(wsB);
    }
  });
});

test("role routing selects editor for scene, runtime for running, runtime-first for paths", async () => {
  await withBridge(17607, async (bridge, port) => {
    const editor = await openGodot(port, { project: "MyGame", role: "editor" });
    const runtime = await openGodot(port, { project: "MyGame", role: "runtime" });
    onAuditRequest(editor, (msg) => {
      editor.send(
        JSON.stringify(
          okResponse(msg, {
            root: "EDITOR",
            source: "scene",
            stats: { scanned: 1, issues: 0, truncated: false, checks: msg.checks },
          }),
        ),
      );
    });
    onAuditRequest(runtime, (msg) => {
      runtime.send(
        JSON.stringify(
          okResponse(msg, {
            root: "RUNTIME",
            source: "running",
            stats: { scanned: 1, issues: 0, truncated: false, checks: msg.checks },
          }),
        ),
      );
    });
    try {
      const scene = await bridge.audit({ ...BASE_INPUT, root: "scene" });
      assert.equal(scene.ok, true);
      assert.equal(scene.root, "EDITOR");

      const running = await bridge.audit({ ...BASE_INPUT, root: "running" });
      assert.equal(running.ok, true);
      assert.equal(running.root, "RUNTIME");
      assert.equal(running.source, "running");

      const path = await bridge.audit({ ...BASE_INPUT, root: "/root/Main/UI" });
      assert.equal(path.ok, true);
      assert.equal(path.root, "RUNTIME");
    } finally {
      await closeWs(editor);
      await closeWs(runtime);
    }
  });
});

test("runtime-only bridge rejects scene root with NO_CONNECTION", async () => {
  await withBridge(17608, async (bridge, port) => {
    const runtime = await openGodot(port, { project: "MyGame", role: "runtime" });
    try {
      const res = await bridge.audit({ ...BASE_INPUT, root: "scene" });
      assert.equal(res.ok, false);
      assert.equal(res.error.code, "NO_CONNECTION");
      assert.match(res.error.msg, /editor bridge/i);
    } finally {
      await closeWs(runtime);
    }
  });
});

test("unknown project filter reports connected project names", async () => {
  await withBridge(17609, async (bridge, port) => {
    const ws = await openGodot(port, { project: "RealGame" });
    try {
      const res = await bridge.audit({ ...BASE_INPUT, project: "OtherGame" });
      assert.equal(res.ok, false);
      assert.equal(res.error.code, "NO_CONNECTION");
      assert.match(res.error.msg, /RealGame/);
    } finally {
      await closeWs(ws);
    }
  });
});

test("port already in use returns clear INTERNAL error instead of NO_CONNECTION", async () => {
  const port = 17610;
  const blocker = new WebSocketServer({ host: "127.0.0.1", port });
  await new Promise((resolve, reject) => {
    blocker.once("listening", resolve);
    blocker.once("error", reject);
  });
  const bridge = new GodotBridge(port);
  try {
    const res = await bridge.audit(BASE_INPUT);
    assert.equal(res.ok, false);
    assert.equal(res.error.code, "INTERNAL");
    assert.match(res.error.msg, /cannot listen/i);
    assert.match(res.error.msg, new RegExp(String(port)));
    assert.match(res.error.msg, /already be using this port/i);
  } finally {
    await bridge.close();
    await new Promise((resolve) => blocker.close(() => resolve()));
  }
});

test("browser-origin WebSocket connections are rejected", async () => {
  await withBridge(17611, async (bridge, port) => {
    const ws = new WebSocket(`ws://127.0.0.1:${port}`, { origin: "https://evil.example" });
    const outcome = await new Promise((resolve) => {
      ws.once("open", () => resolve("open"));
      ws.once("error", (err) => resolve(err.message));
    });
    assert.match(String(outcome), /403|Unexpected server response/i);
    const res = await bridge.audit(BASE_INPUT);
    assert.equal(res.ok, false);
    assert.equal(res.error.code, "NO_CONNECTION");
  });
});

test("oversized WebSocket frames are rejected", async () => {
  await withBridge(17612, async (bridge, port) => {
    const ws = await openGodot(port, { project: "BigFrameGame" });
    const closed = new Promise((resolve) => ws.once("close", (code) => resolve(code)));
    ws.send("x".repeat(1024 * 1024 + 128));
    const code = await closed;
    assert.equal(code, 1009);
    const res = await bridge.audit(BASE_INPUT);
    assert.equal(res.ok, false);
    assert.equal(res.error.code, "NO_CONNECTION");
  });
});

test("successful audit accepts CLICK_BLOCKED and TEXT_CLIPPED issues", async () => {
  await withBridge(17613, async (bridge, port) => {
    const ws = await openGodot(port, { project: "MyGame" });
    const issues = [
      { code: "CLICK_BLOCKED", path: "UI/Button", blocked_by: "UI/Overlay", point: [70, 40] },
      { code: "TEXT_CLIPPED", path: "UI/Label", rect: [10, 10, 70, 23], content: [220, 23], axes: "x" },
      { code: "TEXT_CLIPPED", path: "UI/Rich", rect: [10, 40, 120, 40], content: [79, 138], axes: "y" },
    ];
    onAuditRequest(ws, (msg) => {
      ws.send(
        JSON.stringify(
          okResponse(msg, {
            issues,
            stats: { scanned: 3, issues: issues.length, truncated: false, checks: msg.checks },
          }),
        ),
      );
    });
    try {
      const res = await bridge.audit(BASE_INPUT);
      assert.equal(res.ok, true);
      assert.deepEqual(
        res.issues.map((issue) => issue.code),
        ["CLICK_BLOCKED", "TEXT_CLIPPED", "TEXT_CLIPPED"],
      );
      assert.equal(res.issues[0].blocked_by, "UI/Overlay");
      assert.equal(res.issues[2].axes, "y");
    } finally {
      await closeWs(ws);
    }
  });
});

test("malformed CLICK_BLOCKED or TEXT_CLIPPED issue returns BAD_RESPONSE", async () => {
  const base = {
    type: "audit_result",
    id: "sg-1",
    ok: true,
    result: {
      root: "res://main.tscn",
      source: "scene",
      stats: { scanned: 1, issues: 1, truncated: false, checks: ["layout"] },
    },
  };
  const withIssue = (issue) => ({
    ...base,
    result: { ...base.result, issues: [issue] },
  });
  assert.equal(
    isAuditResponseMessage(withIssue({ code: "CLICK_BLOCKED", path: "UI/Button", blocked_by: "UI/Overlay", point: [70, 40] })),
    true,
  );
  assert.equal(
    isAuditResponseMessage(withIssue({ code: "CLICK_BLOCKED", path: "UI/Button", point: [70, 40] })),
    false,
  );
  assert.equal(
    isAuditResponseMessage(withIssue({ code: "CLICK_BLOCKED", path: "UI/Button", blocked_by: "UI/Overlay", point: [70] })),
    false,
  );
  assert.equal(
    isAuditResponseMessage(withIssue({ code: "TEXT_CLIPPED", path: "UI/Label", rect: [0, 0, 70, 23], content: [220, 23], axes: "x" })),
    true,
  );
  assert.equal(
    isAuditResponseMessage(withIssue({ code: "TEXT_CLIPPED", path: "UI/Label", rect: [0, 0, 70, 23], content: [220, 23], axes: "z" })),
    false,
  );
  assert.equal(
    isAuditResponseMessage(withIssue({ code: "TEXT_CLIPPED", path: "UI/Label", rect: [0, 0, 70, 23], axes: "x" })),
    false,
  );

  await withBridge(17614, async (bridge, port) => {
    const ws = await openGodot(port, { project: "MyGame" });
    onAuditRequest(ws, (msg) => {
      ws.send(
        JSON.stringify(
          okResponse(msg, {
            issues: [{ code: "CLICK_BLOCKED", path: "UI/Button", blocked_by: "UI/Overlay" }],
            stats: { scanned: 1, issues: 1, truncated: false, checks: msg.checks },
          }),
        ),
      );
    });
    try {
      const res = await bridge.audit(BASE_INPUT);
      assert.equal(res.ok, false);
      assert.equal(res.error.code, "BAD_RESPONSE");
    } finally {
      await closeWs(ws);
    }
  });
});

test("input schema rejects oversized roots and control characters", () => {
  assert.equal(AuditSceneInputSchema.safeParse({ root: "a".repeat(2000) }).success, false);
  assert.equal(AuditSceneInputSchema.safeParse({ root: "scene\ninjected" }).success, false);
  assert.equal(AuditSceneInputSchema.safeParse({ root: "scene" }).success, true);
});

function onTypedRequest(ws, type, handler) {
  ws.on("message", (data) => {
    const msg = JSON.parse(String(data));
    if (msg.type === type) handler(msg);
  });
}

function treeResponse(msg, overrides = {}) {
  return {
    type: "scene_tree_result",
    id: msg.id,
    ok: true,
    result: {
      root: "res://main.tscn",
      source: "scene",
      nodes: [
        { path: "Main", class: "Control", depth: 0, visible: true },
        { path: "Box", class: "PanelContainer", depth: 1, visible: true, script: "res://box.gd" },
      ],
      stats: { returned: 2, truncated: false },
      ...overrides,
    },
  };
}

function logsResponse(msg, overrides = {}) {
  return {
    type: "runtime_logs_result",
    id: msg.id,
    ok: true,
    result: {
      supported: true,
      entries: [
        {
          level: "warning",
          message: "warning text",
          function: "_ready",
          file: "res://main.gd",
          line: 12,
        },
        { level: "script", message: "Cannot call method on a null value.", function: "_process" },
      ],
      stats: { buffered: 3, returned: 2, dropped: 1, capacity: 200 },
      ...overrides,
    },
  };
}

test("get_scene_tree routes like audit_scene and returns nodes", async () => {
  await withBridge(17615, async (bridge, port) => {
    const editor = await openGodot(port, { project: "MyGame", role: "editor" });
    const runtime = await openGodot(port, { project: "MyGame", role: "runtime" });
    const editorRequests = [];
    onTypedRequest(editor, "get_scene_tree", (msg) => {
      editorRequests.push(msg);
      editor.send(
        JSON.stringify(
          treeResponse(msg, {
            root: "EDITOR_TREE",
            source: "scene",
            stats: { returned: 2, truncated: true },
          }),
        ),
      );
    });
    onTypedRequest(runtime, "get_scene_tree", (msg) => {
      runtime.send(
        JSON.stringify(
          treeResponse(msg, {
            root: "RUNTIME_TREE",
            source: "running",
            nodes: [{ path: "Main", class: "Node", depth: 0 }],
            stats: { returned: 1, truncated: false },
          }),
        ),
      );
    });
    try {
      const scene = await bridge.getSceneTree({
        root: "scene",
        depth: 12,
        max_nodes: 50,
        project: "MyGame",
      });
      assert.equal(scene.ok, true);
      assert.equal(scene.root, "EDITOR_TREE");
      assert.equal(scene.source, "scene");
      assert.equal(scene.nodes.length, 2);
      assert.equal(scene.nodes[1].script, "res://box.gd");
      assert.equal(scene.stats.returned, 2);
      assert.equal(scene.stats.truncated, true);
      assert.equal(editorRequests.length, 1);
      assert.equal(editorRequests[0].type, "get_scene_tree");
      assert.equal(editorRequests[0].depth, 12);
      assert.equal(editorRequests[0].max_nodes, 50);

      const running = await bridge.getSceneTree({ root: "running", depth: 8, max_nodes: 200 });
      assert.equal(running.ok, true);
      assert.equal(running.root, "RUNTIME_TREE");
      assert.equal(running.source, "running");
      assert.equal(running.nodes.length, 1);
      assert.equal(running.nodes[0].visible, undefined);

      const byPath = await bridge.getSceneTree({ root: "/root/Main/UI", depth: 8, max_nodes: 200 });
      assert.equal(byPath.ok, true);
      assert.equal(byPath.root, "RUNTIME_TREE");
    } finally {
      await closeWs(editor);
      await closeWs(runtime);
    }
  });
});

test("get_scene_tree error and malformed responses", async () => {
  await withBridge(17616, async (bridge, port) => {
    const ws = await openGodot(port, { project: "MyGame" });
    let mode = "error";
    onTypedRequest(ws, "get_scene_tree", (msg) => {
      if (mode === "error") {
        ws.send(
          JSON.stringify({
            type: "scene_tree_result",
            id: msg.id,
            ok: false,
            error: { code: "BAD_ROOT", msg: "Node path not found: /nope" },
          }),
        );
      } else if (mode === "wrong-type") {
        ws.send(
          JSON.stringify({
            type: "audit_result",
            id: msg.id,
            ok: false,
            error: { code: "BAD_ROOT", msg: "wrong result type" },
          }),
        );
      } else {
        ws.send(
          JSON.stringify(
            treeResponse(msg, {
              stats: { returned: 9, truncated: false },
            }),
          ),
        );
      }
    });
    try {
      const err = await bridge.getSceneTree({ root: "/nope", depth: 8, max_nodes: 200 });
      assert.equal(err.ok, false);
      assert.equal(err.error.code, "BAD_ROOT");
      assert.match(err.error.msg, /Node path not found/);

      mode = "malformed";
      const bad = await bridge.getSceneTree({ root: "scene", depth: 8, max_nodes: 200 });
      assert.equal(bad.ok, false);
      assert.equal(bad.error.code, "BAD_RESPONSE");

      mode = "wrong-type";
      const started = Date.now();
      const mismatch = await bridge.getSceneTree({ root: "scene", depth: 8, max_nodes: 200 });
      assert.equal(mismatch.ok, false);
      assert.equal(mismatch.error.code, "BAD_RESPONSE");
      assert.match(mismatch.error.msg, /Expected scene_tree_result from Godot, got audit_result/);
      assert.ok(Date.now() - started < 1500, "wrong result type should fail fast, not wait for TIMEOUT");
    } finally {
      await closeWs(ws);
    }
  });

  const base = {
    type: "scene_tree_result",
    id: "sg-1",
    ok: true,
    result: {
      root: "res://main.tscn",
      source: "scene",
      nodes: [{ path: "Main", class: "Control", depth: 0, visible: true }],
      stats: { returned: 1, truncated: false },
    },
  };
  assert.equal(isSceneTreeResponseMessage(base), true);
  assert.equal(
    isSceneTreeResponseMessage({
      ...base,
      result: { ...base.result, nodes: [{ path: "Main", depth: 0 }] },
    }),
    false,
  );
  assert.equal(
    isSceneTreeResponseMessage({ ...base, result: { ...base.result, stats: { returned: 2, truncated: false } } }),
    false,
  );
  assert.equal(
    isSceneTreeResponseMessage({ ...base, result: { ...base.result, source: "editor" } }),
    false,
  );
  assert.equal(
    isSceneTreeResponseMessage({
      ...base,
      result: { ...base.result, nodes: [{ path: "Main", class: "Control", depth: 0, script: 5 }] },
    }),
    false,
  );
  assert.equal(
    isSceneTreeResponseMessage({
      type: "scene_tree_result",
      id: "sg-1",
      ok: false,
      error: { code: "BAD_ROOT", msg: "missing" },
    }),
    true,
  );
});

test("get_runtime_logs uses the runtime bridge and returns captured logs", async () => {
  await withBridge(17617, async (bridge, port) => {
    const editor = await openGodot(port, { project: "MyGame", role: "editor" });
    const runtime = await openGodot(port, { project: "MyGame", role: "runtime" });
    let editorReceived = 0;
    let runtimeRequest = null;
    onTypedRequest(editor, "get_runtime_logs", () => {
      editorReceived += 1;
    });
    onTypedRequest(runtime, "get_runtime_logs", (msg) => {
      runtimeRequest = msg;
      runtime.send(JSON.stringify(logsResponse(msg)));
    });
    try {
      const res = await bridge.getRuntimeLogs({ limit: 2, project: "MyGame" });
      assert.equal(res.ok, true);
      assert.equal(res.supported, true);
      assert.equal(res.reason, undefined);
      assert.equal(res.entries.length, 2);
      assert.equal(res.entries[0].level, "warning");
      assert.equal(res.entries[0].file, "res://main.gd");
      assert.equal(res.entries[1].level, "script");
      assert.equal(res.entries[1].file, undefined);
      assert.deepEqual(res.stats, { buffered: 3, returned: 2, dropped: 1, capacity: 200 });
      assert.equal(editorReceived, 0);
      assert.equal(runtimeRequest.limit, 2);
    } finally {
      await closeWs(editor);
      await closeWs(runtime);
    }
  });
});

test("get_runtime_logs passes through supported:false on Godot 4.3 and 4.4", async () => {
  await withBridge(17618, async (bridge, port) => {
    const runtime = await openGodot(port, { project: "MyGame", role: "runtime", godot: "4.4" });
    onTypedRequest(runtime, "get_runtime_logs", (msg) => {
      runtime.send(
        JSON.stringify(
          logsResponse(msg, {
            supported: false,
            reason: "Runtime log capture requires Godot 4.5 or newer (connected: Godot 4.4).",
            entries: [],
            stats: { buffered: 0, returned: 0, dropped: 0, capacity: 0 },
          }),
        ),
      );
    });
    try {
      const res = await bridge.getRuntimeLogs({ limit: 50 });
      assert.equal(res.ok, true);
      assert.equal(res.supported, false);
      assert.match(res.reason, /Godot 4.5 or newer/);
      assert.deepEqual(res.entries, []);
      assert.equal(res.stats.returned, 0);
    } finally {
      await closeWs(runtime);
    }
  });
});

test("get_runtime_logs needs a runtime bridge, not an editor", async () => {
  await withBridge(17619, async (bridge, port) => {
    const editor = await openGodot(port, { project: "MyGame", role: "editor" });
    try {
      const res = await bridge.getRuntimeLogs({ limit: 50 });
      assert.equal(res.ok, false);
      assert.equal(res.error.code, "NO_CONNECTION");
      assert.match(res.error.msg, /runtime_bridge\.gd/);
      assert.match(res.error.msg, /editor:MyGame/);
    } finally {
      await closeWs(editor);
    }
  });
});

test("get_runtime_logs malformed responses are rejected", async () => {
  await withBridge(17620, async (bridge, port) => {
    const ws = await openGodot(port, { project: "MyGame", role: "runtime" });
    onTypedRequest(ws, "get_runtime_logs", (msg) => {
      ws.send(
        JSON.stringify(
          logsResponse(msg, {
            entries: [{ level: "info", message: "not a valid level" }],
            stats: { buffered: 1, returned: 1, dropped: 0, capacity: 200 },
          }),
        ),
      );
    });
    try {
      const res = await bridge.getRuntimeLogs({ limit: 10 });
      assert.equal(res.ok, false);
      assert.equal(res.error.code, "BAD_RESPONSE");
    } finally {
      await closeWs(ws);
    }
  });

  const base = {
    type: "runtime_logs_result",
    id: "sg-1",
    ok: true,
    result: {
      supported: true,
      entries: [{ level: "error", message: "line one\nline two\tindented" }],
      stats: { buffered: 1, returned: 1, dropped: 0, capacity: 200 },
    },
  };
  assert.equal(isRuntimeLogsResponseMessage(base), true);
  assert.equal(
    isRuntimeLogsResponseMessage({
      ...base,
      result: { ...base.result, entries: [{ level: "error", message: "" }] },
    }),
    false,
  );
  assert.equal(
    isRuntimeLogsResponseMessage({
      ...base,
      result: { ...base.result, entries: [{ level: "error", message: "bad\u0001text" }] },
    }),
    false,
  );
  assert.equal(
    isRuntimeLogsResponseMessage({
      ...base,
      result: {
        ...base.result,
        entries: [{ level: "error", message: "line one", function: "bad\nfn" }],
      },
    }),
    false,
  );
  assert.equal(
    isRuntimeLogsResponseMessage({
      ...base,
      result: {
        ...base.result,
        entries: [{ level: "error", message: "line one", file: "res://bad\tfile.gd" }],
      },
    }),
    false,
  );
  assert.equal(
    isRuntimeLogsResponseMessage({
      ...base,
      result: {
        ...base.result,
        entries: [{ level: "error", message: "line one\r\nline\ttwo", function: "ok_fn", file: "res://ok.gd" }],
      },
    }),
    true,
  );
  assert.equal(
    isRuntimeLogsResponseMessage({
      ...base,
      result: {
        ...base.result,
        entries: [{ level: "error", message: "x" }],
        stats: { buffered: 1, returned: 2, dropped: 0, capacity: 200 },
      },
    }),
    false,
  );
  assert.equal(
    isRuntimeLogsResponseMessage({
      ...base,
      result: { supported: false, entries: [], stats: { buffered: 0, returned: 0, dropped: 0, capacity: 0 } },
    }),
    false,
  );
  assert.equal(
    isRuntimeLogsResponseMessage({
      ...base,
      result: {
        supported: false,
        reason: "Runtime log capture requires Godot 4.5 or newer.",
        entries: [],
        stats: { buffered: 0, returned: 0, dropped: 0, capacity: 0 },
      },
    }),
    true,
  );
  assert.equal(
    isRuntimeLogsResponseMessage({
      type: "runtime_logs_result",
      id: "sg-1",
      ok: false,
      error: { code: "TIMEOUT", msg: "slow" },
    }),
    true,
  );
});

test("scene tree and runtime logs input schemas apply defaults and bounds", () => {
  const tree = SceneTreeInputSchema.parse({});
  assert.equal(tree.root, "scene");
  assert.equal(tree.depth, 8);
  assert.equal(tree.max_nodes, 200);
  assert.equal(SceneTreeInputSchema.safeParse({ root: "a".repeat(2000) }).success, false);
  assert.equal(SceneTreeInputSchema.safeParse({ depth: 65 }).success, false);
  assert.equal(SceneTreeInputSchema.safeParse({ max_nodes: 1001 }).success, false);
  assert.equal(SceneTreeInputSchema.safeParse({ depth: 64, max_nodes: 1000 }).success, true);

  const logs = RuntimeLogsInputSchema.parse({});
  assert.equal(logs.limit, 50);
  assert.equal(RuntimeLogsInputSchema.safeParse({ limit: 0 }).success, false);
  assert.equal(RuntimeLogsInputSchema.safeParse({ limit: 101 }).success, false);
  assert.equal(RuntimeLogsInputSchema.safeParse({ project: "MyGame", limit: 100 }).success, true);
});
