import { WebSocketServer, WebSocket, type RawData } from "ws";
import {
  type AuditError,
  type AuditErrorResult,
  type AuditRequestMessage,
  type AuditResult,
  type AuditSceneInput,
  type AuditToolPayload,
  type BridgeRole,
  type HelloMessage,
  isAuditResponseMessage,
  isHelloMessage,
} from "./schema.js";

type Client = {
  ws: WebSocket;
  hello: HelloMessage;
  role: BridgeRole;
};

type Pending = {
  id: string;
  resolve: (value: AuditToolPayload) => void;
  timer: NodeJS.Timeout;
};

const DEFAULT_PORT = 6550;
const REQUEST_TIMEOUT_MS = 3000;
// Godot audit results are small (at most 500 issues). Cap frames so a stuck or
// hostile client cannot make the server allocate huge buffers.
const MAX_PAYLOAD_BYTES = 1024 * 1024;
const MAX_BRIDGE_CONNECTIONS = 32;

function parsePort(raw: string | undefined): number {
  if (raw === undefined || raw.trim() === "") return DEFAULT_PORT;
  const port = Number(raw);
  if (Number.isInteger(port) && port >= 1 && port <= 65535) return port;
  console.error(`[sceneguard] invalid SCENEGUARD_PORT, using ${DEFAULT_PORT}`);
  return DEFAULT_PORT;
}

function toError(code: AuditError["code"], msg: string): AuditErrorResult {
  return { ok: false, error: { code, msg } };
}

function safeJsonParse(raw: string): unknown | null {
  try {
    return JSON.parse(raw);
  } catch {
    return null;
  }
}

function rawToString(data: RawData): string {
  if (typeof data === "string") return data;
  if (Array.isArray(data)) return Buffer.concat(data).toString("utf8");
  if (data instanceof ArrayBuffer) return Buffer.from(data).toString("utf8");
  return Buffer.from(data).toString("utf8");
}

type ListenState = "starting" | "listening" | "error";

export class GodotBridge {
  private readonly port: number;
  private readonly wss: WebSocketServer;
  private readonly clients = new Set<Client>();
  private readonly pendingByWs = new Map<WebSocket, Pending>();
  private readonly ready: Promise<void>;
  private listenState: ListenState = "starting";
  private listenError: string | null = null;
  private nextId = 1;

  constructor(port = parsePort(process.env.SCENEGUARD_PORT)) {
    this.port = Number.isInteger(port) && port >= 1 && port <= 65535 ? port : parsePort(undefined);
    this.wss = new WebSocketServer({
      host: "127.0.0.1",
      port: this.port,
      maxPayload: MAX_PAYLOAD_BYTES,
      verifyClient: (info, cb) => {
        // Browsers always send Origin on WebSocket handshakes. Node and Godot
        // clients do not. Reject browser pages so a random website cannot pose
        // as a bridge and feed made-up issues to the AI agent.
        if (info.req.headers.origin) {
          console.error("[sceneguard] rejected ws connection with browser Origin header");
          cb(false, 403, "Forbidden");
          return;
        }
        if (this.wss.clients.size >= MAX_BRIDGE_CONNECTIONS) {
          cb(false, 503, "Too many connections");
          return;
        }
        cb(true);
      },
    });

    this.ready = new Promise<void>((resolve) => {
      this.wss.on("connection", (ws) => this.onConnection(ws));
      this.wss.on("listening", () => {
        this.listenState = "listening";
        console.error(`[sceneguard] ws listening on 127.0.0.1:${this.port}`);
        resolve();
      });
      this.wss.on("error", (err) => {
        this.listenError = err.message;
        if (this.listenState === "starting") {
          this.listenState = "error";
        }
        console.error(`[sceneguard] ws server error: ${err.message}`);
        resolve();
      });
    });
  }

