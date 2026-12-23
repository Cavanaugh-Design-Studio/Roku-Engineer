/**
 * Application appearance / dark-mode system ('dark' | 'light' | 'system').
 *
 * Persists under `theme` in `app-settings.json` (default: `'dark'` to preserve
 * Roku Engineer Studio's signature dark palette unless the user selects `'light'`
 * or `'system'`).
 *
 * Setting Electron's `nativeTheme.themeSource` automatically drives Chromium's
 * `(prefers-color-scheme: light | dark)` media query, native form controls,
 * scrollbars, and dialogs across EVERY open BrowserWindow in real time —
 * including live OS dark/light transitions when set to `'system'`.
 */

import { IPC } from '../shared/ipc/channels';
import { loadSettings, saveSettings } from './settings';

const { BrowserWindow, nativeTheme } = require('electron') as typeof import('electron');

export type ThemeMode = 'dark' | 'light' | 'system';

export const DEFAULT_THEME_MODE: ThemeMode = 'dark';

export function sanitizeThemeMode(raw: unknown): ThemeMode {
  if (raw === 'light' || raw === 'system' || raw === 'dark') return raw;
  return DEFAULT_THEME_MODE;
}

export function getSavedThemeMode(): ThemeMode {
  const settings = loadSettings();
  return sanitizeThemeMode(settings['theme']);
}

export function broadcastThemeToAllWindows(mode: ThemeMode): void {
  for (const win of BrowserWindow.getAllWindows()) {
    if (win && !win.isDestroyed() && win.webContents && !win.webContents.isDestroyed()) {
      win.webContents.send(IPC.ThemeChanged, mode);
    }
  }
}

export function applyNativeTheme(mode: ThemeMode): void {
  try {
    if (nativeTheme.themeSource !== mode) {
      nativeTheme.themeSource = mode;
    }
  } catch {
    /* ignore in headless test contexts */
  }
}

export function initThemeFromSettings(): ThemeMode {
  const mode = getSavedThemeMode();
  applyNativeTheme(mode);
  return mode;
}

export function setAndApplyThemeMode(raw: unknown): ThemeMode {
  const mode = sanitizeThemeMode(raw);
  const settings = loadSettings();
  const prev = sanitizeThemeMode(settings['theme']);
  settings['theme'] = mode;
  saveSettings(settings);
  applyNativeTheme(mode);
  if (mode !== prev) {
    broadcastThemeToAllWindows(mode);
  }
  return mode;
}
