import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import WebSocket from 'ws';
import { createServer, normalizePhone } from '../server.js';

let server, base;
before(async () => {
  server = createServer({
    fetchRelease: async () => [
      { name: 'Motobaze-1.2.0-windows-setup.exe', url: 'https://example.test/setup.exe' },
      { name: 'motobaze_1.2.0_amd64.deb', url: 'https://example.test/app.deb' },
      { name: 'Motobaze-1.2.0-x86_64.AppImage', url: 'https://example.test/app.AppImage' },
    ],
  });
  await new Promise((r) => server.listen(0, r));
  base = `http://localhost:${server.address().port}`;
});
after(() => server.closeAll());

async function api(path, { method = 'GET', body, token } = {}) {
  const res = await fetch(base + path, {
    method,
    headers: { 'Content-Type': 'application/json', ...(token && { Authorization: `Bearer ${token}` }) },
    body: body && JSON.stringify(body),
  });
  return { status: res.status, body: await res.json() };
}

test('normalizePhone', () => {
  assert.equal(normalizePhone('+1 (555) 123-4567'), '+15551234567');
  assert.equal(normalizePhone('0612345678'), '0612345678');
  assert.equal(normalizePhone('12'), null);
  assert.equal(normalizePhone('abc123456'), null);
});

test('sign up, log in, message in real time', async () => {
  const a = await api('/api/signup', { method: 'POST', body: { phone: '+1 555 000 1111', password: 'secret1' } });
  assert.equal(a.status, 200);
  assert.equal(a.body.user.phone, '+15550001111');

  const dup = await api('/api/signup', { method: 'POST', body: { phone: '+15550001111', password: 'other12' } });
  assert.equal(dup.status, 409);

  const short = await api('/api/signup', { method: 'POST', body: { phone: '+15550009999', password: '123' } });
  assert.equal(short.status, 400);

  const b = await api('/api/signup', { method: 'POST', body: { phone: '+15550002222', password: 'secret2' } });
  assert.equal(b.status, 200);

  const bad = await api('/api/login', { method: 'POST', body: { phone: '+15550001111', password: 'wrongpw' } });
  assert.equal(bad.status, 401);
  const good = await api('/api/login', { method: 'POST', body: { phone: '+15550001111', password: 'secret1' } });
  assert.equal(good.status, 200);

  assert.equal((await api('/api/me')).status, 401);
  assert.equal((await api('/api/users/+15550003333', { token: a.body.token })).status, 404);

  // B listens on a WebSocket and receives A's message as soon as it is sent.
  const ws = new WebSocket(`${base.replace('http', 'ws')}/ws?token=${b.body.token}`);
  const received = new Promise((resolve) => ws.on('message', (d) => {
    const m = JSON.parse(d);
    if (m.type === 'message') resolve(m.message);
  }));
  await new Promise((r) => ws.on('open', r));

  const sent = await api('/api/messages', { method: 'POST', token: a.body.token, body: { to: '+15550002222', text: 'hi B' } });
  assert.equal(sent.status, 200);
  const live = await received;
  assert.equal(live.text, 'hi B');
  assert.equal(live.from, '+15550001111');
  ws.close();

  await api('/api/messages', { method: 'POST', token: b.body.token, body: { to: '+15550001111', text: 'hi A' } });
  const hist = await api('/api/messages/%2B15550002222', { token: a.body.token });
  assert.deepEqual(hist.body.messages.map((m) => m.text), ['hi B', 'hi A']);

  const chats = await api('/api/chats', { token: b.body.token });
  assert.equal(chats.body.chats.length, 1);
  assert.equal(chats.body.chats[0].phone, '+15550001111');
  assert.equal(chats.body.chats[0].lastMessage.text, 'hi A');

  assert.equal((await api('/api/logout', { method: 'POST', token: a.body.token })).status, 200);
  assert.equal((await api('/api/me', { token: a.body.token })).status, 401);
});

