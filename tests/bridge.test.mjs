import test from "node:test";
import assert from "node:assert/strict";
import { WebSocket, WebSocketServer } from "ws";
import { GodotBridge } from "../dist/bridge.js";
import { AuditSceneInputSchema, isAuditResponseMessage } from "../dist/schema.js";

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
