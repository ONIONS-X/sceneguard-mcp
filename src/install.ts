import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

export const PLUGIN_PATH = "res://addons/sceneguard/plugin.cfg";
export const AUTOLOAD_NAME = "SceneGuardRuntime";
export const AUTOLOAD_VALUE = '"*res://addons/sceneguard/runtime_bridge.gd"';

export type InstallAddonOptions = {
  enablePlugin?: boolean;
  enableAutoload?: boolean;
};

export type InstallAddonResult = {
  projectDir: string;
  addonDir: string;
  copiedFiles: number;
  projectFile: string;
  pluginEnabled: boolean;
  autoloadConfigured: boolean;
  projectFileChanged: boolean;
};

function packageRoot(): string {
  return path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
}

function countFiles(dir: string): number {
  let count = 0;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) count += countFiles(full);
    else count++;
  }
  return count;
}

function sectionEnd(lines: string[], start: number): number {
  for (let i = start + 1; i < lines.length; i++) {
    if (/^\[[^\]]+\]\s*$/.test(lines[i])) return i;
  }
  return lines.length;
}

function appendSection(lines: string[], name: string, body: string[]): void {
  if (lines.length > 0 && lines[lines.length - 1].trim() !== "") lines.push("");
  lines.push(`[${name}]`, ...body);
}

function insertSectionLine(lines: string[], start: number, end: number, line: string): void {
  let pos = end;
  while (pos > start + 1 && lines[pos - 1].trim() === "") pos--;
  lines.splice(pos, 0, line);
}

function ensurePluginEnabled(lines: string[]): boolean {
  const section = "editor_plugins";
  const start = lines.findIndex((line) => line.trim() === `[${section}]`);
  if (start === -1) {
    appendSection(lines, section, [`enabled=PackedStringArray("${PLUGIN_PATH}")`]);
    return true;
  }

  const end = sectionEnd(lines, start);
  let enabledIndex = -1;
  for (let i = start + 1; i < end; i++) {
    if (/^\s*enabled\s*=\s*PackedStringArray\(/.test(lines[i])) {
      enabledIndex = i;
      break;
    }
  }

  if (enabledIndex === -1) {
    insertSectionLine(lines, start, end, `enabled=PackedStringArray("${PLUGIN_PATH}")`);
    return true;
  }

  const match = /^(\s*enabled\s*=\s*PackedStringArray\()(.*)(\)\s*)$/.exec(lines[enabledIndex]);
  if (!match) return false;

  const entries: string[] = [];
  const entryRe = /"([^"]*)"/g;
  let entryMatch: RegExpExecArray | null;
  while ((entryMatch = entryRe.exec(match[2])) !== null) {
    entries.push(entryMatch[1]);
  }
  if (entries.includes(PLUGIN_PATH)) return false;

  entries.push(PLUGIN_PATH);
  lines[enabledIndex] = `${match[1]}${entries.map((entry) => `"${entry}"`).join(", ")}${match[3]}`;
  return true;
}

function ensureAutoload(lines: string[]): boolean {
  const section = "autoload";
  const line = `${AUTOLOAD_NAME}=${AUTOLOAD_VALUE}`;
  const start = lines.findIndex((l) => l.trim() === `[${section}]`);
  if (start === -1) {
    appendSection(lines, section, [line]);
    return true;
  }

  const end = sectionEnd(lines, start);
  let autoloadIndex = -1;
  for (let i = start + 1; i < end; i++) {
    if (/^\s*SceneGuardRuntime\s*=/.test(lines[i])) {
      autoloadIndex = i;
      break;
    }
  }

  if (autoloadIndex === -1) {
    insertSectionLine(lines, start, end, line);
    return true;
  }
  if (lines[autoloadIndex].trim() === line) return false;

  lines[autoloadIndex] = line;
  return true;
}

export function installAddon(projectDirInput: string, options: InstallAddonOptions = {}): InstallAddonResult {
  const enablePlugin = options.enablePlugin !== false;
  const enableAutoload = options.enableAutoload !== false;
  const projectDir = path.resolve(projectDirInput);
  const projectFile = path.join(projectDir, "project.godot");

  if (!fs.existsSync(projectDir) || !fs.statSync(projectDir).isDirectory()) {
    throw new Error(`Godot project directory not found: ${projectDir}`);
  }
  if (!fs.existsSync(projectFile)) {
    throw new Error(`No project.godot found in ${projectDir}. Pass the root folder of a Godot project.`);
  }

  const sourceDir = path.join(packageRoot(), "addons", "sceneguard");
  if (!fs.existsSync(sourceDir)) {
    throw new Error(`Bundled Godot addon not found at ${sourceDir}`);
  }

  const addonDir = path.join(projectDir, "addons", "sceneguard");
  fs.mkdirSync(addonDir, { recursive: true });
  fs.cpSync(sourceDir, addonDir, { recursive: true, force: true });
  const copiedFiles = countFiles(addonDir);

  const raw = fs.readFileSync(projectFile, "utf8");
  const newline = raw.includes("\r\n") ? "\r\n" : "\n";
  const normalized = raw.replace(/\r\n/g, "\n");
  const lines = normalized.split("\n");

  let pluginEnabled = false;
  let autoloadConfigured = false;
  let changed = false;
  if (enablePlugin) {
    pluginEnabled = ensurePluginEnabled(lines);
    changed = changed || pluginEnabled;
  }
  if (enableAutoload) {
    autoloadConfigured = ensureAutoload(lines);
    changed = changed || autoloadConfigured;
  }

  if (changed) {
    fs.writeFileSync(projectFile, lines.join("\n").replace(/\n/g, newline), "utf8");
  }

  return {
    projectDir,
    addonDir,
    copiedFiles,
    projectFile,
    pluginEnabled,
    autoloadConfigured,
    projectFileChanged: changed,
  };
}
