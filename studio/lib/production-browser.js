import { randomUUID } from 'node:crypto';

const GAME_ORIGIN = 'https://arpitpalod.github.io';
const GAME_BASE = GAME_ORIGIN + '/airline-game/';
const SUPABASE_ORIGIN = 'https://ptdqbzwxvhkrwoneqptr.supabase.co';
const SANDBOX_NAME = 'airline-game-production-observer';
const RUNTIME_DIR = '/vercel/sandbox/browser-runtime';
const PLAYWRIGHT_VERSION = '1.66.1';
let browserSetupPromise;

export function validateProductionGameRoute(value) {
  const route = String(value || '').trim();
  if (!route) return '';
  if (route.length > 180 || !/^#\/[A-Za-z0-9/_?=&%-]*$/.test(route) || route.includes('..')) {
    throw new Error('Pass only an in-app hash route such as #/fleet. External URLs and path traversal are not allowed.');
  }
  return route;
}

async function runChecked(sandbox, cmd, args, options = {}) {
  const result = await sandbox.runCommand({ cmd, args, cwd: RUNTIME_DIR, ...options });
  if (result.exitCode !== 0) {
    throw new Error((await result.stderr()).slice(0, 1800) || (cmd + ' failed with exit code ' + result.exitCode));
  }
  return result;
}

async function getBrowserSandbox() {
  const { Sandbox } = await import('@vercel/sandbox');
  const sandbox = await Sandbox.getOrCreate({
    name: SANDBOX_NAME,
    resume: true,
    persistent: true,
    timeout: 240_000,
    resources: { vcpus: 1 },
    networkPolicy: 'allow-all'
  });
  if (!browserSetupPromise) {
    browserSetupPromise = (async () => {
      const check = await sandbox.runCommand({
        cmd: 'node',
        args: ['-e', "const fs=require('fs');const p=require('/vercel/sandbox/browser-runtime/node_modules/playwright');process.exit(fs.existsSync(p.chromium.executablePath())?0:1)"],
        cwd: RUNTIME_DIR,
        env: { PLAYWRIGHT_BROWSERS_PATH: RUNTIME_DIR + '/browsers' }
      }).catch(() => ({ exitCode: 1 }));
      if (check.exitCode !== 0) {
        const mkdir = await sandbox.runCommand({ cmd: 'mkdir', args: ['-p', RUNTIME_DIR] });
        if (mkdir.exitCode !== 0) throw new Error('Could not prepare the browser runtime directory.');
        await runChecked(sandbox, 'npm', ['init', '-y']);
        await runChecked(sandbox, 'npm', ['install', '--no-audit', '--no-fund', 'playwright@' + PLAYWRIGHT_VERSION]);
        await runChecked(sandbox, 'apt-get', ['update'], { sudo: true });
        await runChecked(sandbox, './node_modules/.bin/playwright', ['install-deps', 'chromium'], { sudo: true });
        await runChecked(sandbox, './node_modules/.bin/playwright', ['install', 'chromium'], {
          env: { PLAYWRIGHT_BROWSERS_PATH: RUNTIME_DIR + '/browsers' }
        });
      }
      await sandbox.update({
        timeout: 90_000,
        networkPolicy: {
          allow: [
            'arpitpalod.github.io',
            'ptdqbzwxvhkrwoneqptr.supabase.co'
          ]
        }
      });
    })().catch(error => {
      browserSetupPromise = null;
      throw error;
    });
  }
  await browserSetupPromise;
  return sandbox;
}

