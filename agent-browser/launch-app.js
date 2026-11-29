// Opens the viewer like a standalone app window (Chrome --app), no tabs.
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const VIEWER = 'http://127.0.0.1:18777/?v=8';
const candidates = [
  'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
  'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
  'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
  'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
];
const browser = candidates.find(c => { try { return fs.existsSync(c); } catch { return false; } }) || 'chrome.exe';

// start viewer server detached
const srv = spawn(process.execPath, ['viewer-server.js'], { cwd: import.meta.dirname, detached: true, stdio: 'ignore', windowsHide: true });
srv.unref();
await new Promise(r => setTimeout(r, 1200));

// open app window, maximized (F11 inside for real fullscreen)
spawn(browser, [`--app=${VIEWER}`, '--start-maximized'], { detached: true, stdio: 'ignore' }).unref();
console.log('[app] viewer opened as app window: ' + VIEWER);
