# Changelog

## Unreleased — Windows launch center

- Add a native branded setup/launch window that opens before Node/Python dependencies are installed, with an on-demand per-user GUI host and desktop-shortcut creation.
- Add per-tool Studio, Yuki CLI, device CLI, and MCP setup; runtime checks; optional WinGet/download actions; isolated Python requirements; bounded background installation logs; cancellation; and checkout setup locking.
- Add dark/light/system appearance, responsive scrolling, persisted preferences, manual MCP configuration/export, and a static MCP server probe.
- Route launcher requests to Studio's MCP host settings on cold launch and existing-instance reuse; normalize the older workspace MCP section alias.
- Connect the existing custom icon to development Studio windows as well as packaged builds.

## Unreleased — Terminal voice and context improvements

- Expand voice/text controls for help, speech, repeating replies, cached files, context status, compression, and saving conversation; preserve dictated casing and bound recording length.
- Automatically compress older terminal turns before requests exceed the configured context budget, retain recent complete tool exchanges, bound cached-source injection, and preserve the full save-chat transcript until reset.
- Use provider continuation summaries with a labeled local fallback, account for summary usage, and reject oversized active turns without silent truncation.
- Batch tool results correctly, support follow-up tool calls, and keep the existing edit-retry workflow within bounded rounds.
- Generate Yuki's runtime tool catalog from registered tools, expose the five existing RSG 2.0 generators and TypeScript linter to terminal chat, and clarify desktop/terminal capabilities.
- Rewrite the user guide for the desktop workspace, RSG build/trust workflow, both CLIs, all voice aliases, context budgeting and exports, Device Lab, MCP, recovery, and troubleshooting; synchronize terminal setup examples.

## Unreleased — RSG 2.0 SDK Foundation

- Add RSG 2.0 SDK (Roku OS 16.0+ TypeScript/TSX on Hermes + SolidJS) project detection (`brightscript`, `rsg2`, `rsg2-hybrid`) across `engineer_bridge.py`, `roku_engineer.py`, and Engineer Workspace.
- Expand editable workspace types (`.tsx`, `.ts`, `.mjs`, `.cjs`, `.js`, `.yaml`, `.yml`) and exclude `.roku/`, `dist-dev/`, `out/`, and `coverage/` from scanning and packaging.
- Add offline `rsg2` and `rsg2-hybrid` channel starters and 5 RSG 2.0 integration previews (`rsg2_anchor`, `rsg2_flexgrid`, `rsg2_focus`, `rsg2_dcl`, `rsg2_test`), bringing total integrations to 12.
- Add RSG 2.0 static/certification checks in `lint_rsg_typescript` and `validate_roku_project` (`@roku-sdk/solid` vs `solid-js`, `tsconfig.json` `types` `"node"`, `app.buildVariables` logger pitfall, FlexGrid 6-peer check, TS DCL `module-registry` check, in-app ECP ban across `.ts`/`.tsx`).
- Add allowlisted, `execFile`-only `main/rk-runner.ts` with `.roku/rk-server.json` health probing and per-project trust gating in `engineer-service.ts`.
- Add RSG 2.0 SDK knowledge and guardrails to Yuki (`system/system_prompt.py` and `main/engineer-agent.ts`).
- Add `roku-sdk-tools` (`rk mcp`) coexistence detection helper in `main/mcp-clients.ts` and coexistence guidance in `packages/roku-engineer-studio-mcp`.

## 3.0.0 — 2026-10-20

- Add a desktop Engineer Workspace with an independent application identity and a complete Device Lab.
- Connect the original Python authoring engine to project browsing, editing, channel starters, seven integration previews, local checks, report exports, and ZIP packaging.
- Add revision-aware file saves and retained previous versions, plus a scoped Yuki tool loop that proposes edits for review.
- Include discovery, remote controls, sideloading, debugger, telnet, RALE / App Connector, network inspection, Action Scripts, Fiddle, static-analysis launcher, CLI, MCP, relay, and cloud-emulator capabilities.
- Preserve the original terminal's voice, web research, automode, and generation workflows while allowing offline project tools without AI credentials.
- Correct content-feed script placement / output type / duplicate HTTP request and RAF script placement; give the grid starter one MainScene and real image assets.
- Add source, protocol, real Electron, and packaged Windows verification; document remaining release gates separately.
- Adapt the workspace and assistant to compact windows and zoom, add a real-app screenshot gallery, and verify maximize / restore and fullscreen in both workspace and lab.
- Handle F11 explicitly in the frameless desktop window, keep the restore button in sync with fullscreen, and replace stale unpacked output on repeat builds.

This is a development build. See `docs/validation.md` for the evidence and external acceptance requirements.
