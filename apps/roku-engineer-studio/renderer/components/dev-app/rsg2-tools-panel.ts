/**
 * RSG 2.0 SDK Device Lab tools card (Perfetto trace capture, DCL management,
 * and Hermes/TypeScript stack-trace decoding).
 *
 * Delegates all operations through the existing allowlisted `window.engineer`
 * IPC bridge (`rk-run`, `rk-status`, `rk-trust`) — no arbitrary shell access
 * and no changes to the classic BrightScript Dev App workflows.
 */
import type { Project, RkCommand, RkStatus } from '../../../shared/engineer.js';
import type { DevAppDevice } from './dev-app-types.js';

type Rsg2ToolTab = 'perfetto' | 'dcl' | 'stack';

function createEl<K extends keyof HTMLElementTagNameMap>(
  tag: K,
  className?: string,
  text?: string
): HTMLElementTagNameMap[K] {
  const el = document.createElement(tag);
  if (className) el.className = className;
  if (text !== undefined) el.textContent = text;
  return el;
}

export function setupRsg2ToolsPanel(anchorCard: HTMLElement, device: DevAppDevice): void {
  if (!window.engineer) return;
  const parent = anchorCard.parentElement;
  if (!parent || parent.querySelector('.rsg2-tools-card')) return;

  const deviceRef = (device as DevAppDevice & { ip?: string }).ip || device.serialNumber || '';

  const card = createEl('section', 'rsg2-tools-card');
  card.setAttribute('aria-label', 'RSG 2.0 SDK Tools');
  card.style.cssText =
    'margin-top:12px;border:1px solid rgba(169,155,255,0.28);border-radius:10px;padding:12px;background:rgba(17,20,29,0.55);color:inherit;font-size:12px;';

  // Header row
  const header = createEl('div');
  header.style.cssText = 'display:flex;align-items:center;justify-content:space-between;gap:8px;margin-bottom:8px;';
  const titleWrap = createEl('div');
  titleWrap.style.cssText = 'display:flex;align-items:center;gap:8px;';
  const title = createEl('strong', undefined, 'RSG 2.0 SDK Tools');
  const badge = createEl('span', undefined, 'OS 16.0+');
  badge.style.cssText =
    'font-size:10px;padding:2px 6px;border-radius:999px;background:rgba(169,155,255,0.18);color:#c7bfff;letter-spacing:0.04em;';
  titleWrap.append(title, badge);

  const headerActions = createEl('div');
  headerActions.style.cssText = 'display:flex;align-items:center;gap:6px;';
  const statusPill = createEl('span', undefined, 'Checking workspace…');
  statusPill.style.cssText = 'font-size:11px;opacity:0.78;';
  const trustBtn = createEl('button', 'btn btn-small', 'Trust for rk');
  trustBtn.type = 'button';
  trustBtn.hidden = true;
  const refreshBtn = createEl('button', 'btn btn-small', 'Refresh');
  refreshBtn.type = 'button';
  headerActions.append(statusPill, trustBtn, refreshBtn);
  header.append(titleWrap, headerActions);

  // Tab bar
  const tabs = createEl('div');
  tabs.style.cssText = 'display:flex;gap:6px;margin-bottom:10px;border-bottom:1px solid rgba(255,255,255,0.08);padding-bottom:6px;';
  const makeTab = (id: Rsg2ToolTab, label: string) => {
    const btn = createEl('button', 'btn btn-small', label);
    btn.type = 'button';
    btn.dataset.rsg2Tab = id;
    btn.setAttribute('aria-pressed', 'false');
    return btn;
  };
  const perfettoTabBtn = makeTab('perfetto', 'Perfetto Trace');
  const dclTabBtn = makeTab('dcl', 'DCL Libraries');
  const stackTabBtn = makeTab('stack', 'Decode TS Stack');
  tabs.append(perfettoTabBtn, dclTabBtn, stackTabBtn);

  // Shared output pane
  const output = createEl('pre');
  output.style.cssText =
    'margin:8px 0 0;padding:8px;border-radius:6px;background:rgba(0,0,0,0.32);border:1px solid rgba(255,255,255,0.08);max-height:180px;overflow:auto;white-space:pre-wrap;word-break:break-word;font-size:11px;line-height:1.45;';
  output.textContent = 'Select a tool action above. Requires an open RSG 2.0 workspace with @roku-sdk/tooling installed.';

  // Tab 1: Perfetto
  const perfettoPane = createEl('div');
  perfettoPane.dataset.rsg2Pane = 'perfetto';
  const perfettoRow = createEl('div');
  perfettoRow.style.cssText = 'display:flex;align-items:center;gap:8px;flex-wrap:wrap;';
  const durLabel = createEl('label', undefined, 'Duration (s):');
  durLabel.style.cssText = 'opacity:0.85;';
  const durInput = createEl('input');
  durInput.type = 'number';
  durInput.min = '1';
  durInput.max = '60';
  durInput.value = '5';
  durInput.style.cssText = 'width:64px;padding:3px 6px;border-radius:4px;border:1px solid rgba(255,255,255,0.2);background:rgba(0,0,0,0.25);color:inherit;';
  const recordBtn = createEl('button', 'btn btn-small btn-primary', 'Record Perfetto Trace');
  recordBtn.type = 'button';
  perfettoRow.append(durLabel, durInput, recordBtn);

  const threadLegend = createEl('div');
  threadLegend.style.cssText = 'margin-top:8px;font-size:11px;opacity:0.82;line-height:1.45;';
  threadLegend.textContent =
    'Key tracks: ts_event_dev (TypeScript logic) · RenderThr:Main (main SceneGraph render) · AuxRenderThread (busy-frame offload) · rokuos.typescript (SDK events).';
  perfettoPane.append(perfettoRow, threadLegend);

  // Tab 2: DCL Libraries
  const dclPane = createEl('div');
  dclPane.dataset.rsg2Pane = 'dcl';
  dclPane.hidden = true;
  const dclRow = createEl('div');
  dclRow.style.cssText = 'display:flex;align-items:center;gap:8px;flex-wrap:wrap;';
  const listDclBtn = createEl('button', 'btn btn-small btn-primary', 'List Installed DCLs');
  listDclBtn.type = 'button';
  const dclHint = createEl(
    'span',
    undefined,
    'Deploy order: sideload brsDCL/tsDCL packages first, verify with List Installed DCLs, then launch the host app.'
  );
  dclHint.style.cssText = 'font-size:11px;opacity:0.82;';
  dclRow.append(listDclBtn, dclHint);
  dclPane.append(dclRow);

  // Tab 3: Hermes Stack Decoder
  const stackPane = createEl('div');
  stackPane.dataset.rsg2Pane = 'stack';
  stackPane.hidden = true;
  const stackInput = createEl('textarea');
  stackInput.rows = 4;
  stackInput.placeholder = 'Paste a raw Hermes / JS stack trace from the device console…';
  stackInput.style.cssText =
    'width:100%;box-sizing:border-box;padding:6px 8px;border-radius:6px;border:1px solid rgba(255,255,255,0.2);background:rgba(0,0,0,0.28);color:inherit;font-family:monospace;font-size:11px;resize:vertical;';
  const decodeRow = createEl('div');
  decodeRow.style.cssText = 'display:flex;justify-content:flex-end;margin-top:6px;';
  const decodeBtn = createEl('button', 'btn btn-small btn-primary', 'Decode to TypeScript');
  decodeBtn.type = 'button';
  decodeRow.append(decodeBtn);
  stackPane.append(stackInput, decodeRow);

  card.append(header, tabs, perfettoPane, dclPane, stackPane, output);
  anchorCard.insertAdjacentElement('afterend', card);

  let activeRevision: string | undefined;
  let busy = false;

  const setActiveTab = (tab: Rsg2ToolTab) => {
    for (const btn of [perfettoTabBtn, dclTabBtn, stackTabBtn]) {
      const selected = btn.dataset.rsg2Tab === tab;
      btn.setAttribute('aria-pressed', String(selected));
      btn.style.opacity = selected ? '1' : '0.68';
    }
    perfettoPane.hidden = tab !== 'perfetto';
    dclPane.hidden = tab !== 'dcl';
    stackPane.hidden = tab !== 'stack';
  };
  setActiveTab('perfetto');

  async function refreshStatus(): Promise<void> {
    if (!window.engineer) return;
    try {
      const projRes = await window.engineer.request<Project | null>({ action: 'project' });
      if (!projRes.ok || !projRes.data) {
        activeRevision = undefined;
        statusPill.textContent = 'No workspace open';
        trustBtn.hidden = true;
        return;
      }
      activeRevision = projRes.data.revision;
      const statusRes = await window.engineer.request<RkStatus>({
        action: 'rk-status',
        revision: activeRevision,
      });
      if (!statusRes.ok) {
        statusPill.textContent = statusRes.error;
        trustBtn.hidden = true;
        return;
      }
      const st = statusRes.data;
      const serverNote = st.server.running ? ` · server :${st.server.port}` : '';
      statusPill.textContent = st.available
        ? `${st.trusted ? 'rk ready' : 'rk untrusted'}${serverNote}`
        : 'rk not installed';
      trustBtn.hidden = !st.available || st.trusted;
    } catch {
      statusPill.textContent = 'Workspace unavailable';
      trustBtn.hidden = true;
    }
  }

  async function invokeRk(
    rkCommand: RkCommand,
    extra: { durationSec?: number; stackTrace?: string } = {}
  ): Promise<void> {
    if (!window.engineer || busy) return;
    if (!activeRevision) {
      await refreshStatus();
    }
    if (!activeRevision) {
      output.textContent = 'Open an RSG 2.0 project in Engineer Workspace first.';
      return;
    }
    busy = true;
    output.textContent = `Running rk ${rkCommand}…`;
    try {
      const res = await window.engineer.request<{ exitCode: number; stdout: string; stderr: string; durationMs: number }>({
        action: 'rk-run',
        revision: activeRevision,
        rkCommand,
        device: deviceRef || undefined,
        ...extra,
      });
      if (!res.ok) {
        output.textContent = `Error: ${res.error}`;
        return;
      }
      const body = [res.data.stdout, res.data.stderr].filter(Boolean).join('\n').trim();
      output.textContent = `[exit ${res.data.exitCode} · ${res.data.durationMs} ms]\n${body || '(no output)'}`;
    } catch (err) {
      output.textContent = `Error: ${err instanceof Error ? err.message : String(err)}`;
    } finally {
      busy = false;
    }
  }

  perfettoTabBtn.addEventListener('click', () => setActiveTab('perfetto'));
  dclTabBtn.addEventListener('click', () => setActiveTab('dcl'));
  stackTabBtn.addEventListener('click', () => setActiveTab('stack'));

  refreshBtn.addEventListener('click', () => void refreshStatus());
  trustBtn.addEventListener('click', () => {
    if (!window.engineer || !activeRevision) return;
    void (async () => {
      const res = await window.engineer!.request<RkStatus>({ action: 'rk-trust', revision: activeRevision });
      if (!res.ok) {
        output.textContent = `Error: ${res.error}`;
        return;
      }
      await refreshStatus();
      output.textContent = 'Workspace trusted for allowlisted rk/pnpm commands.';
    })();
  });

  recordBtn.addEventListener('click', () => {
    const durationSec = Math.max(1, Math.min(60, Number(durInput.value) || 5));
    void invokeRk('perfetto', { durationSec });
  });
  listDclBtn.addEventListener('click', () => void invokeRk('dcl-list'));
  decodeBtn.addEventListener('click', () => {
    const stackTrace = stackInput.value.trim();
    if (!stackTrace) {
      output.textContent = 'Paste a Hermes stack trace first.';
      return;
    }
    void invokeRk('decode-stack', { stackTrace });
  });

  void refreshStatus();
}
