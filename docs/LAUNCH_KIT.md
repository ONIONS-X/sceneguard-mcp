# SceneGuard MCP — Launch & Promotion Kit

Ready-to-use copy and a practical order of operations. The goal is maximum useful visibility with a small number of honest, high-signal posts — not spam.

## Positioning (use everywhere, word for word)

**One-liner**

> Read-only Godot 4 MCP server that lets AI agents find UI layout, broken signal, and dead NodePath bugs in the Godot editor and in the running game.

**Short pitch**

> SceneGuard gives OpenCode, Claude, Cursor, and other MCP clients one tool, `audit_scene`, that returns deterministic findings for Godot 4 UI: `OVERFLOW`, `OVERLAP`, `OFFSCREEN`, `NEG_SIZE`, `SIG_MISSING_TARGET`, `SIG_MISSING_METHOD`, and `BAD_NODE_PATH` — with exact node paths. It works on the scene open in the editor (`root: "scene"`) and on UI generated at runtime (`root: "running"`). It never edits scenes, takes screenshots, or parses `.tscn` files. One command installs the addon.

**What makes it different**

- Live Godot truth, not static `.tscn` guesses — catches UI built in GDScript at runtime.
- Exactly one read-only tool; localhost-only bridge; release builds stay disconnected.
- Works while the game is paused (`PROCESS_MODE_ALWAYS`).
- Deterministic JSON output with stable issue ordering and explicit error codes.

## Step 0 — Remove friction before promoting (must happen first)

Broad promotion before these are done wastes the first wave of attention.

1. **Publish to npm** (blocks `npx -y sceneguard-mcp` and the MCP Registry):
   ```sh
   cd "C:\Users\Ionut\Documents\Default Project\sceneguard-mcp"
   npm login
   npm publish
   ```
   After publishing, remove the "Until the npm package is published…" notes from `README.md`, `docs/index.html`, `docs/llms.txt`, and `llms.txt`, and commit.
2. **Publish to the official MCP Registry**:
   ```sh
   mcp-publisher login github
   mcp-publisher publish
   ```
3. **Glama listing** — https://glama.ai/mcp/servers → Add MCP Server (GitHub sign-in). It auto-builds and scores the server. When the listing exists, add the Glama badge near the top of `README.md`.
4. **Godot Asset Library** — submit using `docs/GODOT_ASSET_LIBRARY.md` (needs a Godot account).
5. **GitHub social preview** — Settings → General → Social preview → upload a 1280×640 banner (currently the site uses a 256×256 icon as `og:image`; a wide banner makes Reddit/Discord/X link cards look intentional).
6. **Known rough edge** — live runtime audit of `D:\new-game` reported one `OVERLAP` between `LeverVisual` and `LeverButton`, likely an intentional overlay. Before a big launch, either tune the overlap heuristic (e.g. ignore a button visually layered on a non-interactive decorative sibling) or call it out as a known heuristic limitation in the launch post and issue tracker. Reviewers love finding false positives in the first 10 minutes; beat them to it.

## Step 1 — Directory listings (day 1, ~30–45 min total)

Every listing is another page AI crawlers and search engines can read.

- [ ] Official MCP Registry (`mcp-publisher publish`)
- [ ] Glama
- [ ] MCP.so
- [ ] MCPServers.org
- [ ] Cursor Directory
- [ ] `punkpeye/awesome-mcp-servers` PR (only after Glama exists — the PR requires a Glama backlink)

**awesome-mcp-servers entry** (under Gaming or Developer Tools):

```markdown
- [ONIONS-X/sceneguard-mcp](https://github.com/ONIONS-X/sceneguard-mcp) — Read-only Godot 4 MCP server for deterministic UI layout, signal, and NodePath audits in the editor and running games.
```

PR description should mention the Glama listing link and the README backlink.

## Step 2 — Launch posts (days 2–4)

Post one channel per day so you can reply to comments on each. Always include a concrete example and the install command.

### Reddit — r/godot

**Title**

> I built a read-only MCP server so AI agents can debug Godot 4 UI layout (overflow, overlap, offscreen) in the editor and at runtime

**Body**

