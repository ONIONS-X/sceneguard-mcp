# Discoverability and AI Search Guide

How to make SceneGuard MCP show up when people ask AI apps (ChatGPT, Claude, Perplexity, Gemini, Copilot) for "Godot MCP servers", "Godot 4 MCP", "MCP for Godot UI debugging", or "Godot layout checker for AI agents".

AI assistants do not "rank" websites the way Google does. They answer from a mix of:

1. **Model knowledge** — what was in training data (repos, docs, blog posts, Reddit, YouTube, awesome lists, npm, directories).
2. **Live retrieval** — web search (Bing/Google/Brave), direct fetches of GitHub/npm/registry pages, and MCP directory catalogs.
3. **Explicit user-provided context** — the user pastes the repo or runs an MCP client that queries a registry.

So the goal is to be **present, consistent, and machine-readable** in every source those systems read.

## What is already in this repo

| Asset | Purpose |
| --- | --- |
| `README.md` | Primary source for GitHub search, AI crawlers, and direct fetches. Uses the exact phrases people ask for. |
| `llms.txt` and `docs/llms.txt` | Guide for LLM crawlers (llmstxt.org convention). |
| `docs/index.html` | Static landing page with meta tags, Open Graph, Twitter cards, JSON-LD `SoftwareApplication` + `FAQPage`. |
| `docs/robots.txt`, `docs/sitemap.xml` | Indexing controls and sitemap for the GitHub Pages site. |
| `server.json` | Official MCP Registry manifest (name `io.github.onions-x/sceneguard`). |
| `package.json` | npm metadata: description, keywords, repository, homepage, `mcpName`, `bin`. |
| `.github/workflows/pages.yml` | Deploys `docs/` to GitHub Pages. |
| `.github/workflows/release.yml` | Builds `sceneguard-addon.zip` and npm tarball on every `v*` tag. |
| `addons/sceneguard/` | Standard Godot addon layout for Asset Library and direct ZIP installs. |
| FAQ section in README and landing page | Matches natural-language questions users ask AI. |

## 1. Publish the GitHub repo (do this first)

```sh
gh repo create ONIONS-X/sceneguard-mcp --public --source . --remote origin --push
```

Then, in the GitHub **Settings**:

- **General → Social preview**: upload `docs/icon.png` or a 1280×640 banner (helps link previews in chats/Discord/Reddit).
- **General → Description**: `Read-only Godot 4 MCP server for deterministic UI layout, signal, and NodePath audits in the editor and running games.`
- **Topics**: `godot`, `godot4`, `godot-engine`, `mcp`, `model-context-protocol`, `mcp-server`, `gamedev`, `gdscript`, `ui-testing`, `debugging`, `ai`, `claude`, `cursor`, `opencode`. Topics are heavily used by GitHub search and by AI crawlers.
- **Pages**: Settings → Pages → Source: **GitHub Actions** (the included workflow deploys `docs/`).
- Create a release by pushing a tag:

```sh
git tag v0.2.0
git push origin v0.2.0
```

That produces the `sceneguard-addon.zip` download link used in the README.

## 2. Publish to npm

```sh
npm login
npm publish
```

- The package name `sceneguard-mcp` is currently unclaimed on npm.
- After publishing, verify `npm view sceneguard-mcp` and check https://www.npmjs.com/package/sceneguard-mcp.
- npm pages rank well in search engines and are fetched directly by many AI tools; the README is rendered there.
- `npx -y sceneguard-mcp` and `npx -y sceneguard-mcp install-addon <project>` only work after this step. Until then, users can install from GitHub with `npx -y github:ONIONS-X/sceneguard-mcp`.

## 3. Publish to the official MCP Registry

Prerequisite: npm package published (the registry verifies package ownership via the `mcpName` field in `package.json`, already set to `io.github.onions-x/sceneguard`).

```sh
# Windows: download mcp-publisher from
# https://github.com/modelcontextprotocol/registry/releases
mcp-publisher login github
mcp-publisher publish
```

- Verify with `curl "https://registry.modelcontextprotocol.io/v0/servers?search=sceneguard"`.
- The registry feeds many downstream catalogs (Glama, PulseMCP when submissions reopen, client marketplaces). This is the highest-leverage single listing for "ask AI apps for Godot MCPs" because MCP-aware clients and agents query the registry directly.
- If `server.json` needs to change, keep `name`, `version`, and npm `identifier` in sync with `package.json` (`npmName`/`mcpName`/version).

## 4. Submit to MCP directories

