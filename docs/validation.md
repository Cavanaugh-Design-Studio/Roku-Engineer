# Validation record

This is a local development build, with separate release gates. Checks ran on Windows using Node 24.22.0, Python 3.13.7, and Electron 44.9.1.

The terminal and user-guide update passed the full `npm run verify` sequence on 2026-12-23: workspace typechecks, retained unit tests, 33 Python tests, 13 agent/runtime tests, desktop compilation, API/relay checks, 12 real Electron workflows, and compiled MCP/relay smoke. Guide checks also resolved every local link and contents anchor, checked npm script names, and confirmed coverage of every voice-command alias.

| Check | Result |
| --- | --- |
| Full workspace typecheck | Passed across platform, device API, MCP, network inspector, cloud client, Electron, renderer, scripts, relay, and experimental renderer |
| Retained device / protocol unit tests | 247 passed: API 126, network inspector 75, cloud client 46 |
| Python workspace, RSG 2.0, and terminal tests | 33 passed: 16 workspace/RSG tests plus 17 voice, context compression, tool protocol, transcript, and prompt tests |
| Agent, Python-child & `rk-runner` TS tests | 13 passed (includes RSG 2.0 guardrails, loopback `.roku/rk-server.json` probe, allowlist enforcement) |
| Desktop bundle | Passed; main/preload, workers, 194 renderer modules (including `rsg2-tools-panel.js`), and shared resources compiled |
| Desktop maintenance checks | Passed: artifact identity, remembered connections, cloud-account pruning, documentation versions, updater error classification |
| CLI import and command help | Passed; command identity is `roku-engineer` |
| Compiled MCP stdio | 57 tools (36 bespoke + 21 op-backed), 4 resources, 3 prompts; Action Script validation & RSG 2.0 SDK tool parity passed across all 6 locales |
| Compiled HTTP relay | Health, missing-token rejection, configured-token acceptance passed; zero device commands sent |
| Real Electron source workflow | 12 workflow checks passed; no captured renderer errors (re-run 2026-12-23, including 25 native window/view combinations and zoom checks) |
| Unsigned Windows folder package | Built with native dependency rebuild disabled; packaged launch and channel creation checked (2026-10-20 baseline) |
| Native window controls | Six checks passed in both source and packaged app: workspace / lab maximize-restore, F11 fullscreen, and fullscreen exit by F11 or the restore button (2026-10-20 baseline) |

The Electron workflow exercises project creation with real Python, required-field dialog Cancel, editing and backup saves, unsaved-change cancellation, generator preview / Apply, validation, report export, ZIP building, command search, Device Lab switching, and Action Scripts / Monaco Fiddle / analysis windows. Native pickers are scripted for repeatability. Screenshots were visually inspected; this does not prove native-picker interaction or device functionality.

Resize verification uses native Electron content sizing at 900 × 600, 1024 × 720, 1280 × 800, 1480 × 980, and 1920 × 1080, across Overview, Project editor, Integrations, Readiness, and Settings: 25 combinations. Requested and measured CSS dimensions match in the recorded matrix. Checks cover horizontal overflow and the bounds of the header, content, status, assistant toggle, editor toolbar, and editor footer. Additional 125% / 150% zoom checks keep the editor footer accessible. Yuki's drawer opens / closes in compact windows and can be collapsed / reopened on wide windows. The test forces display scale 1 for consistent screenshots; zoom coverage is not a claim of testing every OS DPI / multi-monitor configuration.

The packaged application check launches `Roku Engineer Studio.exe`, verifies application identity and included engine / license resources, and creates a channel using the bundled Python sources and locally installed Python dependencies. It restores workspace preferences after testing. Python is an external prerequisite; its dependencies are not bundled into the executable.

Window-control checks use real Electron window state and native `webContents.sendInputEvent` keyboard input. Both workspace and lab return to the original 1280 × 800 bounds after maximize / restore and fullscreen exit. Fullscreen updates the restore icon, and the top-right restore button can exit fullscreen. Repeat Windows packaging now replaces the previous unpacked output rather than silently retaining a stale executable.