  async close(): Promise<void> {
    await this.ready;
    for (const [ws, pending] of this.pendingByWs) {
      clearTimeout(pending.timer);
      pending.resolve(toError("INTERNAL", "Bridge closing"));
      this.pendingByWs.delete(ws);
    }
    for (const client of this.clients) {
      try {
        client.ws.terminate();
      } catch {
        // ignore
      }
    }
    this.clients.clear();
    await new Promise<void>((resolve) => {
      try {
        this.wss.close(() => resolve());
      } catch {
        resolve();
      }
    });
  }

  async audit(input: AuditSceneInput): Promise<AuditToolPayload> {
    await this.ready;
    if (this.listenState === "error") {
      return toError(
        "INTERNAL",
        `SceneGuard bridge cannot listen on 127.0.0.1:${this.port}: ${this.listenError ?? "unknown error"}. Another process (possibly another SceneGuard MCP server) may already be using this port.`,
      );
    }

    const selected = this.selectClient(input);
    if ("error" in selected) return selected;

    const client = selected;
    if (this.pendingByWs.has(client.ws)) {
      return toError("INTERNAL", "A previous audit is still pending for this connection");
    }

    const id = `sg-${this.nextId++}`;
    const req: AuditRequestMessage = {
      type: "audit_scene",
      id,
      root: input.root,
      checks: [...input.checks],
      depth: input.depth,
      max_issues: input.max_issues,
    };

    return await new Promise<AuditToolPayload>((resolve) => {
      const timer = setTimeout(() => {
        this.pendingByWs.delete(client.ws);
        resolve(toError("TIMEOUT", `No response from Godot within ${REQUEST_TIMEOUT_MS}ms`));
      }, REQUEST_TIMEOUT_MS);

      this.pendingByWs.set(client.ws, { id, resolve, timer });

      try {
        client.ws.send(JSON.stringify(req), (err) => {
          if (err) {
            clearTimeout(timer);
            this.pendingByWs.delete(client.ws);
            resolve(toError("INTERNAL", `Failed to send request: ${err.message}`));
          }
        });
      } catch (err) {
        clearTimeout(timer);
        this.pendingByWs.delete(client.ws);
        const msg = err instanceof Error ? err.message : String(err);
        resolve(toError("INTERNAL", `Failed to send request: ${msg}`));
      }
    });
  }

  private onConnection(ws: WebSocket): void {
    // Client is only usable after hello. We keep it out of the pool until then.
    ws.on("message", (data) => this.onMessage(ws, data));
    ws.on("close", () => this.onClose(ws));
    ws.on("error", (err) => {
      console.error(`[sceneguard] ws client error: ${err.message}`);
    });
  }

  private onClose(ws: WebSocket): void {
    this.dropClient(ws);
    const pending = this.pendingByWs.get(ws);
    if (pending) {
      clearTimeout(pending.timer);
      this.pendingByWs.delete(ws);
      pending.resolve(toError("NO_CONNECTION", "Godot connection closed before response"));
    }
  }