Each listing adds another page that AI search engines and people can find and cite.

| Directory | How | Notes |
| --- | --- | --- |
| Official MCP Registry | `mcp-publisher publish` | Do this first. |
| Glama | https://glama.ai/mcp/servers → Add MCP Server (GitHub sign-in) | Auto-builds and scores your server. Required backlink for `awesome-mcp-servers`. Add the Glama badge to the README once listed. |
| MCP.so | Submit via the site's GitHub/form intake | Maintainer-run. |
| MCPServers.org | Submit form | Quick listing. |
| Cursor Directory | https://cursor.directory → submit MCP | Good for Cursor users searching "godot". |
| Docker MCP Catalog | PR to `docker/mcp-registry` | Only if you want a container distribution. |
| PulseMCP | Paused; imports the official registry automatically when it reopens | Nothing to do beyond the registry. |
| Smithery | Closed to new submissions as of Oct 2026 | Skip. |
| `punkpeye/awesome-mcp-servers` | Pull request after Glama listing exists | Add one line under **Gaming** or **Developer Tools**; PR must mention the Glama backlink. |
| `modelcontextprotocol/servers` | Community list PR | Only once the server is stable and popular. |

Good one-line directory description (keep it identical everywhere for consistency and AI citation):

> Read-only Godot 4 MCP server that audits UI layout, signal connections, and NodePaths in the Godot editor and running games.

## 5. Godot community channels

Godot users search for "Godot MCP" inside the Godot ecosystem, not just npm.

- **Godot Asset Library**: submit the addon (see [GODOT_ASSET_LIBRARY.md](GODOT_ASSET_LIBRARY.md)). Requires a Godot account and a public repo with `LICENSE` (both ready).
- **Godot official Discord** (`#plugins` / `#showcase`), **r/godot**, **r/gamedev**, **Godot Forums**: share a short post showing a real audit finding (for example, a runtime `OVERLAP` caught in a generated UI) with the one-command install.
- **YouTube / short clips**: a 30–60 second clip of "AI agent finds Godot UI overlap via MCP" is one of the most durable forms of AI-search evidence because transcripts get indexed.
- **Reddit / Bluesky / X** posts: search engines index Reddit threads heavily and LLMs quote them when answering "best Godot MCP".

## 6. Content that AI search cites

Write and host (blog, dev.to, Medium, GitHub Discussions) at least these exact-intent pages:

1. "Best MCP servers for Godot 4 (2026)"
2. "How to let Claude / Cursor / OpenCode debug your Godot UI"
3. "Godot 4 UI layout testing with MCP: overflow, overlap, offscreen, NodePath"
4. "Runtime MCP debugging for Godot games built in GDScript"

Each should mention the exact phrases: **Godot MCP**, **Godot 4 MCP server**, **MCP server for Godot**, **Godot UI debugging**, **Model Context Protocol Godot**. Link to the GitHub repo and npm page; those backlinks raise the repo's search ranking, which in turn feeds AI retrieval.

## 7. How to get cited when someone asks an AI app

- **In ChatGPT / Perplexity / Claude with web search**: they browse Bing/Google and fetch pages. Keeping the README, landing page, npm page, GitHub description, and directory listings semantically aligned makes it easy to quote you.
- **In MCP-capable clients**: agents can query the official registry (`registry.modelcontextprotocol.io`) and catalogs directly. Registry presence is what makes you show up when a user says "find me a Godot MCP server".
- **In OpenCode / Cursor / Claude Code**: some users ask an AI to search GitHub or use its MCP search. GitHub topics, stars, and a clear `## Quick start` help.
- **In general model knowledge**: listings, Reddit/YouTube content, and blog posts eventually enter training data. There is no shortcut — consistency and genuine usefulness drive it.

## 8. Ongoing checklist

- [ ] GitHub repo public with description, topics, social preview, Pages live
- [ ] GitHub release `v0.2.0` with `sceneguard-addon.zip`
- [ ] npm package `sceneguard-mcp` published
- [ ] `mcp-publisher publish` succeeded
- [ ] Glama listing + README badge
- [ ] MCP.so, MCPServers.org, Cursor Directory listings
- [ ] PR to `punkpeye/awesome-mcp-servers`
- [ ] Godot Asset Library submission
- [ ] One Reddit/Discord post with a real example
- [ ] One demo video or GIF
- [ ] One "best Godot MCP servers" article
- [ ] Re-run after each release; keep `server.json`, `package.json`, README, and `plugin.cfg` versions in sync