export async function inspectProductionGame({ route = '' } = {}) {
  const hashRoute = validateProductionGameRoute(route);
  const sandbox = await getBrowserSandbox();
  const id = randomUUID();
  const script = `import { chromium } from 'playwright';
const id = ${JSON.stringify(id)};
const route = ${JSON.stringify(hashRoute)};
const target = ${JSON.stringify(GAME_BASE)} + route;
const allowedOrigins = new Set([${JSON.stringify(GAME_ORIGIN)}, ${JSON.stringify(SUPABASE_ORIGIN)}]);
const browser = await chromium.launch({ headless: true, args: ['--no-sandbox'] });
const page = await browser.newPage({ viewport: { width: 1440, height: 1000 }, deviceScaleFactor: 1 });
const consoleErrors = [], pageErrors = [], failedRequests = [], blockedRequests = [];
page.on('console', message => { if (message.type() === 'error' && consoleErrors.length < 25) consoleErrors.push(message.text().slice(0, 400)); });
page.on('pageerror', error => { if (pageErrors.length < 25) pageErrors.push(String(error.message || error).slice(0, 400)); });
page.on('requestfailed', request => { if (failedRequests.length < 30) failedRequests.push({ url: request.url().slice(0, 300), error: request.failure()?.errorText || 'failed' }); });
await page.route('**/*', async routeRequest => {
  const request = routeRequest.request();
  let url;
  try { url = new URL(request.url()); } catch { return routeRequest.abort(); }
  if (!['GET', 'HEAD', 'OPTIONS'].includes(request.method())) {
    if (blockedRequests.length < 30) blockedRequests.push({ method: request.method(), url: request.url().slice(0, 240) });
    return routeRequest.abort();
  }
  if (url.protocol !== 'https:' || !allowedOrigins.has(url.origin)) {
    if (blockedRequests.length < 30) blockedRequests.push({ method: request.method(), url: request.url().slice(0, 240) });
    return routeRequest.abort();
  }
  return routeRequest.continue();
});
let responseStatus = null, navigationError = null;
try {
  const response = await page.goto(target, { waitUntil: 'domcontentloaded', timeout: 45000 });
  responseStatus = response?.status() ?? null;
  await page.waitForTimeout(1800);
} catch (error) {
  navigationError = String(error.message || error).slice(0, 700);
}
const observation = await page.evaluate(() => {
  const text = document.body?.innerText || '';
  const visible = element => {
    const rect = element.getBoundingClientRect(), style = getComputedStyle(element);
    return rect.width > 0 && rect.height > 0 && style.visibility !== 'hidden' && style.display !== 'none';
  };
  const controls = selector => [...document.querySelectorAll(selector)].filter(visible).slice(0, 60).map(element => ({
    tag: element.tagName.toLowerCase(),
    text: (element.innerText || element.getAttribute('aria-label') || element.getAttribute('placeholder') || '').trim().slice(0, 140),
    type: element.getAttribute('type') || null,
    disabled: 'disabled' in element ? !!element.disabled : false
  }));
  return {
    title: document.title,
    headings: [...document.querySelectorAll('h1,h2,h3')].filter(visible).slice(0, 30).map(x => x.innerText.trim().slice(0, 180)),
    bodyText: text.slice(0, 12000),
    buttons: controls('button,[role="button"]'),
    links: controls('a[href]'),
    inputs: controls('input,textarea,select')
  };
});
const screenshotPath = '/vercel/sandbox/browser-runtime/' + id + '.png';
await page.screenshot({ path: screenshotPath, type: 'png', fullPage: false });
const authWall = /sign in|log in|welcome back|create account|email address/i.test(observation.bodyText)
  && observation.inputs.some(input => /email|password/i.test((input.type || '') + ' ' + input.text));
console.log(JSON.stringify({
  target, finalUrl: page.url(), responseStatus, navigationError, authWall,
  ...observation, consoleErrors, pageErrors, failedRequests, blockedRequests, screenshotPath
}));
await browser.close();
`;
  await sandbox.writeFiles([{ path: RUNTIME_DIR + '/inspect-' + id + '.mjs', content: Buffer.from(script) }]);
  const result = await runChecked(sandbox, 'node', ['inspect-' + id + '.mjs'], {
    env: { PLAYWRIGHT_BROWSERS_PATH: RUNTIME_DIR + '/browsers' }
  });
  const stdout = await result.stdout();
  let observation;
  try { observation = JSON.parse(stdout.trim().split('\n').at(-1)); }
  catch { throw new Error('Browser observer returned malformed output: ' + stdout.slice(0, 1200)); }
  const screenshot = await sandbox.readFileToBuffer({ path: observation.screenshotPath });
  await sandbox.runCommand({ cmd: 'rm', args: ['-f', RUNTIME_DIR + '/inspect-' + id + '.mjs', observation.screenshotPath], cwd: RUNTIME_DIR }).catch(() => {});
  return {
    observation: {
      ...observation,
      screenshotPath: undefined,
      screenshot: screenshot ? { captured: true, mimeType: 'image/png', bytes: screenshot.length } : { captured: false }
    },
    screenshot: screenshot ? { type: 'image', data: screenshot.toString('base64'), mimeType: 'image/png' } : null
  };
}
