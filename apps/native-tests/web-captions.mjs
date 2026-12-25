// Local compatibility check against the same clip used in native subtitle tests.
// Usage: node apps/native-tests/web-captions.mjs <demo.mp4> [path/to/artplayer.js]
import { execFileSync, spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { once } from 'node:events';
import { randomUUID } from 'node:crypto';

const [demo, script] = process.argv.slice(2);
const browser = process.env.CHROME_BIN ?? (process.platform === 'darwin'
  ? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
  : process.platform === 'win32' ? join(process.env.ProgramFiles, 'Google/Chrome/Application/chrome.exe') : 'google-chrome');
const art = script ?? new URL('../web/node_modules/artplayer/dist/artplayer.js', import.meta.url);
const subtitles = n => execFileSync('ffmpeg', ['-nostdin', '-loglevel', 'error', '-i', demo, '-map', '0:s:' + n, '-f', 'webvtt', '-']);
const report = '/' + randomUUID();
const html = `<!doctype html><meta charset=utf-8><div id="player" style="width:800px;height:450px"></div>
<script src="/art.js"></script><script>
(async () => {
  const result = {};
  try {
    const art = new Artplayer({container:'#player', url:'/demo.mp4', type:'mp4', muted:true});
    const video = art.video;
    const wait = async fn => {
      for (let i = 0; i < 120; i++) {
        if (fn()) return;
        await new Promise(resolve => setTimeout(resolve, 50));
      }
      throw Error('Timeout');
    };
    await wait(() => video.readyState >= 2);
    video.currentTime = 5;
    await wait(() => !video.seeking && video.readyState >= 2);
    result.rawTracks = Array.from(video.textTracks, t => [t.kind,t.language,t.cues?.length]);
    const element = art.template.$subtitle;
    for (const [url, line, position] of [['/zh.vtt','测试片内中文字幕',12],['/en.vtt','English subtitle track',18]]) {
      await art.subtitle.switch(url, {type:'vtt',escape:true});
      art.subtitle.show = true;
      video.currentTime = position;
      await video.play();
      await wait(() => video.currentTime > position && element.innerText.includes(line) && element.getBoundingClientRect().height > 0);
      video.pause();
      result[url] = element.innerText.trim();
      if (result[url] !== line) throw Error('Unexpected cue');
    }
    art.subtitle.show = false;
    await wait(() => !element.getClientRects().length || getComputedStyle(element).visibility === 'hidden');
    result.hidden = true;
    art.destroy();
  } catch (e) { result.error = String(e); }
  await fetch('${report}', {method:'POST', body: JSON.stringify(result)});
})();
</script>`;
const routes = new Map([
  ['/', ['text/html', Buffer.from(html)]], ['/art.js', ['application/javascript', readFileSync(art)]],
  ['/demo.mp4', ['video/mp4', readFileSync(demo)]], ['/zh.vtt', ['text/vtt', subtitles(0)]], ['/en.vtt', ['text/vtt', subtitles(1)]]
]);
const { promise, resolve, reject } = Promise.withResolvers();
const server = createServer(async (req, res) => {
  if (req.url === report && req.method === 'POST') {
    let body = '';
    for await (const part of req) body += part;
    res.writeHead(204).end();
    resolve(body);
    return;
  }
  const entry = routes.get(req.url);
  if (!entry) return res.writeHead(404).end();
  const [type, data] = entry;
  res.setHeader('Content-Type', type);
  const range = /^bytes=(\d+)-(\d*)$/.exec(req.headers.range ?? '');
  if (range) {
    const start = Number(range[1]), end = Math.min(data.length - 1, Number(range[2] || data.length - 1));
    if (start > end) return res.writeHead(416).end();
    res.setHeader('Content-Range', 'bytes ' + start + '-' + end + '/' + data.length);
    res.statusCode = 206;
    res.end(data.subarray(start, end+1));
  } else res.end(data);
});
server.listen(0, '127.0.0.1');
await once(server, 'listening');
const profile = mkdtempSync(join(tmpdir(), 'wwp-web-caption-'));
const child = spawn(browser, ['--headless', '--no-first-run', '--disable-background-networking', '--user-data-dir=' + profile,
  'http://127.0.0.1:' + server.address().port], {stdio:'ignore'});
const closed = new Promise(done => child.once('close', code => { done(); reject(Error('Browser exited ' + code)); }));
child.once('error', reject);
const timeout = setTimeout(() => reject(Error('Browser test timed out')), 30000);
for (const signal of ['SIGTERM', 'SIGINT']) process.once(signal, () => reject(Error(signal)));
try {
  const result = JSON.parse(await promise);
  console.log(result);
  if (!result.hidden || result.error) process.exitCode = 1;
} finally {
  clearTimeout(timeout);
  server.close();
  server.closeAllConnections();
  child.kill();
  const kill = setTimeout(() => child.kill('SIGKILL'), 4000);
  await closed;
  clearTimeout(kill);
  rmSync(profile, {force:true, recursive:true, maxRetries:3});
}
