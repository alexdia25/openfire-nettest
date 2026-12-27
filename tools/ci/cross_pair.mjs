// A desktop program and a browser page meet by room code and play the recorded match (netplay stage N8, alexdia25/openfire#156, wiki
// document 205; tests/recorded_match/net_pair.gd on both sides). The desktop program hosts; the page joins with its code.
//
//   GODOT=<Godot binary> node tools/ci/cross_pair.mjs <url of the Replay export's index.html> <room server ws://...> <desktop out> <page out> [timeout seconds]
//
// Both must be the same build: export the page with OPENFIRE_BUILD_ID=dev (a program run from the project calls itself "dev"). Run it in the
// game's folder, with the WebRTC extension fetched (tools/fetch_webrtc.sh) and the `playwright` package and its Chromium installed.
import { chromium } from 'playwright';
import { spawn } from 'node:child_process';
import { writeFileSync } from 'node:fs';

const [url, server, outDesktop, outPage, timeoutArg] = process.argv.slice(2);
const timeout = Number(timeoutArg || 300) * 1000;
const desktop = spawn(process.env.GODOT || 'godot', ['--headless', '--audio-driver', 'Dummy', '--path', '.',
  'res://tests/recorded_match/match_web.tscn', '--', 'net=host', `server=${server}`, `out=${outDesktop}`]);
const ended = new Promise((done) => desktop.on('exit', (code) => done(code)));
const roomCode = new Promise((done, fail) => {
  let text = '';
  const take = (d) => {
    process.stdout.write(`[desktop] ${d}`);
    text += d;
    const m = text.match(/in room ([A-Z0-9]{5}) /);
    if (m) done(m[1]);
  };
  desktop.stdout.on('data', take);
  desktop.stderr.on('data', take);
  ended.then((code) => fail(new Error(`the desktop program ended (${code})`)));
  setTimeout(() => fail(new Error('the desktop program got no room')), 60000).unref();
});
const browser = await chromium.launch({
  args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist', '--disable-features=WebRtcHideLocalIpsWithMdns'],
});
let result = 0;
try {
  const code = await roomCode;
  const page = await browser.newPage();
  page.on('console', (m) => console.log(`[page ${m.type()}] ${m.text()}`));
  await page.goto(`${url}?net=join&server=${server}&code=${code}`);
  await page.waitForFunction(() => window.ofNetHashes !== undefined || window.ofError, null, { timeout, polling: 500 });
  const [hashes, error] = await page.evaluate(() => [window.ofNetHashes, window.ofError]);
  if (error) throw new Error(`the page failed: ${error}`);
  writeFileSync(outPage, hashes);
  const left = await Promise.race([ended, new Promise((done) => setTimeout(() => done('still running'), 60000).unref())]);
  if (left !== 0) throw new Error(`the desktop program did not end well (${left})`);
  console.log('cross pair: both played to the end');
} catch (e) {
  console.error(`the cross pair did not finish: ${e.message}`);
  result = 1;
} finally {
  await browser.close();
  desktop.kill();
}
process.exit(result);
