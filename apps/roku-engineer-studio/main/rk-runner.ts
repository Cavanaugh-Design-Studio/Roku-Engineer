import { execFile } from 'node:child_process';
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';
import type { RkCommand, RkServerInfo, RkStatus } from '../shared/engineer';

const MAX_OUTPUT = 512 * 1024;
const ALLOWED_COMMANDS: ReadonlySet<RkCommand> = new Set([
  'install',
  'gen-types',
  'typecheck',
  'test',
  'build',
  'dev-build',
  'decode-stack',
  'dcl-list',
  'perfetto',
  'server-status',
]);

export type RkRunOptions = {
  projectRoot: string;
  command: RkCommand;
  stackTrace?: string;
  device?: string;
  durationSec?: number;
  signal?: AbortSignal;
  timeoutMs?: number;
};

export type RkRunResult = {
  command: RkCommand;
  exitCode: number;
  stdout: string;
  stderr: string;
  durationMs: number;
};

function resolveLocalRkBinary(projectRoot: string): string | undefined {
  const candidates = process.platform === 'win32'
    ? [
        path.join(projectRoot, 'node_modules', '.bin', 'rk.cmd'),
        path.join(projectRoot, 'node_modules', '.bin', 'rk.exe'),
      ]
    : [path.join(projectRoot, 'node_modules', '.bin', 'rk')];
  return candidates.find(candidate => fs.existsSync(candidate));
}

function truncate(value: string): string {
  return value.length > MAX_OUTPUT ? value.slice(0, MAX_OUTPUT) + '\n…[output truncated]' : value;
}

function execFilePromise(
  file: string,
  args: string[],
  options: { cwd: string; timeoutMs: number; signal?: AbortSignal },
): Promise<{ exitCode: number; stdout: string; stderr: string }> {
  return new Promise(resolve => {
    const isWinCmd = process.platform === 'win32' && /\.(cmd|bat)$/i.test(file);
    const execTarget = isWinCmd ? process.env.ComSpec || 'cmd.exe' : file;
    const execArgs = isWinCmd ? ['/d', '/s', '/c', file, ...args] : args;

    execFile(
      execTarget,
      execArgs,
      {
        cwd: options.cwd,
        timeout: options.timeoutMs,
        maxBuffer: MAX_OUTPUT,
        windowsHide: true,
        signal: options.signal,
        shell: false,
      },
      (error, stdout, stderr) => {
        if (!error) {
          resolve({ exitCode: 0, stdout: truncate(String(stdout ?? '')), stderr: truncate(String(stderr ?? '')) });
          return;
        }
        const errCode = typeof (error as NodeJS.ErrnoException).code === 'number'
          ? ((error as NodeJS.ErrnoException).code as unknown as number)
          : 1;
        resolve({
          exitCode: errCode,
          stdout: truncate(String(stdout ?? '')),
          stderr: truncate(String(stderr || error.message || 'Command failed.')),
        });
      },
    );
  });
}

export async function probeRkServer(projectRoot: string): Promise<RkServerInfo> {
  const serverFile = path.join(projectRoot, '.roku', 'rk-server.json');
  if (!fs.existsSync(serverFile)) return { running: false };
  try {
    const info = JSON.parse(fs.readFileSync(serverFile, 'utf8')) as { port?: unknown; pid?: unknown; rkRoot?: unknown };
    const port = Number(info.port);
    if (!Number.isInteger(port) || port < 1 || port > 65535) return { running: false };
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 1500);
    try {
      const res = await fetch(`http://127.0.0.1:${port}/api/health`, { signal: controller.signal });
      if (!res.ok) return { running: false };
      return {
        running: true,
        port,
        pid: typeof info.pid === 'number' ? info.pid : undefined,
        rkRoot: typeof info.rkRoot === 'string' ? info.rkRoot : projectRoot,
      };
    } finally {
      clearTimeout(timer);
    }
  } catch {
    return { running: false };
  }
}