```markdown
I use AI agents (Claude/OpenCode/Cursor) on a Godot 4 project, and the usual failure mode is that the agent can edit a `.tscn` or `.gd` file but has no idea whether the UI it just wrote actually fits.

I built **SceneGuard MCP** to fix that. It exposes one read-only MCP tool, `audit_scene`, that talks to a small Godot addon over localhost and returns deterministic node-level findings:

- Layout: `OVERFLOW`, `OVERLAP`, `OFFSCREEN`, `NEG_SIZE` (visible Controls)
- Signals: `SIG_MISSING_TARGET`, `SIG_MISSING_METHOD`
- Paths: `BAD_NODE_PATH`

Two modes:
- Editor plugin + `root: "scene"` → audits the scene open in the editor.
- Autoload `SceneGuardRuntime` + `root: "running"` → audits the live game tree, including UI built at runtime. This is the useful one for me because my UI is generated in GDScript. It also works while the game is paused.

What it deliberately does NOT do: edit scenes, write files, take screenshots, parse `.tscn` without Godot running, or expose generic editor tools. It's a diagnostic bridge, not a general Godot MCP.

Example result from a 241-node runtime UI:

```json
{"ok":true,"root":"/root/DeskView","source":"running","issues":[{"code":"OVERLAP","path":".../LeverVisual","with":".../LeverButton","a":[816,335,58,232],"b":[818,327,56,240]}],"stats":{"scanned":241,"issues":1}}
```

Install (Godot 4, Node 20+):

```sh
npx -y sceneguard-mcp install-addon "D:/Path/To/YourGame"
```

Then add `npx -y sceneguard-mcp` as a stdio MCP server in your client. Tested on Godot 4.8.

Repo: https://github.com/ONIONS-X/sceneguard-mcp
Site/FAQ: https://onions-x.github.io/sceneguard-mcp/

Feedback welcome, especially on overlap false positives (a Button layered on top of a decorative TextureRect is currently flagged) and which issue codes you'd want added next.
```

### Godot Discord (`#plugins` or `#showcase`)

```text
SceneGuard — read-only MCP server for Godot 4 UI debugging

Lets AI agents (Claude/Cursor/OpenCode) find layout (overflow/overlap/offscreen), broken signals, and bad NodePaths in the editor scene and in the running game (including GDScript-generated UI).

One-command addon install:
npx -y sceneguard-mcp install-addon "D:/Path/To/YourGame"

Repo: https://github.com/ONIONS-X/sceneguard-mcp

No scene edits, no screenshots, localhost-only bridge, disabled in release builds unless opted in. Feedback welcome.
```

### X / Bluesky thread

```text
AI agents can edit your Godot 4 UI, but they can't see if it broke.

So I built SceneGuard MCP: a read-only MCP server that gives agents deterministic Godot UI findings — overflow, overlap, offscreen, broken signals, bad NodePaths.

Works in the editor and in the running game. 🧵

1/ One tool: `audit_scene`. It talks to a tiny Godot addon over localhost and returns exact node paths + rects. No screenshots, no vision, no scene edits, no .tscn parsing without Godot running.

2/ It catches UI built in GDScript at runtime via the SceneGuardRuntime autoload — and answers while the game is paused.

3/ Install both pieces in one command:
npx -y sceneguard-mcp install-addon "D:/Path/To/YourGame"

Then use `npx -y sceneguard-mcp` as your MCP server.

4/ Repo (MIT): https://github.com/ONIONS-X/sceneguard-mcp
Docs: https://onions-x.github.io/sceneguard-mcp/
```

### Hacker News — Show HN

**Title**

> Show HN: SceneGuard – read-only MCP server for debugging Godot 4 UI

**Body**

```text
I build Godot 4 UIs with AI coding agents, and the weak spot is verification: an agent can write a layout but doesn't know if it fits or if a signal connection points at a method that no longer exists.

SceneGuard is an MCP server that exposes one read-only tool, audit_scene. A Node.js process runs a localhost WebSocket bridge; a small Godot addon connects as either an editor plugin (scene open in editor) or an autoload (running game, including runtime-generated UI). The addon reports deterministic layout/signal/NodePath issues with exact node paths. Nothing is mutated, no screenshots are taken, and release builds stay disconnected unless SCENEGUARD_ENABLE_RUNTIME=1.

Node 20+, Godot 4.x, MIT. Installer: `npx -y sceneguard-mcp install-addon <project>`.

Code: https://github.com/ONIONS-X/sceneguard-mcp
Docs: https://onions-x.github.io/sceneguard-mcp/
```

### dev.to / Medium article