test('block, report and delete account', async () => {
  const signup = async (phone) =>
    (await api('/api/signup', { method: 'POST', body: { phone, password: 'secret9' } })).body.token;
  const a = await signup('+15550007001');
  const b = await signup('+15550007002');
  const send = (token, to) => api('/api/messages', { method: 'POST', token, body: { to, text: 'yo' } });

  assert.equal((await send(a, '+15550007002')).status, 200);
  assert.equal((await api('/api/block', { method: 'POST', token: b, body: { phone: '+15550007001' } })).status, 200);
  assert.equal((await api('/api/users/+15550007001', { token: b })).body.blocked, true);
  assert.equal((await send(a, '+15550007002')).status, 403);
  assert.equal((await send(b, '+15550007001')).status, 403);
  await api('/api/unblock', { method: 'POST', token: b, body: { phone: '+15550007001' } });
  assert.equal((await send(a, '+15550007002')).status, 200);

  assert.equal((await api('/api/report', { method: 'POST', token: b, body: { phone: '+15550007001', reason: 'spam' } })).status, 200);
  assert.equal((await send(a, '+15550007002')).status, 403);

  assert.equal((await api('/api/account/delete', { method: 'POST', token: a, body: { password: 'nope' } })).status, 401);
  assert.equal((await api('/api/account/delete', { method: 'POST', token: a, body: { password: 'secret9' } })).status, 200);
  assert.equal((await api('/api/me', { token: a })).status, 401);
  assert.equal((await api('/api/users/+15550007001', { token: b })).status, 404);
  assert.deepEqual((await api('/api/chats', { token: b })).body.chats, []);
  // The number is free to sign up again.
  assert.ok(await signup('+15550007001'));
});

test('privacy policy page', async () => {
  const res = await fetch(base + '/privacy');
  assert.equal(res.status, 200);
  assert.match(res.headers.get('content-type'), /text\/html/);
  assert.match(await res.text(), /Delete account/);
});

test('delete account from the web page', async () => {
  const page = await fetch(base + '/delete-account');
  assert.equal(page.status, 200);
  assert.match(await page.text(), /Delete my account/);
  const phone = '+15550008001';
  const { token } = (await api('/api/signup', { method: 'POST', body: { phone, password: 'secret8' } })).body;
  const del = (password) => api('/api/account/delete-by-phone', { method: 'POST', body: { phone, password } });
  assert.equal((await del('wrong12')).status, 401);
  assert.equal((await del('secret8')).status, 200);
  assert.equal((await api('/api/me', { token })).status, 401);
  assert.equal((await del('secret8')).status, 401);
});

test('download page and download links', async () => {
  const home = await fetch(base + '/');
  assert.equal(home.status, 200);
  const html = await home.text();
  for (const label of ['INSTALL WINDOWS', 'INSTALL LINUX (.deb)', 'INSTALL LINUX (.appimage)']) assert.ok(html.includes(label), label);
  assert.equal((await fetch(base + '/icon.png')).headers.get('content-type'), 'image/png');
  const where = async (kind) => (await fetch(base + '/download/' + kind, { redirect: 'manual' })).headers.get('location');
  assert.equal(await where('windows'), 'https://example.test/setup.exe');
  assert.equal(await where('deb'), 'https://example.test/app.deb');
  assert.equal(await where('appimage'), 'https://example.test/app.AppImage');
  // Not in this release: falls back to the releases page.
  assert.match(await where('apk'), /github\.com\/.+\/releases$/);
  assert.equal((await fetch(base + '/download/nope')).status, 404);
  assert.deepEqual(await (await fetch(base + '/api/health')).json(), { name: 'motobaze', ok: true });
});

test('WebSocket rejects a bad token', async () => {
  const ws = new WebSocket(`${base.replace('http', 'ws')}/ws?token=nope`);
  const err = await new Promise((r) => ws.on('error', r));
  assert.match(err.message, /401/);
});
