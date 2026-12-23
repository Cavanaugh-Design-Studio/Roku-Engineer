# Roku Engineer User Guide

Roku Engineer combines a desktop channel workspace, a device lab, a conversational Python terminal, a device-control CLI, and an MCP server. This guide covers the current source implementation, including RSG 2.0 support, expanded voice commands, and automatic terminal chat compression.

## Contents

1. [Choose an interface](#choose-an-interface)
2. [Install and launch](#install-and-launch)
3. [Configure Yuki and services](#configure-yuki-and-services)
4. [Use Engineer Workspace](#use-engineer-workspace)
5. [Build an RSG 2.0 project](#build-an-rsg-20-project)
6. [Work with Yuki](#work-with-yuki)
7. [Use the Python terminal](#use-the-python-terminal)
8. [Voice input and spoken replies](#voice-input-and-spoken-replies)
9. [Manage long conversations](#manage-long-conversations)
10. [Use Device Lab](#use-device-lab)
11. [Automate with the device CLI](#automate-with-the-device-cli)
12. [Connect an MCP host](#connect-an-mcp-host)
13. [Remote labs and cloud devices](#remote-labs-and-cloud-devices)
14. [Save and recover your work](#save-and-recover-your-work)
15. [Troubleshooting](#troubleshooting)
16. [Verify and build](#verify-and-build)

## Choose an interface

| Interface | Start it | Use it for |
| --- | --- | --- |
| Engineer Workspace | `npm start` | Create/open channels, edit source, review integrations and Yuki proposals, run checks, export reports |
| Device Lab | Switch to **Device Lab** in the desktop title bar | Discovery, remote control, sideloading, console/debugger, network inspection, Action Scripts, SDK diagnostics |
| Python terminal | `python roku_engineer.py` | Conversational development, voice, web research, automode, automatic chat compression |
| Device CLI | `npm run roku-engineer -- --help` | Scriptable device operations and offline Action Script validation |
| MCP server | Configure an MCP host; keep the desktop running for live tools | Device operations, reviewed scripts, debugger/network access, RSG SDK actions |

The two CLIs serve different purposes. Voice and conversation compression belong to the **Python terminal**. The Node `roku-engineer` CLI performs device operations; it does not start Yuki chat.

Offline workspace authoring and local checks need neither a Roku nor an AI key. Device operations, AI chat, research, speech, and cloud connections need their respective prerequisites.

## Install and launch

### Windows launch center

Double-click [Roku Engineer Launcher.cmd](<Roku Engineer Launcher.cmd>) in the checkout, or run `npm run launcher` when npm is available. Its native window opens before npm/Python packages need to be installed. Choose **Environment setup** for a per-tool installation profile, then use the launch buttons for Studio, Yuki CLI, the device terminal, and MCP connections.

The launcher offers runtime checks, optional WinGet installers and official download links, a checkout-local Python environment, activity logs with cancellation, persistent dark/light/system themes, and a desktop-shortcut button. MCP setup routes to Studio's host configuration or exports manual JSON. Runtime/dependency installation starts only when you choose a setup action. See the [launch center guide](docs/launcher.md) for profiles, recovery, and Windows prerequisites. Other platforms can use the source commands below.

### Requirements

| Requirement | Needed for |
| --- | --- |
| Node.js 24.17+ and npm | Desktop, device CLI, MCP, relay |
| Python 3.10+ and `requirements.txt` dependencies | Authoring engine and Python terminal; Python 3.13 is covered by local verification |
| Reachable developer-mode Roku and developer password where required | Hardware debugging, screenshots, sideloading, performance inspection |
| pnpm and project SDK dependencies | RSG compilation and tools; generated starters target Node 24+, pnpm 11, and Roku OS 16.0+ |
| Microphone permissions and PyAudio/PortAudio support | Terminal speech input |
| Java 21+ and analyzer runtime | Official static-analysis launcher |

Generated code's target versions are starting assumptions. Check your actual SDK and firmware before deploying a channel.

### Install from source

```bash
git clone https://github.com/Cavanaugh-Design-Studio/Roku-Engineer.git
cd Roku-Engineer
npm ci
python -m pip install -r requirements.txt
npm start
```

Run repository npm commands from the root directory. `npm ci` builds shared libraries, including the device API and MCP bundle. `npm start` builds and opens the desktop.

For an isolated Python environment on Windows:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe roku_engineer.py
```

On macOS/Linux use `.venv/bin/python`. The desktop detects the repository's `.venv`; you can instead select an interpreter in **Workspace settings** or set `ROKU_ENGINEER_PYTHON` for the desktop engine.

If Electron's runtime is missing, check whether package-manager policy blocked installation. The repository supports `node node_modules/electron/install.js` to install the runtime. If PyAudio requires native headers, complete your platform's PortAudio/PyAudio setup and retry dependency installation.

### Find your way around

![Engineer Workspace overview](docs/images/engineer-overview.png)

The sidebar contains **Overview**, **Project editor**, **Integrations**, **Readiness**, and **Workspace settings**. Development shortcuts open Device Lab, Action Scripts, BrightScript Fiddle, static analysis, and MCP settings.

Use the top-right maximize/restore button to fill the desktop. On Windows/Linux, **F11** enters/exits fullscreen; the restore button can also exit fullscreen. Use **Yuki** to collapse or reopen the assistant. In compact windows it opens as a drawer; closing it gives the editor more space.

## Configure Yuki and services

### Desktop settings

Open **Workspace settings**, enter an Anthropic model ID available to your account, enter an API key, and choose **Save settings**. Leave the key blank to retain a saved key. Select a Python executable if automatic detection is unsuitable, then use **Test Python connection**.

Saved desktop keys use OS encrypted storage; the renderer receives availability rather than the saved key. If secure storage is unavailable, use an environment key. Removing a saved key does not remove an environment key that remains configured.

### Environment configuration

Copy `example.env` to `.env` in the repository root. Keep real values out of Git. For example:

```dotenv
ANTHROPIC_API_KEY="replace-with-your-key"
MAINMODEL="your-chat-model-id"
TOOLCHECKERMODEL="your-tool-checker-model-id"
CODEEDITORMODEL="your-code-editor-model-id"
CODEEXECUTIONMODEL="your-code-analysis-model-id"
THINKING_EFFORT="high"
YUKI_CONTEXT_TOKENS="200000"
MAX_OUTPUT_TOKENS="64000"
```

Choose model IDs and limits supported by your account rather than assuming an example grants access.

| Setting | Purpose |
| --- | --- |
| `ANTHROPIC_API_KEY` | Yuki's requests; local authoring tools work without it |
| `MAINMODEL` | Terminal chat model; desktop fallback when no workspace model is saved |
| `TOOLCHECKERMODEL` | Terminal tool continuations and older-chat summaries |
| `CODEEDITORMODEL` | Terminal delegated editing |
| `CODEEXECUTIONMODEL` | Terminal code-analysis requests |
| `THINKING_EFFORT` | `high`, `medium`, or `low` for model IDs recognized by the terminal's adaptive-thinking support |
| `YUKI_CONTEXT_TOKENS` | Terminal local context-budget policy |
| `MAX_OUTPUT_TOKENS` | Terminal main/tool-continuation output allowance and context reserve |
| `TAVILY_API_KEY` | Optional terminal research |
| `ELEVEN_LABS_API_KEY`, `VOICE_ID`, `MODEL_ID` | Optional terminal spoken replies |
| `ROKU_ENGINEER_PYTHON` | Desktop interpreter override |

Restart the terminal after changing `.env`. Saved desktop model/Python settings take precedence over environment fallbacks. The terminal loads `.env` through python-dotenv; launch from the repository root for predictable configuration. Packaged apps show their engine folder in Workspace settings; configure that installation instead of assuming it reads the source checkout's `.env`.

Chat messages and files supplied to Yuki go to Anthropic. Terminal recognition sends captured audio to Google's speech service. Spoken replies send text to ElevenLabs; search queries go to Tavily. Configure the services you intend to use, and keep credentials out of source and chat.

## Use Engineer Workspace

### Create or open a channel

Choose **Create a channel**, enter its name/template, and select a parent folder. Or choose **Open project** and select an existing directory.

| Template | Starting point |
| --- | --- |
| SceneGraph / `basic` | Classic BrightScript/XML |
| Content grid / `grid` | Classic browsing-grid channel |
| SGDEX / `sgdex` | SGDEX channel; install the official SGDEX components separately |
| RSG 2.0 TypeScript / `rsg2` | TypeScript/TSX SDK starter |
| RSG 2.0 Hybrid / `rsg2-hybrid` | TypeScript/TSX and classic component interoperability |

Creation scaffolds files/assets; it does not install SDK dependencies or certify the channel. Switching projects clears workspace chat and pending proposals. Respond to unsaved-change prompts before switching or closing.

### Edit and save

![Project editor](docs/images/engineer-editor.png)

Open **Project editor**, filter/select a source path, edit it, and use the file-check action for local lint feedback. Save using the editor control or **Ctrl/Cmd+S**. **Ctrl/Cmd+K** opens the command palette for navigation and file search. Badges identify BrightScript, XML, TypeScript, TSX, and YAML.

Desktop source access is restricted to the selected project. Hidden files and unsupported types are excluded; symlink escapes are rejected. Enumeration caps are 2,000 text files and 40 MB total, with a 2 MB per-file editor limit. Tooling/output folders such as `.roku/`, `node_modules/`, `dist/`, and `dist-dev/` are omitted.

Saves check the file's previously read hash. If another application changed it, retain your draft, refresh/reread, and reconcile it. Previous bytes are retained under `.engineer/history/<backup-id>/`; recovery is manual.

### Preview integrations

Open **Integrations**, select a generator, and review before/after files. **Apply** writes the reviewed changes; canceling leaves the project unchanged.

| BrightScript integrations | RSG 2.0 integrations |
| --- | --- |
| Memory monitoring | AnchorNode bridge |
| Deep-link routing | FlexGrid shelf |
| Content feed task | Focus/modal navigation |
| RAF advertising | DCL host setup |
| Roku Pay | Testing Library suite |
| WebSocket task | |
| Server-sent events | |

![Review proposed file changes](docs/images/engineer-review.png)

These are scaffolds. Supply feed URLs, backend behavior, entitlement rules, assets, and dependencies. Check API support on your firmware and test the resulting channel on hardware.

### Check, export, and package

In **Readiness**, choose **Run project checks**, resolve errors, and review warnings. **Export report** saves Markdown through a native save dialog. For a classic channel, choose **Build channel ZIP**, then **Show ZIP** to reveal it.

ZIPs go under `.engineer/artifacts/` and show a SHA-256 hash. Packaging excludes hidden files, environment/private-key formats, symlinks, tooling caches, and previous archives. Inspect the artifact before sharing it; a file filter cannot identify every possible secret.

Local checks are heuristic. Use **Static analysis** for the official-tool launcher, and validate on representative devices before submission. The analyzer needs its own Java/runtime setup.

## Build an RSG 2.0 project

### Starter workflow

1. Create an **RSG 2.0 TypeScript** or **RSG 2.0 Hybrid** channel.
2. Review `package.json`, `pnpm-workspace.yaml`, `roku-config.ts`, and source.
3. Open **Readiness** and choose **Trust project** when ready to run that project's tooling.
4. Run **pnpm install**, **rk gen-types**, **Typecheck**, then **rk build**.
5. Inspect output and use the SDK-generated deployment artifact for sideloading.

Trust is required because dependency installation and project-local executables can run project code. Trust is saved for that path in desktop preferences; Yuki cannot silently grant it. A missing `rk` binary usually means the selected project's SDK dependencies have not been installed.

Starters contain `src/` TypeScript/TSX, component-host files, `pkg/` channel sources/assets, and SDK configuration. Hybrid starters include a classic component. `rk gen-types` supplies declarations for imported XML components.

### SDK checks

The local checker looks for `@roku-sdk/solid` usage, conflicting Node types in `tsconfig.json`, logger settings in `buildVariables`, missing FlexGrid peers, DCL module-registry setup, and in-app ECP patterns. These text checks do not compile or execute the SDK.

Keep `.roku/` machine-local state and developer passwords, dependencies, and generated output out of Git. The workspace omits these directories; ensure your channel's own ignore rules cover them too.

### Packaging limitation

The workspace rejects RSG packaging until `dist/` or `dist-dev/` exists. Its general-purpose ZIP action still archives the project tree while excluding tooling/build directories; it does **not** automatically select or normalize the SDK's compiled bundle. Use the artifact generated by `rk build` for actual RSG deployment. Inspect its manifest and runtime files before sideloading.

## Work with Yuki

### Desktop assistant

Open a project, configure a model/key, and type in the Yuki panel:

```text
Review this channel's launch flow and suggest improvements to deep-link handling.
```

The desktop agent can read source, validate locally, preview generators, and propose complete files. Review a proposal, then choose **Apply** if appropriate. A proposal is not an applied change. **Stop** cancels an investigation; the assistant reset control clears conversation.

Its loop is bounded to seven model turns and sixteen tool calls, with bounded recent message history. It does not use the terminal's automatic summaries. Desktop model settings do not enable terminal speech services.

### Terminal assistant

The Python terminal has broader tools: direct file writes, delegated edits, shell commands, generators, local validation, research, and device helpers. It is not confined to the desktop selected-project sandbox or review-before-Apply workflow. Use explicit paths and review changes in Git.

The terminal prompt builds its tool catalog from the registered tools. This includes the five RSG generators and `lint_rsg_typescript`, plus classic project/component creation, integrations, checks, packaging, and diagnostics. Project creation accepts `basic`, `grid`, `sgdex`, `rsg2`, and `rsg2-hybrid`.

## Use the Python terminal

Launch `python roku_engineer.py` from the repository root. Use natural-language requests with a concrete project path:

```text
Read C:/work/MyChannel/source/main.brs and explain its launch handling.
Create an rsg2-hybrid project named DemoChannel under C:/work.
Run local validation on C:/work/MyChannel and explain unresolved warnings.
Generate an RSG 2.0 focus-navigation scaffold in C:/work/DemoChannel.
```

These are AI requests, not shell subcommands. Replace example paths with your own; the model chooses the appropriate registered tools.

### Local controls

Enter commands as standalone phrases:

| Command | Result |
| --- | --- |
| `help` or `?` | Show help |
| `show menu` | Show the smart menu |
| `display interactive menu` | Open guided development menus |
| `voice` | Enter speech input |
| `test voice` | Run speech-input test mode |
| `image` | Prompt for an image path and question |
| `automode 5` | Start up to five iterations, then enter the initial goal |
| `save chat` | Export a timestamped Markdown transcript in the current directory |
| `reset` / `reset conversation` | Clear conversation, transcript, counters, cached files, and editor memory |
| `reset code editor` | Clear only delegated editor memory |
| `11labs on` / `11labs off` | Enable/disable spoken replies |
| `context status` | Show current input estimate, budget, compression count, cached files, and summary usage |
| `compress chat` | Compact older turns now when useful |
| `exit` | Leave the terminal |

### Automode

`automode` defaults to 25 iterations; `automode 5` requests a smaller limit. Enter the initial goal when prompted. The terminal can ask for the next iteration's instructions: this is iterative development, not guaranteed unattended completion. Yuki's `AUTOMODE_COMPLETE` response ends it; **Ctrl+C** interrupts automode.

The normal terminal tool loop is separately bounded to eight response rounds and sixteen executed tool calls per chat request. Ask a focused follow-up to continue after a limit. Review changes before deploying them.

## Voice input and spoken replies

### Start listening

Install the Python requirements, grant microphone access, start the terminal, and type `voice`. Speak a request or say a local command by itself. Say **switch to text** or **exit voice mode** to resume typing.

Recognition preserves the case returned by the service, including names/paths. It waits up to five seconds for speech and caps each phrase at thirty seconds. Silence/unintelligible speech is retried; microphone/service errors return to text input. Split longer dictation into separate requests.

### Spoken controls

These aliases also work at the text prompt. Matching ignores case, repeated spaces, and final `.`, `!`, or `?`. A larger sentence containing a command phrase remains an ordinary request.

| Phrases | Action |
| --- | --- |
| `voice help`, `show voice commands` | List spoken controls |
| `help`, `show help` | Show terminal help |
| `show menu` | Show the smart menu |
| `save chat`, `save conversation` | Export the full retained transcript |
| `reset conversation` | Clear chat, retained transcript, and caches |
| `show token usage` | Display session usage and context status |
| `show context`, `context status` | Display context estimates |
| `compress chat`, `compress conversation`, `compact chat` | Compact older history |
| `list cached files` | List cached source paths |
| `enable speech`, `unmute Yuki` | Enable spoken replies |
| `disable speech`, `mute Yuki` | Disable spoken replies |
| `repeat last response`, `say that again` | Repeat the latest visible assistant reply; speak it when speech is enabled |
| `reset code editor` | Clear editor memory |
| `exit voice mode`, `switch to text` | Resume typing |

`mute Yuki` controls output speech; it does not stop speech input. Use `switch to text` to leave listening mode. Save chat before reset if you need its history.

### Spoken-reply setup

Set `ELEVEN_LABS_API_KEY`, `VOICE_ID`, and `MODEL_ID` in `.env`, restart, then type `11labs on` or say `enable speech`. Use a speech model available to your ElevenLabs account. Enabling the toggle does not verify service access.

Playback streams through `mpv` when available, otherwise pydub. If playback fails, check the audio backend/FFmpeg setup. Without a usable speech service, text output remains. An ElevenLabs key is not needed just to recognize speech.

## Manage long conversations

### Automatic compression

Before each terminal chat/tool-continuation request, the engine estimates serialized input size, includes system/tools, bounds cached-file injection, and reserves output space. When history passes 80% of its remaining budget, it replaces an older prefix with continuation notes.

Summaries preserve goals, constraints, decisions, paths, completed actions, errors, and pending work. Up to four recent turns are kept, reduced to the latest turn when necessary. Tool calls and results stay together. Cached source is included whole or labeled as omitted; rereading refreshes it from disk.

Summaries use `TOOLCHECKERMODEL` with a 4,000-token response allowance and 30-second request timeout. If summarization fails or returns no text, the engine uses a labeled bounded transcript excerpt. Compression and summary input can omit older details. Consult source/exported chat when exact wording matters.

### Context settings

```dotenv
YUKI_CONTEXT_TOKENS="200000"
MAX_OUTPUT_TOKENS="64000"
```

These defaults reserve 64,000 output tokens and a 4,096-token safety margin, leaving **131,904 estimated input tokens** before system/tools/files are accounted for. The remaining history allowance sets its compression threshold. These values are a local policy, not a model capability declaration. Match your model/account; reducing output reserve leaves more input space.

`context status` shows the latest prepared request's estimated input and summary usage. Estimates are not a provider tokenizer or billing count. Session totals accumulate across requests and are not the current context size. Displayed cost estimates are informational rather than an account invoice. Summarization is an additional Anthropic call.

### Manual compression and export

Type/say `compress chat` to compact now; a short history can stay unchanged. An oversized active turn is rejected with guidance instead of silently truncating the current request. Use a smaller file/request, lower output reserve, or choose a supported larger input budget.

`save chat` writes `Chat_YYYYMMDD_HHMMSS_microseconds.md`, including turns no longer sent to the model. It does not export only the summary. Full transcripts remain in memory until reset/exit; this version has no automatic cross-session restoration. Export before closing/resetting. Reset does not undo file writes.

Automatic summaries apply to the Python terminal. Desktop chat has its own bounded recent-history flow.

## Use Device Lab

### Connect

Switch to **Device Lab**, discover devices/scan a subnet or add a known device, then select the intended target. Supply its developer password where required. Discovery depends on routing and device settings; a saved/discovered device does not prove developer operations are available.

| Surface | Workflow |
| --- | --- |
| Remote | D-pad, playback, keyboard/text input, floating remote |
| Dev App | Inspect/manage the sideloaded app, install an artifact, capture screenshots, inspect performance |
| Console/terminals | Read/filter/search telnet, open saved logs and supported port terminals |
| Debugger | Attach to a debuggable channel, wait for a stop, inspect stack/variables, step or continue |
| App Connector | Integrate TrackerTask, connect, discover functions/nodes, run supported calls |
| Network Inspector | Check prerequisites, configure capture/proxy, inspect requests/responses, search/export sessions |
| Action Scripts | Create/import a flow, validate it, review targets, run, inspect artifacts |
| BrightScript Fiddle | Edit a snippet; device execution needs a configured target |
| Static analysis | Configure/download the official runtime and analyze a representative channel |

Scripts support variables, conditions, waits, and executor controls. A valid script still needs the expected app state and integrations. App Connector needs a companion component in the channel; see [Roku components](roku-components/README.md).

Network capture/proxying needs platform drivers/permissions and relevant channel configuration. Follow Inspector setup guidance first. Treat logs, captured traffic, and exports as application data.

### RSG 2.0 SDK Tools

Open the RSG project in Engineer Workspace and install its SDK first. In the **Dev App** view, find **RSG 2.0 SDK Tools**, refresh status, and select **Trust for rk** when appropriate.

- **Perfetto Trace:** choose 1–60 seconds and record; inspect output for the generated artifact. Its track legend includes `ts_event_dev`, `RenderThr:Main`, and `AuxRenderThread`.
- **DCL Libraries:** list libraries through `rk dcl ls` for the selected device.
- **Decode TS Stack:** paste a Hermes stack trace and decode it with the selected project's tooling.

Actions use the active workspace/device. SDK access, firmware, credentials, and reachability remain prerequisites. The runner bounds command choices, time, and output; inspect exit codes/stderr rather than assuming the presence of a card proves success.

## Automate with the device CLI

Run from the repository root after installation/build:

```bash
npm run roku-engineer -- --help
npm run roku-engineer -- discover
npm run roku-engineer -- device info --ip 192.168.1.42
npm run roku-engineer -- script validate ./test-flow.json
```

Discovery/device info are read operations; script validation is offline. Replace the example target/path. Use global `--json` for machine-readable output.

Other groups include `keypress`, `launch`, `input-text`, `deeplink`, `sideload`, `screenshot`, `ecp`, `rale`, and `app-connector`. Inspect their `--help` before a device action. Use `ROKU_DEV_PASSWORD` where appropriate rather than embedding a developer password in saved commands; `--relay` selects a configured remote location.

```bash
npm run roku-engineer -- script --help
npm run roku-engineer -- sideload --help
npm run roku-engineer -- rale --help
```

See the [device API/CLI reference](packages/roku-engineer-studio-api/README.md) for contracts and scripting examples.

## Connect an MCP host

### Desktop-assisted configuration

Open **MCP & connections** or the desktop's MCP settings. Use a detected host's controls to install/enable **roku-engineer-studio**, inspect the generated configuration, then restart/reconnect the host to reload tools. Keep the desktop running for live bridge operations.

### Manual stdio configuration

After building shared libraries, hosts accepting `mcpServers` JSON can use:

```json
{
  "mcpServers": {
    "roku-engineer-studio": {
      "command": "node",
      "args": ["C:/path/to/Roku-Engineer/packages/roku-engineer-studio-mcp/dist/index.cjs"]
    }
  }
}
```

Replace the absolute path and adapt the wrapper to your host. Desktop-assisted configuration can use bundled Electron in Node mode instead. This is a tool server, not an embedded MCP App UI.

Run `probe_bridge`, then inspect the selected device/project before live actions. The server uses the desktop's local descriptor and per-launch authentication; do not copy its temporary token into a public config. Static schema/script validation can work without the bridge, while live tools need it.

### Tools and SDK coexistence

The current server has 57 tools, 4 resources, and 3 prompts. Its RSG group includes:

| Tool | Purpose |
| --- | --- |
| `rsg_project_status` | Inspect active project/SDK status |
| `rsg_gen_types` | Generate project-local types |
| `rsg_build` | Run an allowed SDK build |
| `rsg_decode_stack` | Decode a Hermes/TypeScript stack |
| `rsg_dcl_list` | List DCLs |
| `rsg_perfetto_capture` | Capture a trace |

RSG execution tools use active workspace trust. Set up the project in the desktop; MCP does not bypass trust. Roku's separate `roku-sdk-tools` (`rk mcp`) server can coexist under its own name. Configuring one server does not install/validate the other.

For a reviewed multi-step flow, validate an Action Script and send it to Builder for human review/run. Direct device tools perform individual operations instead of staging a script. See the [MCP reference](packages/roku-engineer-studio-mcp/README.md).

## Remote labs and cloud devices

Run the relay on a machine that can reach the Roku devices. From this source checkout:

```bash
npm run ci:remote-check
npm run remote-server
```

Its default port is 4951. Set `ROKU_ENGINEER_RELAY_TOKEN` before starting, configure matching client authentication, and use protected networking/TLS beyond a trusted lab. Add the location in desktop settings and select its device. The relay does not enable developer mode or supply device credentials.

`npm run deploy:remote-server` prepares the repository's self-contained relay-copy workflow. Follow the generated instructions and [relay reference](packages/roku-engineer-studio-remote-server/README.md). Do not assume renamed workspace packages are published to a registry.

Cloud emulators need your account/service access. Configure accounts/connections in the desktop, select the intended device, and verify video/connection/port status before workflows. Local fixtures do not verify paid-service behavior.

## Save and recover your work

| Data | Location/lifecycle | Handling |
| --- | --- | --- |
| Project source | Selected directory | Use Git/normal backups |
| Desktop save/Apply backups | `.engineer/history/<backup-id>/` | Inspect `changes.json` and numbered retained files; back up current work before manually restoring bytes |
| Workspace ZIPs | `.engineer/artifacts/` | Reveal from Readiness; inspect before sharing |
| Validation exports | Native save-dialog destination | Keep with the corresponding commit/device evidence |
| Terminal chat | In memory until reset/exit | Save before closing; reset is not undo |
| Chat exports | Timestamped `Chat_*.md` in current directory | Can contain source/tool output; review before sharing |
| Desktop preferences/trust | OS app user-data directory; `engineer-workspace.json` | Change through UI; saved keys use OS encryption when available |
| RSG local state | Project `.roku/` | Can contain developer credentials; exclude from Git/packages |

On a conflict, retain your draft, refresh/reread, and reconcile. After a write timeout, inspect the project before retrying; timeout is not proof nothing changed. Terminal tools can write directly and do not use the desktop review/backup contract for every operation.

## Troubleshooting

| Symptom | Check or next action |
| --- | --- |
| Python disconnected/module missing | Install requirements into the selected interpreter; test connection and check the engine folder |
| Desktop works, terminal import fails | Launch the same `.venv`, not another global Python |
| Electron executable missing | Check installation-script policy and install the runtime as described above |
| Yuki requests a key | Configure desktop settings or terminal environment; offline tools remain available |
| Model/request rejected | Check model access, quota, output allowance, and context settings |
| Context still too large | Use a smaller active request/file, lower output reserve, or a supported larger budget |
| Manual compression does nothing | Short history or an intact recent turn may not benefit |
| Summary unavailable | Use the labeled excerpt and saved transcript/source for exact older details |
| Spoken control becomes an AI request | Say it by itself; use `voice help` for exact phrases |
| No microphone/PyAudio error | Check OS permissions, audio device, and native audio dependencies; use text input |
| No spoken reply | Check toggle, ElevenLabs key/voice/model, network, and playback backend |
| Missing `rk` | Install the selected channel's SDK dependencies, not just this repository's dependencies |
| SDK action needs trust | Review the project, then trust it from Readiness/SDK Tools |
| RSG ZIP is not a deployment build | Use the SDK-generated artifact; workspace ZIP does not select a compiled bundle |
| Device unreachable | Check selected target/location, routing, device settings, and credentials |
| Empty console/App Connector | Launch the expected channel and verify debug/companion integration |
| Empty capture | Check Inspector readiness, platform prerequisites, and proxy/channel configuration |
| SDK card fails | Refresh status; inspect selected workspace/device, dependencies, trust, and stderr |
| MCP offline | Start desktop, reconnect host, retry `probe_bridge`, check absolute paths |
| MCP tools stale | Rebuild/reconnect; clear that host's descriptor cache if its setup requires it |
| Save conflict | Refresh/reread; reconcile changes instead of reusing a stale proposal |

When reporting an issue, include the affected command, sanitized error, project kind, OS/Python/Node versions, and reproduction steps. Exclude keys, passwords, `.env`, `.roku/` credentials, and bridge tokens.

## Verify and build

After dependency installation, run from the repository root:

```bash
npm run typecheck
npm test
npm run engine:test
npm run test:engineer
npm run ci:app-check
npm run ci:api
npm run ci:remote-check
npm run smoke:transports
npm run studio:smoke
node scripts/verify-window-controls.mjs
```

Desktop smoke uses real local IPC/Python with scripted native pickers. Voice/context tests use mocked speech/providers. Transport smoke sends no device commands. These do not establish audio quality, live summary quality, installed-host behavior, hardware compatibility, or paid-service access.

For an unsigned Windows app folder:

```bash
npm run build:win:unpacked
```

This folder build skips optional native rebuilding; packet capture needs separate acceptance. `npm run build:win`, `npm run build:mac`, and `npm run build:linux` are platform packaging targets. Signing/notarization and clean-machine validation need separate setup. Python/dependencies remain external desktop-engine prerequisites.

See the [validation record](docs/validation.md), [capability inventory](docs/capability-inventory.md), [architecture](docs/architecture.md), and [desktop installation guide](docs/studio-installation.md) for exact coverage. Generated scaffolds and local checks do not guarantee certification or production acceptance.
