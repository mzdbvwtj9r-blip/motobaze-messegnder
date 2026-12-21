// Motobaze server: sign up / log in with a phone number and password,
// then send and receive one-to-one messages in real time.
//
// HTTP API (JSON):
//   POST /api/signup            { phone, password }  -> { token, user }
//   POST /api/login             { phone, password }  -> { token, user }
//   POST /api/logout                                 -> { ok }
//   GET  /api/me                                     -> { user }
//   GET  /api/users/:phone                           -> { user }   (does this number use Motobaze?)
//   GET  /api/chats                                  -> { chats: [...] }
//   GET  /api/messages/:phone?before=<id>            -> { messages: [...] }  (oldest first)
//   POST /api/messages          { to, text }         -> { message }
//   POST /api/block             { phone }            -> { ok }     (they can no longer message you)
//   POST /api/unblock           { phone }            -> { ok }
//   POST /api/report            { phone, reason }    -> { ok }     (also blocks them)
//   POST /api/account/delete    { password }         -> { ok }     (deletes the account and its messages)
//   POST /api/account/delete-by-phone { phone, password } -> { ok } (same, without logging in: for the web page)
//   GET  /api/health                                 -> { name, ok }
// Web pages: / (download page), /privacy (privacy policy), /delete-account (delete an account in a browser)
// Downloads: /download/windows, /download/deb, /download/appimage, /download/apk
//            redirect to that file in the newest GitHub release.
// WebSocket: /ws?token=<token>  -> server pushes { type: "message", message }
//
// Every /api route except signup/login needs "Authorization: Bearer <token>".