export async function getRkStatus(projectRoot: string, trusted: boolean): Promise<RkStatus> {
  const rkPath = resolveLocalRkBinary(projectRoot);
  const server = await probeRkServer(projectRoot);
  const pnpmCheck = await execFilePromise(process.platform === 'win32' ? 'pnpm.cmd' : 'pnpm', ['--version'], {
    cwd: projectRoot,
    timeoutMs: 5000,
  });
  let rkVersion: string | undefined;
  if (rkPath && trusted) {
    const ver = await execFilePromise(rkPath, ['--version'], { cwd: projectRoot, timeoutMs: 8000 });
    if (ver.exitCode === 0) rkVersion = ver.stdout.trim();
  }
  return {
    available: Boolean(rkPath),
    rkPath,
    rkVersion,
    pnpmAvailable: pnpmCheck.exitCode === 0,
    server,
    trusted,
  };
}

export async function runRkCommand(options: RkRunOptions): Promise<RkRunResult> {
  if (!ALLOWED_COMMANDS.has(options.command)) {
    throw new Error(`Disallowed rk command: ${options.command}`);
  }
  const root = fs.realpathSync(options.projectRoot);
  if (!fs.statSync(root).isDirectory()) {
    throw new Error('Project root must be an existing directory.');
  }
  const started = Date.now();
  const timeoutMs = options.timeoutMs ?? (options.command === 'install' ? 180_000 : 120_000);
  const rkPath = resolveLocalRkBinary(root);

  if (options.command === 'server-status') {
    const info = await probeRkServer(root);
    return {
      command: options.command,
      exitCode: 0,
      stdout: JSON.stringify(info, null, 2),
      stderr: '',
      durationMs: Date.now() - started,
    };
  }

  if (options.command === 'install') {
    const pnpmBin = process.platform === 'win32' ? 'pnpm.cmd' : 'pnpm';
    const res = await execFilePromise(pnpmBin, ['install'], { cwd: root, timeoutMs, signal: options.signal });
    return { command: options.command, ...res, durationMs: Date.now() - started };
  }

  if (options.command === 'typecheck') {
    const pnpmBin = process.platform === 'win32' ? 'pnpm.cmd' : 'pnpm';
    const res = await execFilePromise(pnpmBin, ['exec', 'tsc', '--noEmit'], { cwd: root, timeoutMs, signal: options.signal });
    return { command: options.command, ...res, durationMs: Date.now() - started };
  }

  if (options.command === 'test') {
    const pnpmBin = process.platform === 'win32' ? 'pnpm.cmd' : 'pnpm';
    const res = await execFilePromise(pnpmBin, ['test'], { cwd: root, timeoutMs, signal: options.signal });
    return { command: options.command, ...res, durationMs: Date.now() - started };
  }

  if (!rkPath) {
    throw new Error('Local @roku-sdk/tooling (rk) binary not found in node_modules/.bin. Run pnpm install first.');
  }

  let args: string[];
  let tempStackFile: string | undefined;
  try {
    switch (options.command) {
      case 'gen-types':
        args = ['gen-types'];
        break;
      case 'build':
        args = ['build'];
        break;
      case 'dev-build':
        args = ['dev', '--no-sideload'];
        break;
      case 'dcl-list':
        args = ['dcl', 'ls'];
        if (options.device && /^[A-Za-z0-9_.:-]{1,64}$/.test(options.device)) {
          args.push('--device', options.device);
        }
        break;
      case 'perfetto': {
        const secs = Math.max(1, Math.min(60, Math.round(options.durationSec ?? 5)));
        args = ['perfetto', 'record', '--duration', String(secs)];
        if (options.device && /^[A-Za-z0-9_.:-]{1,64}$/.test(options.device)) {
          args.push('--device', options.device);
        }
        break;
      }
      case 'decode-stack': {
        if (!options.stackTrace || typeof options.stackTrace !== 'string') {
          throw new Error('Provide a stack trace to decode.');
        }
        if (options.stackTrace.length > 200_000) {
          throw new Error('Stack trace exceeds the 200 KB limit.');
        }
        tempStackFile = path.join(os.tmpdir(), `roku-engineer-stack-${Date.now()}.txt`);
        fs.writeFileSync(tempStackFile, options.stackTrace, 'utf8');
        args = ['decode-stack', '--file', tempStackFile];
        break;
      }
    }
    const res = await execFilePromise(rkPath, args, { cwd: root, timeoutMs, signal: options.signal });
    return { command: options.command, ...res, durationMs: Date.now() - started };
  } finally {
    if (tempStackFile) {
      try { fs.unlinkSync(tempStackFile); } catch { /* ignore cleanup error */ }
    }
  }
}
