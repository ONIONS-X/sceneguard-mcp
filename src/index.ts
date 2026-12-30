import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { GodotBridge } from "./bridge.js";
import {
  AuditSceneInputSchema,
  RuntimeLogsInputSchema,
  SceneTreeInputSchema,
  type AuditSceneInput,
  type RuntimeLogsInput,
  type SceneTreeInput,
  type ToolPayload,
} from "./schema.js";

function readVersion(): string {
  try {
    const packageFile = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "package.json");
    const parsed = JSON.parse(fs.readFileSync(packageFile, "utf8")) as { version?: unknown };
    return typeof parsed.version === "string" ? parsed.version : "0.0.0";
  } catch {
    return "0.0.0";
  }
}

function asTextResult(payload: ToolPayload) {
  return {
    content: [{ type: "text" as const, text: JSON.stringify(payload) }],
  };
}

function internalError(tool: string, err: unknown) {
  const msg = err instanceof Error ? err.message : String(err);
  console.error(`[sceneguard] ${tool} internal error: ${msg}`);
  return asTextResult({ ok: false, error: { code: "INTERNAL", msg } });
}

const READ_ONLY_ANNOTATIONS = {
  readOnlyHint: true,
  destructiveHint: false,
  idempotentHint: true,
  openWorldHint: false,
};

async function main(): Promise<void> {
  // Critical: never use console.log() on stdio MCP servers.
  const bridge = new GodotBridge();
  const server = new McpServer({
    name: "sceneguard-mcp",
    version: readVersion(),
  });

  server.registerTool(
    "audit_scene",
    {
      description:
        "Read-only Godot scene/UI diagnostic. Returns deterministic layout, text clipping, click blocking, signal, and NodePath issues only.",
      inputSchema: AuditSceneInputSchema,
      annotations: READ_ONLY_ANNOTATIONS,
    },
    async (args: AuditSceneInput) => {
      try {
        const payload = await bridge.audit(args);
        return asTextResult(payload);
      } catch (err) {
        return internalError("audit_scene", err);
      }
    },
  );

  server.registerTool(
    "get_scene_tree",
    {
      description:
        "Read-only Godot scene tree. Returns a compact list of nodes under a scene, running game, or node path with paths, classes, depth, visibility, and attached scripts. Does not audit or edit the scene.",
      inputSchema: SceneTreeInputSchema,
      annotations: READ_ONLY_ANNOTATIONS,
    },
    async (args: SceneTreeInput) => {
      try {
        const payload = await bridge.getSceneTree(args);
        return asTextResult(payload);
      } catch (err) {
        return internalError("get_scene_tree", err);
      }
    },
  );

  server.registerTool(
    "get_runtime_logs",
    {
      description:
        "Read-only Godot runtime log capture. Returns recent errors and warnings from the running game on Godot 4.5 or newer; on Godot 4.3 and 4.4 it returns supported:false with a reason. Requires runtime_bridge.gd as an autoload.",
      inputSchema: RuntimeLogsInputSchema,
      annotations: READ_ONLY_ANNOTATIONS,
    },
    async (args: RuntimeLogsInput) => {
      try {
        const payload = await bridge.getRuntimeLogs(args);
        return asTextResult(payload);
      } catch (err) {
        return internalError("get_runtime_logs", err);
      }
    },
  );

  const transport = new StdioServerTransport();
  await server.connect(transport);
  console.error("[sceneguard] mcp stdio server ready");

  const shutdown = async (signal: string) => {
    console.error(`[sceneguard] shutting down (${signal})`);
    try {
      await bridge.close();
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      console.error(`[sceneguard] shutdown error: ${msg}`);
    }
    // Let stdio transport close naturally; exit explicitly for safety.
    process.exit(0);
  };

  process.on("SIGINT", () => {
    void shutdown("SIGINT");
  });
  process.on("SIGTERM", () => {
    void shutdown("SIGTERM");
  });
}

main().catch((err) => {
  const msg = err instanceof Error ? err.stack ?? err.message : String(err);
  console.error(`[sceneguard] fatal: ${msg}`);
  process.exit(1);
});
