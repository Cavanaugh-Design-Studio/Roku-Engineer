# Architecture

The original Python engine and terminal remain at the repository root. The Electron application adds Engineer Workspace and a full device-development stack.

```mermaid
flowchart LR
  W[Engineer Workspace] --> P[Isolated preload]
  L[Device Lab] --> P
  P --> M[Electron main]
  M --> B[Scoped Python JSON bridge]
  B --> E[Original authoring engine]
  B --> F[Selected project]
  M --> A[Bounded Yuki tool loop]
  A --> C[Anthropic API]
  A --> B
  M --> D[Device libraries]
  D --> R[Roku / relay / cloud emulator]
  H[MCP host] --> S[stdio MCP server]
  S --> T[Authenticated loopback bridge]
  T --> M
```

## Project boundary

`shared/engineer.ts` defines the renderer contract. `main/engineer-service.ts` checks that the caller is the main renderer and retains its selected project and revision. The renderer cannot supply a root: opening or creating a project uses a native directory picker. Switching projects clears editor and chat context.

Each authoring action spawns `engineer_bridge.py` with a JSON request over stdin. Stdout contains one JSON response; optional-library output is redirected. Calls have output and time limits. A root `.venv` is detected, or the user can configure Python explicitly. Packaged applications include the Python source under `resources/engine/`; Python and dependencies remain external prerequisites.

The bridge has a small action allowlist, with no shell action. Source reads/writes reject absolute or escaping paths, hidden files, unsupported types, and symlink escapes. Editable types cover BrightScript/XML and RSG 2.0 SDK files (`.brs`, `.bs`, `.xml`, `.ts`, `.tsx`, `.mjs`, `.cjs`, `.js`, `.yaml`, `.yml`, `.json`, `.md`, `.txt`, `.csv`). Enumeration excludes caches and tooling folders (including `.roku/`, `dist-dev/`, `out/`, `coverage/`, and `.turbo/`) and caps files at 2 MB, 2,000 entries, and 40 MB total. Packaging excludes hidden files, `.roku/` developer state, environment files, private-key formats, caches, symlinks, and previous archives. Uncompiled RSG 2.0 projects must be built with `rk build` before packaging.

## RSG 2.0 SDK Tooling Runner (`main/rk-runner.ts`)

For RSG 2.0 SDK (`roku-config.*` / `@roku-sdk/*`) projects, `main/rk-runner.ts` provides a strictly scoped, allowlisted `execFile` runner (`shell: false`) with no arbitrary shell execution. Supported commands are `install`, `gen-types`, `typecheck`, `test`, `build`, `dev-build`, `decode-stack`, `dcl-list`, `perfetto`, and `server-status`. Running local `node_modules/.bin/rk` or `pnpm` binaries requires explicit per-project trust stored in main-process preferences (`trustedRkRoots`). Live `rk server` instances are probed via `<project>/.roku/rk-server.json` on `127.0.0.1`.

Generator previews run in temporary snapshots. Apply checks every path and expected hash before touching files, retains previous bytes in `.engineer/history/<id>/`, and replaces files atomically. A failure attempts to roll back completed writes. Recovery from retained history is manual in this version. Refresh the project after a timeout before retrying a write.

## Yuki

The Python terminal maintains separate request history and a full export transcript. `system/chat_context.py` estimates request size, preserves recent complete turns, and compacts only older history. Before every terminal model call, the budget includes the system prompt and tool schemas, reserves output and safety space, and bounds injected cached source. Summaries use the existing Anthropic tool-checker model; provider failure falls back to a labeled transcript excerpt. A single oversized active turn is rejected with guidance. Source rereads refresh the cache; reset clears both histories. This terminal policy is separate from the desktop agent's bounded conversation.

The terminal system prompt includes a catalog generated from the registered tool schemas. The desktop prompt likewise lists its actual callable tools and distinguishes trusted `rk` UI actions, Device Lab panels, and terminal-only voice/context features from agent tool access.

`main/engineer-agent.ts` limits work to seven model turns and sixteen tool calls. Tools read source, validate locally, preview generators, and propose complete file contents. They do not run shell commands or apply proposals. The UI provides a before/after review and explicit Apply action; hash checks apply to model proposals too.

Requests use either Anthropic's native HTTPS Messages API (`provider: 'anthropic'`, preserving prompt caching and adaptive thinking) or any OpenAI-compatible `POST <baseUrl>/chat/completions` endpoint (`provider: 'openai'`, auto-converting tool `input_schema` ↔ `function.parameters` and `tool_use` / `tool_result` ↔ `tool_calls` / `role: 'tool'`). Remote OpenAI-compatible Base URLs must use `https://`; plain `http://` is restricted to loopback (`localhost`, `127.0.0.1`, `::1`) for local inference servers (Ollama, LM Studio, vLLM) so LAN devices cannot be targeted. The Python CLI mirrors the exact same dual-provider contract via `system/llm_provider.py`. Keys are read from the environment / root `.env` or OS-encrypted main-process preferences per provider; the renderer receives status only. Provider error bodies are not echoed. Stop aborts the provider and pending read/preview calls. Conversations remain in memory and are cleared on project change or user reset.

## Device compatibility and identity

The complete device implementation is retained under `apps/` and `packages/`. The app name, user-data directory, MCP entry/executable, CLI binary, artifact names, updater repository, CA identity, and package names are independent. Existing Action Script schemas, ECP / RALE / debugger wire contracts, and `.rds-network-inspector.json` capture compatibility are retained.

The MCP server targets the device lab; it does not expose workspace filesystem access or Yuki configuration. It uses the independent key `roku-engineer-studio` and coexists cleanly alongside Roku’s RSG 2.0 `roku-sdk-tools` (`rk mcp`) server (`main/mcp-clients.ts` exposes `detectRokuSdkToolsCoexistence()`). Remote, cloud, proxy, capture, and hardware paths retain separate acceptance gates.

The experimental Solid renderer remains a development migration surface. `npm start` defaults to the full HTML / TypeScript application.

## Maintenance

The source baseline and MIT notice are pinned in `third_party/NOTICE.md`. This is a maintained source integration, not an automatic upstream updater. Future changes must preserve workspace isolation, independent runtime identity, notices, and contract tests. Packaging includes the third-party notices.