**Title:** How to let Claude, Cursor, or OpenCode debug your Godot 4 UI with one MCP tool

**Outline**

1. The problem: agents write UI, then guess what it looks like.
2. Why a live bridge beats `.tscn` parsing (runtime-generated UI, actual rects after layout).
3. Setup in 2 commands (installer + MCP client config; include OpenCode and Claude/Cursor JSON).
4. A real audit: show `audit_scene({ root: "running" })` output on a 241-node UI and walk through reading `a`, `b`, `inter`, `path`.
5. Fixing the finding with the agent, then re-auditing to confirm zero issues.
6. What SceneGuard does not do (read-only, no screenshots, release gating).
7. FAQ + link to repo and registry listing.

Cross-post to Hashnode and link the canonical URL back to your blog or dev.to.

## Step 3 — Demo asset (highest-converting single piece)

A 30–60 second screen recording beats any text post:

1. Start on a Godot scene with a visible layout bug (or a GDScript UI with an intentional overlap).
2. Ask the agent: "Run `audit_scene` with root `running`, explain the issues, and fix them."
3. Show the JSON result, the agent editing the script/scene, then a second `audit_scene` returning `issues: []`.
4. End on the repo URL.

Upload to YouTube (vertical short + regular), use a GIF in the README (`docs/demo.gif`) and as the first reply on X/Reddit. YouTube transcripts are indexed by search and quoted by AI assistants.

## Step 4 — Content flywheel (ongoing, 1 piece per week or two)

Articles that match how people ask AI assistants:

- "Best MCP servers for Godot 4 in 2026"
- "How to debug runtime-generated Godot UI with AI agents"
- "Godot 4 UI layout testing: overflow, overlap, offscreen explained"
- "MCP + Godot: what an AI agent can and can't verify about your game"
- Case studies: "What SceneGuard found auditing my own 241-node Godot UI"

Distribute each piece on Reddit (only when genuinely useful), X/Bluesky, dev.to, Hashnode, and relevant Discord threads. Link the GitHub repo and npm page — backlinks raise search ranking, which feeds AI retrieval.

## Step 5 — Community & partnerships

- Godot Discord: be present in plugin/dev threads; answer UI layout questions with concrete help before linking the tool.
- Godot-focused YouTubers/newsletters: offer a ready-made demo project and a short pitch; don't ask for a review, offer a clip they can use.
- Open-source Godot UI projects: run an audit, report real findings as helpful issues (with permission and no spam), and mention the tool only where relevant.
- MCP directories and newsletter curators: short email with the one-liner, repo, docs page, and demo GIF.
- GitHub: good first issues, issue templates, and a CONTRIBUTING.md make the repo look alive when visitors arrive from a post.

## Metrics to watch

| Metric | Why |
| --- | --- |
| npm weekly downloads | Actual installs; track after each post |
| GitHub stars / unique cloners (Insights → Traffic) | Referral source per channel |
| GitHub Pages referrers | Which posts drive site visits |
| MCP Registry / Glama listing status | Controls discovery inside AI tools |
| Issues opened | Real usage; false-positive reports are gold for tuning |

Add UTM-free, plain links per channel where possible (e.g. `?ref=reddit` on the site) so GitHub Pages referrers show what worked.

## Do-not-do list

- Don't post the same promo text in multiple subreddits/Discords on the same day.
- Don't claim checks or capabilities the server doesn't have (no screenshots, no editing, no `.tscn` parsing).
- Don't promote in `r/godot` before the npm install path works.
- Don't buy stars or listings; they don't help AI search and hurt credibility.

## Checklist

- [ ] npm publish (`sceneguard-mcp@0.2.0`)
- [ ] Remove "until npm publish" caveats from README/site/llms.txt
- [ ] MCP Registry publish
- [ ] Glama listing + README badge
- [ ] GitHub social preview banner
- [ ] Issue templates + CONTRIBUTING.md
- [ ] Tune or document `LeverVisual`/`LeverButton` overlap false positive
- [ ] Godot Asset Library submission
- [ ] MCP.so, MCPServers.org, Cursor Directory listings
- [ ] awesome-mcp-servers PR
- [ ] Demo GIF/video
- [ ] Reddit launch post
- [ ] Godot Discord post
- [ ] X/Bluesky thread
- [ ] Show HN
- [ ] First dev.to article
- [ ] First "best Godot MCP servers" roundup article
