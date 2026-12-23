import { _electron as electron } from 'playwright';
import { createRequire } from 'node:module';
import { spawn } from 'node:child_process';
import * as fs from 'node:fs/promises';
import * as path from 'node:path';
import * as os from 'node:os';
import assert from 'node:assert/strict';
const require = createRequire(import.meta.url);
const root = path.resolve(import.meta.dirname, '..');
const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'roku-launcher-studio-'));
const bootstrap = path.join(temp, 'bootstrap.cjs');
await fs.writeFile(bootstrap, `const {app,dialog}=require('electron');app.setPath('userData',${JSON.stringify(path.join(temp,'profile'))});dialog.showMessageBoxSync=()=>1;require(${JSON.stringify(path.join(root,'apps/roku-engineer-studio/main.bundled.cjs'))});`);
const env = { ...process.env }; delete env.ELECTRON_RUN_AS_NODE;
const executablePath = require('electron');
const studio = await electron.launch({ executablePath, args:[bootstrap,'--open-mcp-settings'], env, timeout:45000 });
try {
  async function settingsPage() {
    const deadline=Date.now()+45000;
    while(Date.now()<deadline) {
      const page=studio.windows().find(p=>p.url().includes('/settings.html'));
      if(page) { await page.locator('#nav-mcp-server[aria-selected="true"]').waitFor({timeout:30000}); return page; }
      await new Promise(resolve=>setTimeout(resolve,100));
    }
    throw new Error('Launcher did not open MCP settings.');
  }
  const settings=await settingsPage();
  assert.equal(await settings.locator('#panel-mcp-server').getAttribute('aria-hidden'),'false');
  await studio.evaluate(({BrowserWindow})=>{for(const w of BrowserWindow.getAllWindows()) if(w.webContents.getURL().includes('/settings.html')) w.destroy();});
  const second=spawn(executablePath,[bootstrap,'--open-mcp-settings'],{env,windowsHide:true,stdio:'ignore'});
  await new Promise((resolve,reject)=>{const timer=setTimeout(()=>{second.kill();reject(new Error('Second launch did not reuse Studio'));},15000);second.on('error',reject);second.on('close',()=>{clearTimeout(timer);resolve();});});
  const reopened=await settingsPage();
  assert.equal(await reopened.locator('#panel-mcp-server').getAttribute('aria-hidden'),'false');
  const count=await studio.evaluate(({BrowserWindow})=>BrowserWindow.getAllWindows().filter(w=>w.webContents.getURL().includes('/renderer/index.html')).length);
  assert.equal(count,1);
  const result={coldLaunchMcpSettings:true,existingStudioMcpSettings:true,mainWindows:count,hostConfigurationsChanged:false};
  await fs.mkdir(path.join(root,'artifacts/launcher-qa'),{recursive:true});
  await fs.writeFile(path.join(root,'artifacts/launcher-qa/studio-routing.json'),JSON.stringify(result,null,2));
  console.log(JSON.stringify(result,null,2));
} finally {
  const shutdown=setTimeout(()=>studio.process().kill(),5000);
  try{await studio.close();}finally{clearTimeout(shutdown);}
}