Evidence is generated under `artifacts/` (ignored by Git): `studio-qa/report.json`, screenshots, `transport-smoke.json`, and `packaged-smoke.json`. Representative workspace screenshots are checked in under `docs/images/`.

Terminal voice recognition, TTS playback, and live Anthropic summary quality remain separate acceptance checks. Terminal tests use mocked speech and provider responses, verify batching and continuation tool IDs, force context compression, and test summary failure fallback plus transcript retention.

## Windows launch center

The native launch center passed 10 backend checks covering argument quoting, closed stdin, exit codes, timeout cleanup, active cancellation of a parent and descendant, pre-cancellation, redaction, profile isolation, manual MCP configuration, and atomic preferences. The GUI host compiled with Windows PowerShell 5.1. Electron typechecking and the desktop build passed; the isolated Electron integration verified MCP settings on cold launch and second-instance reuse with one main window.

The launcher's stdio probe reported 57 tools, 4 resources, and 3 prompts, with no device commands. Native UI review covered dark/light themes, saved theme/profile preferences, navigation, maximize/restore, and scrolling at the 940 × 660 minimum size. Representative screenshots are in the [launcher guide](launcher.md). Evidence includes `artifacts/launcher-qa/studio-routing.json`.

Clean-machine dependency setup, WinGet/UAC runtime installation, and real host/device/provider operation have not been accepted by these checks.

## Dependency gate

On 2026-12-22, `npm audit --audit-level=moderate` reported 25 vulnerabilities (8 moderate, 15 high, 2 critical). Running non-breaking `npm audit fix` (commit `efefe0a`) reduced this to 15 (6 moderate, 8 high, 1 critical). On 2026-12-23, bumping `vite` to `8.4.5` and `electron-builder` to `26.18.0` eliminated the last critical finding, leaving **14 vulnerabilities (6 moderate, 8 high, 0 critical)**.

Remaining advisories require breaking/override bumps or upstream releases:

- `minimatch` / `plist` (moderate/high, via `electron-builder`).
- `semver` (moderate, via `electron-updater`).
- `parse5` (high, via `babel-plugin-jsx-dom-expressions` / `jsdom`).
- `tar` (high, via `app-builder-lib`).

Dependency replacement / remediation and impact review remain a release gate. Re-run `npm audit` before release; counts change as advisories are published.

## External acceptance

- A real developer-mode Roku (including Roku OS 16.0+ for RSG 2.0 SDK): discovery, remote controls, screenshots, sideload / delete, performance measurements, Perfetto traces, DCL lists, Hermes stack decoding, telnet, debugger, App Connector, script execution, and multi-device relay.
- Representative firmware and generated BrightScript / SceneGraph behavior. SGDEX must be installed separately. Local heuristic checks are not official certification.
- Live Anthropic / Tavily / voice services, model access and billing, and OS audio permissions. Agent tests use provider fixtures and do not prove live generation.
- Installed MCP-host configuration and tool use. QA did not modify host configs.
- Cloud-emulator credentials, lifecycle, and live video / port bridges.
- Protected remote deployment, TLS, client authentication interoperability, and live network capture / proxy rules.
- Native packet-capture drivers / privileges. The local Windows folder build skipped native binding rebuilds; capture is not accepted by this build.
- Java 21+, official analyzer download, and analysis of a real channel package.
- Signed installers, notarized macOS builds, Linux builds, platform-specific keychains, and clean-machine installation. The local artifact is an unsigned Windows app folder.

## Reproduce

Run `npm run verify` after installing npm and Python dependencies. Check window controls with `node scripts/verify-window-controls.mjs`. For the unsigned Windows folder build use `npm run build:win:unpacked`. For its runtime smoke test, run `node scripts/verify-packaged-studio.mjs "<absolute path to Roku Engineer Studio.exe>"`. Pass the same executable path to `verify-window-controls.mjs` to check packaged window controls. Regenerate the identity assets with `npm run icons:generate`.
