# Roku Engineer Launch Center

The Windows launch center sets up and opens the tools in a Roku Engineer source checkout. It uses native WPF and the existing Roku Engineer branding, so its interface can open before Node/npm or Python dependencies are installed.

## Open it

Double-click [Roku Engineer Launcher.cmd](<../Roku Engineer Launcher.cmd>) in the repository root. With npm available, `npm run launcher` opens the same window.

Windows PowerShell 5.1 and the Windows desktop .NET Framework are required. On first use, the bootstrap compiles a small GUI host into `%LOCALAPPDATA%/RokuEngineerLauncher/bin/`. The host has its own icon and no terminal console. Build/cache and preferences are per-user; they do not require a global npm or pip installation. This is a source-checkout setup workflow. Existing platform app packaging commands remain available separately.

The launcher is Windows-specific. On macOS/Linux use the source commands in the [user guide](../userguide.md).

| Dark | Light |
| --- | --- |
| ![Launch center in dark mode](images/launcher-dark.jpg) | ![Launch center in light mode](images/launcher-light.jpg) |

## Launch tools

The home page checks runtime versions, dependencies, and compiled entry points. Readiness means a local tool can start; it does not validate API credentials, microphone access, a connected device, or a paid service.

- **Launch Studio** opens the desktop application or focuses its existing instance.
- A new Studio process inherits the launcher's checked Python interpreter unless `ROKU_ENGINEER_PYTHON` is already set. Studio's saved Python selection still takes priority. Restart an existing Studio process to pick up a newly installed environment.
- **Open Yuki CLI** opens an interactive PowerShell terminal running the Python assistant. A ready checkout `.venv` takes priority; a usable system Python is the fallback. The assistant still needs its own provider configuration for chat.
- **Open device terminal** opens a terminal with a session-local `roku-engineer` function and command help. This does not change your global PATH.
- **Connect MCP** opens the MCP setup page. MCP servers are started by your AI host; there is no independent graphical MCP app to launch.

Use **Create desktop shortcut** to add a shortcut with the custom icon. Keep the checkout in the same location or recreate the shortcut after moving it. Launching the center only checks your environment; installation begins when you select a setup action.

## Set up an environment

1. Open **Environment setup**.
2. Check Node.js and Python readiness. Use **Install with WinGet** if available, or the official runtime download links. Runtime installers can request Windows permission. WinGet is optional; its buttons are disabled when it is unavailable.
3. Choose a profile and review its plan.
4. Choose **Set up selected tools** and follow **Activity log**.
5. Refresh checks and launch the desired tool.

| Profile | Work performed |
| --- | --- |
| Complete toolkit | Shared npm dependencies/libraries, isolated Python environment and requirements, Studio build |
| Engineer Studio | Shared npm dependencies/libraries, Python authoring engine, Studio build |
| Yuki CLI | Create/reuse checkout `.venv`; install `requirements.txt` there |
| Device CLI | Shared npm dependencies and device/MCP library build |
| MCP server | Shared npm dependencies and device/MCP library build; host configuration follows separately |

Node 24.17+ and npm are needed for Node profiles. Python 3.10+ is needed for Python profiles. The Python installer shortcut targets the Python 3.13 package. Node's installer shortcut targets the WinGet Node LTS package; readiness still checks the repository's minimum version.

Runtime package identifiers are `OpenJS.NodeJS.LTS` and `Python.Python.3.13`, as listed in Microsoft's [Node](https://github.com/microsoft/winget-pkgs/blob/master/manifests/o/OpenJS/NodeJS/LTS/24.17.0/OpenJS.NodeJS.LTS.installer.yaml) and [Python](https://github.com/microsoft/winget-pkgs/blob/master/manifests/p/Python/Python/3/13/3.13.0/Python.Python.3.13.installer.yaml) package manifests. WinGet selects an available release when the user runs installation.