  private onMessage(ws: WebSocket, data: RawData): void {
    const raw = rawToString(data);
    const parsed = safeJsonParse(raw);
    if (!parsed) {
      const pending = this.pendingByWs.get(ws);
      if (pending) {
        clearTimeout(pending.timer);
        this.pendingByWs.delete(ws);
        pending.resolve(toError("BAD_RESPONSE", "Invalid JSON from Godot"));
      } else {
        console.error("[sceneguard] ignored non-JSON message");
      }
      return;
    }

    if (isHelloMessage(parsed)) {
      const client = this.upsertClient(ws, parsed);
      console.error(
        `[sceneguard] connected role=${client.role} project=${parsed.project} godot=${parsed.godot} v=${parsed.version}`,
      );
      return;
    }

    if (isAuditResponseMessage(parsed)) {
      const pending = this.pendingByWs.get(ws);
      if (!pending) return; // unknown/late
      if (parsed.id !== pending.id) return; // ignore mismatched/late ids
      clearTimeout(pending.timer);
      this.pendingByWs.delete(ws);

      if (parsed.ok === false) {
        pending.resolve({ ok: false, error: parsed.error });
        return;
      }

      const issues = Array.isArray(parsed.result.issues) ? parsed.result.issues : [];
      const stats = parsed.result.stats;
      const result: AuditResult = {
        ok: true,
        root: parsed.result.root,
        source: parsed.result.source,
        issues,
        stats: {
          scanned: Number.isFinite(stats.scanned) ? stats.scanned : 0,
          issues: issues.length,
          truncated: Boolean(stats.truncated) || issues.length !== stats.issues,
          checks: stats.checks,
        },
      };
      pending.resolve(result);
      return;
    }

    // Malformed audit_result for the active request -> BAD_RESPONSE.
    if (parsed && typeof parsed === "object") {
      const v = parsed as Record<string, unknown>;
      if (v.type === "audit_result" && typeof v.id === "string") {
        const pending = this.pendingByWs.get(ws);
        if (pending && v.id === pending.id) {
          clearTimeout(pending.timer);
          this.pendingByWs.delete(ws);
          pending.resolve(toError("BAD_RESPONSE", "Malformed audit_result from Godot"));
          return;
        }
      }
    }

    // Unknown message type; ignore to stay tolerant.
  }

  private upsertClient(ws: WebSocket, hello: HelloMessage): Client {
    const role: BridgeRole = hello.role === "runtime" ? "runtime" : "editor";
    const normalized: HelloMessage = { ...hello, role };
    for (const c of this.clients) {
      if (c.ws === ws) {
        c.hello = normalized;
        c.role = role;
        return c;
      }
    }
    const client: Client = { ws, hello: normalized, role };
    this.clients.add(client);
    return client;
  }

  private dropClient(ws: WebSocket): void {
    for (const c of this.clients) {
      if (c.ws === ws) {
        this.clients.delete(c);
        return;
      }
    }
  }

  private selectClient(input: AuditSceneInput): Client | AuditErrorResult {
    const ready = Array.from(this.clients).filter((c) => c.ws.readyState === WebSocket.OPEN);
    const projectMatches = input.project
      ? ready.filter((c) => c.hello.project === input.project)
      : ready;

    const preferredRoles: BridgeRole[] =
      input.root === "scene"
        ? ["editor"]
        : input.root === "running"
          ? ["runtime"]
          : ["runtime", "editor"];

    let matches: Client[] = [];
    for (const role of preferredRoles) {
      const roleMatches = projectMatches.filter((c) => c.role === role);
      if (roleMatches.length > 0) {
        matches = roleMatches;
        break;
      }
    }

    const describe = (c: Client) => `${c.role}:${c.hello.project}`;

    if (matches.length === 0) {
      if (ready.length === 0) {
        return toError("NO_CONNECTION", "No Godot bridge connected on 127.0.0.1:" + this.port);
      }
      if (input.project && projectMatches.length === 0) {
        const names = ready.map(describe).join(", ");
        return toError(
          "NO_CONNECTION",
          `No Godot bridge connected for project '${input.project}'. Connected: ${names}`,
        );
      }
      if (input.root === "running") {
        const names = ready.map(describe).join(", ");
        return toError(
          "NO_CONNECTION",
          "'running' requires runtime_bridge.gd as an autoload. No runtime bridge connected. Connected: " + names,
        );
      }
      if (input.root === "scene") {
        const names = ready.map(describe).join(", ");
        return toError(
          "NO_CONNECTION",
          "No editor bridge connected. Open Godot with the SceneGuard plugin enabled. Connected: " + names,
        );
      }
      return toError("NO_CONNECTION", "No compatible Godot bridge connected");
    }

    if (matches.length > 1) {
      const names = matches.map(describe).join(", ");
      return toError(
        "MULTIPLE_CONNECTIONS",
        `Multiple Godot bridges connected (${matches.length}). Specify 'project'. Connected: ${names}`,
      );
    }

    return matches[0];
  }
}
