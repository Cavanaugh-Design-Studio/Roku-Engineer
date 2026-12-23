/** Public workspace contract. Secrets and unrestricted filesystem APIs never cross this bridge. */
export type LlmProvider = 'anthropic' | 'openai';
export type ThemeMode = 'dark' | 'light' | 'system';
export type ProjectKind = 'brightscript' | 'rsg2' | 'rsg2-hybrid';
export type ProjectFile = { path: string; size: number; sha256: string };
export type Project = { root: string; title: string; kind: ProjectKind; hasRkConfig?: boolean; files: ProjectFile[]; revision: string };
export type Change = { path: string; before?: string; beforeSha256: string | null; content: string };
export type Proposal = { title: string; changes: Change[] };
export type AgentMessage = { role: 'user' | 'assistant'; content: string };
export type RkCommand = 'install' | 'gen-types' | 'typecheck' | 'test' | 'build' | 'dev-build' | 'decode-stack' | 'dcl-list' | 'perfetto' | 'server-status';
export type RkServerInfo = { running: boolean; port?: number; pid?: number; rkRoot?: string; logSessions?: number };
export type RkStatus = { available: boolean; rkPath?: string; rkVersion?: string; pnpmAvailable: boolean; server: RkServerInfo; trusted: boolean };
export type WorkspaceResult<T = Record<string, unknown>> = { ok: true; data: T } | { ok: false; error: string };
export type WorkspaceAction = 'status' | 'restore' | 'pick' | 'scaffold' | 'project' | 'read' | 'apply' | 'preview' | 'validate' | 'lint' | 'package' | 'reveal' | 'settings' | 'configure' | 'chat' | 'export-report' | 'cancel' | 'tool' | 'rk-status' | 'rk-run' | 'rk-trust';
export type WorkspaceRequest = { action: WorkspaceAction; revision?: string; path?: string; changes?: Change[]; generator?: string; content?: string; name?: string; kind?: string; messages?: AgentMessage[]; provider?: LlmProvider; baseUrl?: string; workspaceId?: string; model?: string; apiKey?: string; clearKey?: boolean; python?: string; theme?: ThemeMode; rkCommand?: RkCommand; stackTrace?: string; device?: string; durationSec?: number };
export const ENGINEER_CHANNEL = 'engineer:workspace';
export type EngineerAPI = { request<T = Record<string, unknown>>(request: WorkspaceRequest): Promise<WorkspaceResult<T>> };
