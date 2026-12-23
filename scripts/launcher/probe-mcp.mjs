/** Static stdio smoke only. Does not call any device or write tools. */
import { spawn } from 'node:child_process';
import * as path from 'node:path';
import * as fs from 'node:fs';
const root = path.resolve(process.argv[2] || path.join(import.meta.dirname, '../..'));
const script = path.join(root, 'packages/roku-engineer-studio-mcp/dist/index.cjs');
if (!fs.existsSync(script)) throw new Error('Build the MCP server first.');
const env = { ...process.env }; delete env.ELECTRON_RUN_AS_NODE;
const child = spawn(process.execPath, [script], { cwd: root, env, windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
child.stderr.resume();
let buffer = ''; let id = 0; const pending = new Map();
child.stdout.on('data', chunk => {
  buffer += chunk.toString();
  if (buffer.length > 2 * 1024 * 1024) { child.kill(); return; }
  let end;
  while ((end = buffer.indexOf('\n')) >= 0) {
    const line = buffer.slice(0, end); buffer = buffer.slice(end + 1);
    try {
      const message = JSON.parse(line); const waiter = pending.get(message.id);
      if (waiter) { clearTimeout(waiter.timer); pending.delete(message.id); message.error ? waiter.reject(new Error('MCP returned an error.')) : waiter.resolve(message.result); }
    } catch { /* Ignore non-JSON diagnostics; request deadline still applies. */ }
  }
});
const stopPending = () => { for (const waiter of pending.values()) { clearTimeout(waiter.timer); waiter.reject(new Error('MCP process stopped before replying.')); } pending.clear(); };
child.on('error', stopPending); child.on('exit', stopPending); child.stdin.on('error', () => {});
function rpc(method, params = {}) {
  const request = ++id;
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => { pending.delete(request); reject(new Error(`MCP timed out: ${method}`)); }, 8000);
    pending.set(request, { resolve, reject, timer });
    child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: request, method, params }) + '\n');
  });
}
try {
  const initialized = await rpc('initialize', { protocolVersion: '2024-11-05', capabilities: {}, clientInfo: { name: 'roku-engineer-launcher', version: '1.0.0' } });
  child.stdin.write(JSON.stringify({ jsonrpc: '2.0', method: 'notifications/initialized' }) + '\n');
  const tools = await rpc('tools/list'); const resources = await rpc('resources/list'); const prompts = await rpc('prompts/list');
  if (initialized.serverInfo?.name !== 'roku-engineer-studio' || !tools.tools?.length) throw new Error('Unexpected MCP identity or empty catalog.');
  console.log(JSON.stringify({ server: initialized.serverInfo.name, tools: tools.tools.length, resources: resources.resources.length, prompts: prompts.prompts.length, deviceCommandsSent: 0, liveBridgeTested: false }));
} finally { stopPending(); child.kill(); }