Missing npm packages are installed with the lockfile using `npm ci`. When packages already exist, setup retains them and rebuilds the selected outputs. Enable **Repair shared npm packages** to reinstall that dependency tree; close Studio first. npm and Python dependency installation can run package build scripts, so use a checkout you trust.

Python installation uses `.venv` and does not run global pip. Existing `.env`, project files, and host configurations are not rewritten. Only one launcher setup can run against a checkout at a time. Downloading platform runtimes or installing dependencies requires internet access.

Use **Cancel operation** to stop the current owned process tree. Completed steps are retained; inspect the log and retry to continue. Closing the launcher during an operation asks whether to cancel it first. Closing the launcher after launching tools does not close those independent tools.

## Connect MCP

1. Build the MCP server with the setup profile if needed.
2. Use **Open MCP host setup** to open Studio's existing MCP settings. That surface handles supported host formats and preserves unrelated entries.
3. Alternatively, copy or export the generated absolute-path `mcpServers` JSON and merge it into your host's configuration. Exporting JSON does not install it into a host.
4. Restart/reconnect the host. Keep Studio open for live device-bridge tools.
5. Use **Test stdio server** for a static handshake/catalog check. It lists tools, resources, and prompts without device commands or host-configuration writes. It does not prove live bridge/device behavior.

The launcher passes `--open-mcp-settings` to Studio. Current builds support it on initial launch and when reusing an existing instance. If Studio was started before this update, restart it or choose **MCP & connections** inside that already-running window.

## Appearance and logs

Choose **Dark**, **Light**, or **System** in the sidebar. Theme and profile preferences persist in `%LOCALAPPDATA%/RokuEngineerLauncher/preferences.json`; the previous preferences file is retained during replacement. System theme follows the Windows app-color preference when selected, without changing the OS setting.

The window resizes down to 940 × 660. Pages and the sidebar scroll when space is constrained. Installation work runs in a background job, keeping navigation and logs responsive.

Logs are stored in the launcher's per-user `operations/` folders. Each activity log rotates at roughly 1 MB and the visible view keeps a recent excerpt. Common API-key, password/token, and authenticated-URL patterns are redacted. Review logs before sharing: pattern matching is not a guarantee that all sensitive application data is removed. The launcher does not collect or save API credentials; configure those in Studio settings or the terminal environment.

## Troubleshooting

| Problem | Action |
| --- | --- |
| WinGet button unavailable | Use the official download link, install the runtime, then refresh. Restart the launcher if PATH changes are not visible. |
| Tool says setup required | Choose its setup profile; inspect missing runtime/dependency/bundle rows. |
| Dependency installation fails | Read exit status/output, resolve native-build or network issues, and retry. Completed steps remain. |
| Repair blocked while Studio runs | Close Studio before replacing its shared npm dependency tree. |
| Another setup owns the checkout | Wait for that operation to complete or cancel it from its launcher. |
| Python environment incomplete | Use the Python/Studio profile to install requirements into the checkout `.venv`. |
| MCP host setup asks for Studio | Set up Studio for the live bridge, or export manual server configuration for static host use. |
| Shortcut breaks after moving files | Recreate it from the checkout's new location. |
| GUI-host compilation fails | Review the bootstrap error and ensure Windows PowerShell/.NET desktop components are available. Existing command-line startup remains available. |

## Verification

```powershell
npm run launcher:test
npm run launcher:mcp-check
npm run studio:build
node scripts/verify-launcher-integration.mjs
```

Backend checks exercise native argument boundaries, closed stdin, timeout cleanup, cancellation, redaction, setup-profile isolation, configuration generation, and atomic preference updates. The Electron integration check verifies MCP settings on both cold launch and existing-instance reuse without writing host configuration. UI checks cover the live native window, navigation, dark/light appearance, and compact layout.

Clean-machine setup, actual WinGet runtime installation, platform installer elevation, dependency downloads on an empty machine, and live host/device/provider operation remain separate acceptance checks. Automated tests do not install system runtimes or use your AI credentials.
