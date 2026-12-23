import { test } from 'node:test';
import assert from 'node:assert/strict';
import * as fs from 'node:fs';
import * as http from 'node:http';
import * as os from 'node:os';
import * as path from 'node:path';
import { probeRkServer, runRkCommand } from '../apps/roku-engineer-studio/main/rk-runner';

test('probeRkServer returns running=false when no coordination file exists', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 're-rk-none-'));
  try {
    const info = await probeRkServer(dir);
    assert.deepEqual(info, { running: false });
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('probeRkServer detects a live loopback rk server via .roku/rk-server.json', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 're-rk-live-'));
  const server = http.createServer((req, res) => {
    if (req.url === '/api/health') {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ ok: true }));
      return;
    }
    res.writeHead(404);
    res.end();
  });
  await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
  const address = server.address();
  const port = typeof address === 'object' && address ? address.port : 0;
  try {
    fs.mkdirSync(path.join(dir, '.roku'), { recursive: true });
    fs.writeFileSync(
      path.join(dir, '.roku', 'rk-server.json'),
      JSON.stringify({ port, pid: process.pid, rkRoot: dir }),
    );
    const info = await probeRkServer(dir);
    assert.equal(info.running, true);
    assert.equal(info.port, port);
    assert.equal(info.pid, process.pid);
  } finally {
    server.close();
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('runRkCommand rejects disallowed commands', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 're-rk-deny-'));
  try {
    await assert.rejects(
      runRkCommand({ projectRoot: dir, command: 'arbitrary-shell' as any }),
      /Disallowed rk command/,
    );
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('runRkCommand reports missing local rk binary clearly', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 're-rk-missing-'));
  try {
    await assert.rejects(
      runRkCommand({ projectRoot: dir, command: 'build' }),
      /rk\) binary not found/,
    );
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
