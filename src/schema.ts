import { z } from "zod";

export const AUDIT_CHECKS = ["layout", "signals", "paths"] as const;
export type AuditCheck = (typeof AUDIT_CHECKS)[number];

export const AuditSceneInputSchema = z.object({
  root: z
    .string()
    .min(1)
    .max(1024)
    .refine((value) => !/[\u0000-\u001f\u007f]/.test(value), {
      message: "root must not contain control characters",
    })
    .default("scene")
    .describe(
      "'scene' = edited scene root, 'running' = live game scene via runtime_bridge.gd autoload, or an absolute node path like '/root/Main/UI'",
    ),

  checks: z
    .array(z.enum(AUDIT_CHECKS))
    .min(1)
    .default([...AUDIT_CHECKS])
    .describe("Diagnostic groups to run."),

  depth: z
    .number()
    .int()
    .min(0)
    .max(64)
    .default(16)
    .describe("Max descendant depth from root (0 = root only)."),

  max_issues: z
    .number()
    .int()
    .min(1)
    .max(500)
    .default(100)
    .describe("Hard cap on returned issues."),

  project: z
    .string()
    .min(1)
    .max(256)
    .optional()
    .describe(
      "Optional Godot project name filter when multiple editor/runtime bridges are connected.",
    ),
});

export type AuditSceneInput = z.infer<typeof AuditSceneInputSchema>;

export type Rect = [number, number, number, number]; // [x,y,w,h]
export type SourceKind = "scene" | "running" | "path";
export type BridgeRole = "editor" | "runtime";

export type Issue =
  | {
      code: "OVERFLOW";
      path: string;
      parent: string;
      overflow: Rect;
      clipped: boolean;
      rect: Rect;
      parent_rect: Rect;
    }
  | {
      code: "OVERLAP";
      path: string;
      with: string;
      a: Rect;
      b: Rect;
      inter: Rect;
    }
  | {
      code: "OFFSCREEN";
      path: string;
      rect: Rect;
      vp: [number, number];
    }
  | {
      code: "NEG_SIZE";
      path: string;
      rect: Rect;
    }
  | {
      code: "CLICK_BLOCKED";
      path: string;
      blocked_by: string;
      point: [number, number];
    }
  | {
      code: "TEXT_CLIPPED";
      path: string;
      rect: Rect;
      content: [number, number];
      axes: "x" | "y" | "xy";
    }
  | {
      code: "SIG_MISSING_TARGET";
      path: string;
      signal: string;
      target: string;
      method: string;
    }
  | {
      code: "SIG_MISSING_METHOD";
      path: string;
      signal: string;
      target: string;
      method: string;
    }
  | {
      code: "BAD_NODE_PATH";
      path: string;
      prop: string;
      value: string;
    };

export type AuditStats = {
  scanned: number;
  issues: number;
  truncated: boolean;
  checks: AuditCheck[];
};

export type AuditResult = {
  ok: boolean;
  root: string;
  source: SourceKind;
  issues: Issue[];
  stats: AuditStats;
};

export const ERROR_CODES = [
  "NO_CONNECTION",
  "MULTIPLE_CONNECTIONS",
  "NO_SCENE",
  "BAD_ROOT",
  "TIMEOUT",
  "BAD_RESPONSE",
  "INTERNAL",
] as const;

export type ErrorCode = (typeof ERROR_CODES)[number];

export type AuditError = {
  code: ErrorCode;
  msg: string;
};

export type AuditErrorResult = {
  ok: false;
  error: AuditError;
};

export type AuditToolPayload = AuditResult | AuditErrorResult;

export type HelloMessage = {
  type: "hello";
  plugin: "sceneguard";
  version: string;
  godot: string;
  project: string;
  role: BridgeRole;
};

export type AuditRequestMessage = {
  type: "audit_scene";
  id: string;
  root: string;
  checks: AuditCheck[];
  depth: number;
  max_issues: number;
};

export type AuditResponseMessage =
  | {
      type: "audit_result";
      id: string;
      ok: true;
      result: {
        root: string;
        source: SourceKind;
        issues: Issue[];
        stats: AuditStats;
      };
    }
  | {
      type: "audit_result";
      id: string;
      ok: false;
      error: AuditError;
    };