import http from 'node:http';
import { mkdirSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import crypto from 'node:crypto';
import { promisify } from 'node:util';
import { DatabaseSync } from 'node:sqlite';
import { WebSocketServer } from 'ws';

const scrypt = promisify(crypto.scrypt);

export function normalizePhone(raw) {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  const plus = trimmed.startsWith('+') ? '+' : '';
  const digits = trimmed.replace(/[\s\-().]/g, '').replace(/^\+/, '');
  if (!/^[0-9]{6,15}$/.test(digits)) return null;
  return plus + digits;
}

async function hashPassword(password) {
  const salt = crypto.randomBytes(16);
  const key = await scrypt(password, salt, 64);
  return `${salt.toString('hex')}:${key.toString('hex')}`;
}

async function checkPassword(password, stored) {
  const [saltHex, keyHex] = stored.split(':');
  const key = await scrypt(password, Buffer.from(saltHex, 'hex'), 64);
  return crypto.timingSafeEqual(key, Buffer.from(keyHex, 'hex'));
}

const sha256 = (s) => crypto.createHash('sha256').update(s).digest('hex');

const PUBLIC_DIR = resolve(dirname(fileURLToPath(import.meta.url)), 'public');
const STATIC_FILES = {
  '/': ['index.html', 'text/html; charset=utf-8'],
  '/icon.png': ['icon.png', 'image/png'],
};

// Which release file each download link points to.
const DOWNLOADS = {
  windows: /windows-setup\.exe$/i,
  deb: /_amd64\.deb$/i,
  appimage: /\.AppImage$/,
  apk: /android\.apk$/i,
};
const GITHUB_REPO = process.env.GITHUB_REPO || 'mzdbvwtj9r-blip/motobaze-messegnder';
const RELEASES_PAGE = `https://github.com/${GITHUB_REPO}/releases`;

async function fetchLatestReleaseAssets() {
  const res = await fetch(`https://api.github.com/repos/${GITHUB_REPO}/releases/latest`, {
    headers: { 'User-Agent': 'motobaze-server', Accept: 'application/vnd.github+json' },
  });
  if (!res.ok) throw new Error(`GitHub answered ${res.status}`);
  const release = await res.json();
  return release.assets.map((a) => ({ name: a.name, url: a.browser_download_url }));
}

// Public privacy policy, linked from the App Store and Google Play listings.
const PRIVACY_PAGE = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Motobaze privacy policy</title>
<style>body{font:16px/1.6 system-ui,sans-serif;max-width:680px;margin:40px auto;padding:0 20px;color:#1a1a1a}
h1{font-size:28px}h2{font-size:19px;margin-top:28px}</style></head><body>
<h1>Motobaze privacy policy</h1>
<p>Last updated: December 2026</p>
<p>Motobaze is a messenger. This page explains what it stores and why.</p>
<h2>What we store</h2>
<ul>
<li><b>Your phone number</b>, which is your username. We do not send you text messages and do not check the number.</li>
<li><b>Your password</b>, stored only as a one-way hash (scrypt). Nobody, including us, can read it.</li>
<li><b>Your messages</b>: the text, who sent it, who received it, and when.</li>
<li><b>People you block</b>, and <b>reports</b> you send about other users, including the reason you give.</li>
<li>A login token for each device you are signed in on.</li>
</ul>
<p>We do not collect your contacts, location, photos, advertising ID or any tracking data. There are no ads and no analytics, and we never sell or share your data.</p>
<h2>How it is protected</h2>
<p>Everything travels between the app and our server over encrypted HTTPS. Messages are <b>not end-to-end encrypted</b>: they are stored on our server so they can be delivered to the other person, and the people who run the server could technically read them.</p>
<h2>Where it is stored</h2>
<p>On our server, hosted by Railway (railway.com).</p>
<h2>How long we keep it</h2>
<p>Until you delete your account. Reports are kept so we can deal with abuse.</p>
<h2>Deleting your account</h2>
<p>In the app, open the account menu and choose <b>Delete account</b>. Your account, your messages (sent and received) and your login tokens are deleted from the server right away and cannot be recovered.</p>
<h2>Children</h2>
<p>Motobaze is not meant for children under 13.</p>
<h2>Contact</h2>
<p>Questions or requests: open an issue at <a href="https://github.com/mzdbvwtj9r-blip/motobaze-messegnder/issues">github.com/mzdbvwtj9r-blip/motobaze-messegnder/issues</a>.</p>
</body></html>`;

// Delete an account from a browser (Google Play requires a web link for this).
const DELETE_PAGE = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Delete your Motobaze account</title>
<style>body{font:16px/1.6 system-ui,sans-serif;max-width:460px;margin:40px auto;padding:0 20px;color:#1a1a1a}
label{display:block;margin-top:14px;font-weight:600}input{width:100%;box-sizing:border-box;padding:10px;font:inherit;border:1px solid #888;border-radius:8px;margin-top:4px}
button{margin-top:20px;width:100%;padding:12px;font:inherit;font-weight:600;color:#fff;background:#b3261e;border:0;border-radius:24px;cursor:pointer}
button:disabled{opacity:.6}#msg{margin-top:16px}.err{color:#b3261e}.ok{color:#1b7f3b}</style></head><body>
<h1>Delete your Motobaze account</h1>
<p>This permanently deletes your account, every message you sent or received, and your login on all devices. It can't be undone.</p>
<p>You can also do this in the app: account menu &gt; <b>Delete account</b>.</p>
<form id="f">
<label for="phone">Phone number</label><input id="phone" type="tel" autocomplete="tel" required>
<label for="password">Password</label><input id="password" type="password" autocomplete="current-password" required>
<button id="go">Delete my account</button>
</form>
<p id="msg" role="status"></p>
<script>
document.getElementById('f').addEventListener('submit', async (e) => {
  e.preventDefault();
  const msg = document.getElementById('msg'), go = document.getElementById('go');
  if (!confirm('Delete this account and all its messages for good?')) return;
  go.disabled = true; msg.className = ''; msg.textContent = 'Deleting...';
  try {
    const r = await fetch('/api/account/delete-by-phone', { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ phone: document.getElementById('phone').value, password: document.getElementById('password').value }) });
    const j = await r.json();
    if (r.ok) { msg.className = 'ok'; msg.textContent = 'Your account and messages are deleted.'; e.target.reset(); }
    else { msg.className = 'err'; msg.textContent = j.error || 'Something went wrong'; }
  } catch { msg.className = 'err'; msg.textContent = "Can't reach the server. Try again."; }
  go.disabled = false;
});
</script>
</body></html>`;

export function createServer({ dbPath = ':memory:', fetchRelease = fetchLatestReleaseAssets } = {}) {
  const db = new DatabaseSync(dbPath);
  db.exec(`
    PRAGMA journal_mode = WAL;
    PRAGMA foreign_keys = ON;
    CREATE TABLE IF NOT EXISTS users (
      id INTEGER PRIMARY KEY,
      phone TEXT NOT NULL UNIQUE,
      password_hash TEXT NOT NULL,
      created_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS sessions (
      token_hash TEXT PRIMARY KEY,
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      created_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS messages (
      id INTEGER PRIMARY KEY,
      sender_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      recipient_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      text TEXT NOT NULL,
      created_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS blocks (
      blocker_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      blocked_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      PRIMARY KEY (blocker_id, blocked_id)
    );
    CREATE TABLE IF NOT EXISTS reports (
      id INTEGER PRIMARY KEY,
      reporter_phone TEXT NOT NULL,
      reported_phone TEXT NOT NULL,
      reason TEXT NOT NULL,
      created_at INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS messages_pair ON messages(sender_id, recipient_id, id);
    CREATE INDEX IF NOT EXISTS messages_recipient ON messages(recipient_id, id);
  `);

  const q = {
    userByPhone: db.prepare('SELECT * FROM users WHERE phone = ?'),
    userById: db.prepare('SELECT * FROM users WHERE id = ?'),
    insertUser: db.prepare('INSERT INTO users (phone, password_hash, created_at) VALUES (?, ?, ?)'),
    insertSession: db.prepare('INSERT INTO sessions (token_hash, user_id, created_at) VALUES (?, ?, ?)'),
    sessionUser: db.prepare(
      'SELECT u.* FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.token_hash = ?'),
    deleteSession: db.prepare('DELETE FROM sessions WHERE token_hash = ?'),
    deleteUser: db.prepare('DELETE FROM users WHERE id = ?'),
    block: db.prepare('INSERT OR IGNORE INTO blocks (blocker_id, blocked_id) VALUES (?, ?)'),
    unblock: db.prepare('DELETE FROM blocks WHERE blocker_id = ? AND blocked_id = ?'),
    isBlocked: db.prepare('SELECT 1 FROM blocks WHERE blocker_id = ? AND blocked_id = ?'),
    insertReport: db.prepare(
      'INSERT INTO reports (reporter_phone, reported_phone, reason, created_at) VALUES (?, ?, ?, ?)'),
    insertMessage: db.prepare(
      'INSERT INTO messages (sender_id, recipient_id, text, created_at) VALUES (?, ?, ?, ?)'),
    messagesBetween: db.prepare(`
      SELECT m.id, m.text, m.created_at, s.phone AS sender, r.phone AS recipient
      FROM messages m JOIN users s ON s.id = m.sender_id JOIN users r ON r.id = m.recipient_id
      WHERE ((m.sender_id = :a AND m.recipient_id = :b) OR (m.sender_id = :b AND m.recipient_id = :a))
        AND m.id < :before
      ORDER BY m.id DESC LIMIT 50`),
    chats: db.prepare(`
      SELECT u.phone AS phone, m.id, m.text, m.created_at, s.phone AS sender
      FROM (
        SELECT CASE WHEN sender_id = :me THEN recipient_id ELSE sender_id END AS other,
               MAX(id) AS last_id
        FROM messages WHERE sender_id = :me OR recipient_id = :me
        GROUP BY other
      ) c
      JOIN messages m ON m.id = c.last_id
      JOIN users u ON u.id = c.other
      JOIN users s ON s.id = m.sender_id
      ORDER BY m.id DESC`),
  };

  const publicUser = (u) => ({ phone: u.phone, createdAt: u.created_at });
  const publicMessage = (m) => ({
    id: Number(m.id), from: m.sender, to: m.recipient, text: m.text, createdAt: m.created_at,
  });

  function newSession(userId) {
    const token = crypto.randomBytes(32).toString('base64url');
    q.insertSession.run(sha256(token), userId, Date.now());
    return token;
  }

  function userFromToken(token) {
    if (!token) return null;
    return q.sessionUser.get(sha256(token)) ?? null;
  }

  // Slow down password guessing: at most 10 failed logins per number per 15 minutes.
  const failures = new Map();
  const FAIL_WINDOW = 15 * 60 * 1000;
  const tooManyFailures = (phone) => {
    const f = failures.get(phone);
    if (!f || Date.now() - f.first > FAIL_WINDOW) return false;
    return f.count >= 10;
  };
  const recordFailure = (phone) => {
    const f = failures.get(phone);
    if (!f || Date.now() - f.first > FAIL_WINDOW) failures.set(phone, { first: Date.now(), count: 1 });
    else f.count++;
  };

  // Live WebSocket connections, by user id.
  const sockets = new Map();
  function push(userId, payload) {
    const set = sockets.get(userId);
    if (!set) return;
    const data = JSON.stringify(payload);
    for (const ws of set) if (ws.readyState === ws.OPEN) ws.send(data);
  }

  class HttpError extends Error {
    constructor(status, message) { super(message); this.status = status; }
  }

  async function readJson(req) {
    let body = '';
    for await (const chunk of req) {
      body += chunk;
      if (body.length > 64 * 1024) throw new HttpError(413, 'Request too large');
    }
    if (!body) return {};
    try { return JSON.parse(body); } catch { throw new HttpError(400, 'Invalid JSON'); }
  }

  function requireUser(req) {
    const m = /^Bearer (.+)$/.exec(req.headers.authorization ?? '');
    const user = userFromToken(m?.[1]);
    if (!user) throw new HttpError(401, 'Please log in again');
    return { user, token: m[1] };
  }

  function readCredentials(body) {
    const phone = normalizePhone(body.phone);
    if (!phone) throw new HttpError(400, 'Enter a valid phone number (6 to 15 digits)');
    const password = body.password;
    if (typeof password !== 'string' || password.length < 6)
      throw new HttpError(400, 'Password must be at least 6 characters');
    if (password.length > 200) throw new HttpError(400, 'Password is too long');
    return { phone, password };
  }

  async function route(req, url) {
    const path = url.pathname;
    const method = req.method;

    if (method === 'GET' && path === '/api/health') return { name: 'motobaze', ok: true };

    if (method === 'POST' && path === '/api/signup') {
      const { phone, password } = readCredentials(await readJson(req));
      if (q.userByPhone.get(phone)) throw new HttpError(409, 'This phone number already has an account');
      const hash = await hashPassword(password);
      try {
        q.insertUser.run(phone, hash, Date.now());
      } catch {
        throw new HttpError(409, 'This phone number already has an account');
      }
      const user = q.userByPhone.get(phone);
      return { token: newSession(user.id), user: publicUser(user) };
    }

    if (method === 'POST' && path === '/api/account/delete-by-phone') {
      const { phone, password } = readCredentials(await readJson(req));
      if (tooManyFailures(phone)) throw new HttpError(429, 'Too many attempts. Try again in 15 minutes');
      const target = q.userByPhone.get(phone);
      if (!target || !(await checkPassword(password, target.password_hash))) {
        recordFailure(phone);
        throw new HttpError(401, 'Wrong phone number or password');
      }
      failures.delete(phone);
      deleteAccount(target);
      return { ok: true };
    }

    if (method === 'POST' && path === '/api/login') {
      const { phone, password } = readCredentials(await readJson(req));
      if (tooManyFailures(phone)) throw new HttpError(429, 'Too many attempts. Try again in 15 minutes');
      const user = q.userByPhone.get(phone);
      if (!user || !(await checkPassword(password, user.password_hash))) {
        recordFailure(phone);
        throw new HttpError(401, 'Wrong phone number or password');
      }
      failures.delete(phone);
      return { token: newSession(user.id), user: publicUser(user) };
    }

    if (!path.startsWith('/api/')) throw new HttpError(404, 'Not found');
    const { user, token } = requireUser(req);

    if (method === 'POST' && path === '/api/logout') {
      q.deleteSession.run(sha256(token));
      return { ok: true };
    }

    if (method === 'GET' && path === '/api/me') return { user: publicUser(user) };

    let m;
    if (method === 'GET' && (m = /^\/api\/users\/([^/]+)$/.exec(path))) {
      const other = findUser(decodeURIComponent(m[1]));
      return { user: publicUser(other), blocked: !!q.isBlocked.get(user.id, other.id) };
    }

    if (method === 'GET' && path === '/api/chats') {
      const chats = q.chats.all({ me: user.id }).map((c) => ({
        phone: c.phone,
        lastMessage: { id: Number(c.id), text: c.text, createdAt: c.created_at, from: c.sender },
      }));
      return { chats };
    }

    if (method === 'GET' && (m = /^\/api\/messages\/([^/]+)$/.exec(path))) {
      const other = findUser(decodeURIComponent(m[1]));
      const before = Number(url.searchParams.get('before')) || Number.MAX_SAFE_INTEGER;
      const rows = q.messagesBetween.all({ a: user.id, b: other.id, before });
      return { messages: rows.reverse().map(publicMessage) };
    }

    if (method === 'POST' && path === '/api/messages') {
      const body = await readJson(req);
      const other = findUser(body.to);
      if (q.isBlocked.get(user.id, other.id)) throw new HttpError(403, 'You blocked this person. Unblock them to send messages');
      if (q.isBlocked.get(other.id, user.id)) throw new HttpError(403, 'This person isn\'t accepting your messages');
      const text = typeof body.text === 'string' ? body.text.trim() : '';
      if (!text) throw new HttpError(400, 'Message is empty');
      if (text.length > 4000) throw new HttpError(400, 'Message is too long (4000 characters max)');
      const now = Date.now();
      const { lastInsertRowid } = q.insertMessage.run(user.id, other.id, text, now);
      const message = { id: Number(lastInsertRowid), from: user.phone, to: other.phone, text, createdAt: now };
      push(other.id, { type: 'message', message });
      if (other.id !== user.id) push(user.id, { type: 'message', message });
      return { message };
    }

    if (method === 'POST' && (path === '/api/block' || path === '/api/unblock' || path === '/api/report')) {
      const body = await readJson(req);
      const other = findUser(body.phone);
      if (path === '/api/unblock') {
        q.unblock.run(user.id, other.id);
      } else {
        if (other.id === user.id) throw new HttpError(400, 'You can\'t block yourself');
        q.block.run(user.id, other.id);
      }
      if (path === '/api/report') {
        const reason = typeof body.reason === 'string' ? body.reason.trim().slice(0, 1000) : '';
        q.insertReport.run(user.phone, other.phone, reason || '(no reason given)', Date.now());
        console.log(`REPORT: ${user.phone} reported ${other.phone}: ${reason || '(no reason given)'}`);
      }
      return { ok: true };
    }

    if (method === 'POST' && path === '/api/account/delete') {
      const body = await readJson(req);
      if (typeof body.password !== 'string' || !(await checkPassword(body.password, user.password_hash)))
        throw new HttpError(401, 'Wrong password');
      deleteAccount(user);
      return { ok: true };
    }

    throw new HttpError(404, 'Not found');
  }

  function deleteAccount(user) {
    q.deleteUser.run(user.id);
    for (const ws of sockets.get(user.id) ?? []) ws.close();
    sockets.delete(user.id);
  }

  function findUser(rawPhone) {
    const other = q.userByPhone.get(normalizePhone(rawPhone) ?? '');
    if (!other) throw new HttpError(404, 'Nobody with this phone number uses Motobaze yet');
    return other;
  }

  // Ask GitHub for the newest release at most every 5 minutes (it allows 60 requests an hour).
  let releaseCache = { at: 0, assets: null };
  async function downloadUrl(kind) {
    if (Date.now() - releaseCache.at > 5 * 60 * 1000 || !releaseCache.assets) {
      try {
        releaseCache = { at: Date.now(), assets: await fetchRelease() };
      } catch (err) {
        console.error('Could not read the latest release:', err.message);
        releaseCache = { at: Date.now() - 4 * 60 * 1000, assets: releaseCache.assets }; // retry in a minute
      }
    }
    return releaseCache.assets?.find((a) => DOWNLOADS[kind].test(a.name))?.url ?? RELEASES_PAGE;
  }

  const server = http.createServer(async (req, res) => {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    if (req.method === 'OPTIONS') { res.writeHead(204).end(); return; }
    try {
      const url = new URL(req.url, 'http://localhost');
      if (req.method === 'GET' || req.method === 'HEAD') {
        const page = { '/privacy': PRIVACY_PAGE, '/delete-account': DELETE_PAGE }[url.pathname];
        if (page) {
          res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }).end(page);
          return;
        }
        const file = STATIC_FILES[url.pathname];
        if (file) {
          res.writeHead(200, { 'Content-Type': file[1], 'Cache-Control': 'public, max-age=300' })
            .end(readFileSync(resolve(PUBLIC_DIR, file[0])));
          return;
        }
        const dl = /^\/download\/([a-z]+)$/.exec(url.pathname);
        if (dl && DOWNLOADS[dl[1]]) {
          res.writeHead(302, { Location: await downloadUrl(dl[1]), 'Cache-Control': 'no-store' }).end();
          return;
        }
      }
      const result = await route(req, url);
      res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(result));
    } catch (err) {
      const status = err instanceof HttpError ? err.status : 500;
      if (status === 500) console.error(err);
      const error = status === 500 ? 'Something went wrong on the server' : err.message;
      res.writeHead(status, { 'Content-Type': 'application/json' }).end(JSON.stringify({ error }));
    }
  });

  const wss = new WebSocketServer({ noServer: true });
  server.on('upgrade', (req, socket, head) => {
    const url = new URL(req.url, 'http://localhost');
    const user = url.pathname === '/ws' ? userFromToken(url.searchParams.get('token')) : null;
    if (!user) {
      socket.write('HTTP/1.1 401 Unauthorized\r\n\r\n');
      socket.destroy();
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => {
      if (!sockets.has(user.id)) sockets.set(user.id, new Set());
      sockets.get(user.id).add(ws);
      ws.isAlive = true;
      ws.on('pong', () => { ws.isAlive = true; });
      ws.on('close', () => {
        const set = sockets.get(user.id);
        set?.delete(ws);
        if (set?.size === 0) sockets.delete(user.id);
      });
      ws.send(JSON.stringify({ type: 'hello', user: publicUser(user) }));
    });
  });

  // Drop dead connections (phones that lost signal without closing the socket).
  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (!ws.isAlive) { ws.terminate(); continue; }
      ws.isAlive = false;
      ws.ping();
    }
  }, 30_000);
  server.on('close', () => { clearInterval(heartbeat); db.close(); });
  server.closeAll = () => { for (const ws of wss.clients) ws.terminate(); server.close(); };

  return server;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const port = Number(process.env.PORT) || 8080;
  const dbPath = process.env.DB_PATH || 'motobaze.db';
  mkdirSync(dirname(resolve(dbPath)), { recursive: true });
  const server = createServer({ dbPath });
  server.listen(port, () => {
    console.log(`Motobaze server listening on port ${port} (database: ${dbPath})`);
  });
  // Hosts stop the old copy with SIGTERM when deploying a new one: close the database cleanly.
  const stop = (signal) => {
    console.log(`${signal} received, shutting down`);
    server.closeAll();
    setTimeout(() => process.exit(0), 3000).unref();
  };
  process.once('SIGTERM', stop);
  process.once('SIGINT', stop);
}