function isBoundedText(value: unknown, maxLength: number): value is string {
  return (
    typeof value === "string" &&
    value.length <= maxLength &&
    !/[\u0000-\u001f\u007f]/.test(value)
  );
}

export function isHelloMessage(value: unknown): value is HelloMessage {
  if (!value || typeof value !== "object") return false;
  const v = value as Record<string, unknown>;
  return (
    v.type === "hello" &&
    v.plugin === "sceneguard" &&
    isBoundedText(v.version, 64) &&
    isBoundedText(v.godot, 128) &&
    isBoundedText(v.project, 256) &&
    (v.role === undefined || v.role === "editor" || v.role === "runtime")
  );
}

function isSourceKind(value: unknown): value is SourceKind {
  return value === "scene" || value === "running" || value === "path";
}

function isErrorCode(value: unknown): value is ErrorCode {
  return typeof value === "string" && (ERROR_CODES as readonly string[]).includes(value);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

function isFiniteNumber(value: unknown): value is number {
  return typeof value === "number" && Number.isFinite(value);
}

function isRect(value: unknown): value is Rect {
  return (
    Array.isArray(value) &&
    value.length === 4 &&
    value.every(isFiniteNumber)
  );
}

function isPair(value: unknown): value is [number, number] {
  return (
    Array.isArray(value) &&
    value.length === 2 &&
    value.every(isFiniteNumber)
  );
}

function hasStringFields(value: Record<string, unknown>, fields: readonly string[]): boolean {
  return fields.every((field) => typeof value[field] === "string");
}

function isIssue(value: unknown): value is Issue {
  if (!isRecord(value) || typeof value.code !== "string" || typeof value.path !== "string") {
    return false;
  }
  switch (value.code) {
    case "OVERFLOW":
      return (
        hasStringFields(value, ["parent"]) &&
        isRect(value.overflow) &&
        typeof value.clipped === "boolean" &&
        isRect(value.rect) &&
        isRect(value.parent_rect)
      );
    case "OVERLAP":
      return (
        hasStringFields(value, ["with"]) &&
        isRect(value.a) &&
        isRect(value.b) &&
        isRect(value.inter)
      );
    case "OFFSCREEN":
      return isRect(value.rect) && isPair(value.vp);
    case "NEG_SIZE":
      return isRect(value.rect);
    case "CLICK_BLOCKED":
      return hasStringFields(value, ["blocked_by"]) && isPair(value.point);
    case "TEXT_CLIPPED":
      return (
        isRect(value.rect) &&
        isPair(value.content) &&
        (value.axes === "x" || value.axes === "y" || value.axes === "xy")
      );
    case "SIG_MISSING_TARGET":
    case "SIG_MISSING_METHOD":
      return hasStringFields(value, ["signal", "target", "method"]);
    case "BAD_NODE_PATH":
      return hasStringFields(value, ["prop", "value"]);
    default:
      return false;
  }
}

function isStats(value: unknown): value is AuditStats {
  if (!isRecord(value)) return false;
  return (
    isFiniteNumber(value.scanned) &&
    isFiniteNumber(value.issues) &&
    typeof value.truncated === "boolean" &&
    Array.isArray(value.checks) &&
    value.checks.every(
      (c) => typeof c === "string" && (AUDIT_CHECKS as readonly string[]).includes(c),
    )
  );
}

export function isAuditResponseMessage(
  value: unknown,
): value is AuditResponseMessage {
  if (!isRecord(value)) return false;
  if (value.type !== "audit_result" || typeof value.id !== "string") return false;
  if (value.ok === true) {
    const r = value.result;
    return (
      isRecord(r) &&
      isBoundedText(r.root, 1024) &&
      isSourceKind(r.source) &&
      Array.isArray(r.issues) &&
      r.issues.every(isIssue) &&
      isStats(r.stats)
    );
  }
  if (value.ok === false) {
    const err = value.error;
    return (
      isRecord(err) &&
      isErrorCode(err.code) &&
      isBoundedText(err.msg, 4096)
    );
  }
  return false;
}
