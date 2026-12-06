// Tiny proxy so the web version of Raef TV can read YouTube pages.
// Browsers block websites from calling youtube.com directly (CORS); this
// forwards requests to YouTube hosts only and adds the CORS headers.
// Usage: /api/yt?url=<encoded https://www.youtube.com/...>
// Browser-forbidden headers (user-agent, cookie, ...) come in as JSON in
// the x-yt-headers header.

const ALLOWED_HOSTS = new Set([
  'www.youtube.com',
  'youtube.com',
  'm.youtube.com',
  'youtubei.googleapis.com',
]);

const ALLOWED_ORIGINS = ['https://mrafsyam.github.io'];

const DEFAULT_HEADERS = {
  'user-agent':
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36',
  'accept-language': 'en-US,en;q=0.9',
  cookie: 'CONSENT=YES+1; SOCS=CAI',
};

const DROP = new Set(['host', 'content-length', 'connection', 'origin', 'referer', 'accept-encoding']);

function corsOrigin(origin) {
  if (!origin) return ALLOWED_ORIGINS[0];
  if (ALLOWED_ORIGINS.includes(origin)) return origin;
  if (/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)) return origin;
  return ALLOWED_ORIGINS[0];
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', corsOrigin(req.headers.origin));
  res.setHeader('Vary', 'Origin');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'content-type, x-yt-headers');
  res.setHeader('Access-Control-Max-Age', '86400');
  if (req.method === 'OPTIONS') return res.status(204).end();
  if (req.method !== 'GET' && req.method !== 'POST') return res.status(405).send('Method not allowed');

  let target;
  try {
    target = new URL(String(req.query.url || ''));
  } catch {
    return res.status(400).send('Missing or bad url');
  }
  if (target.protocol !== 'https:' || !ALLOWED_HOSTS.has(target.hostname)) {
    return res.status(403).send('Host not allowed');
  }

  const headers = { ...DEFAULT_HEADERS };
  try {
    const extra = JSON.parse(req.headers['x-yt-headers'] || '{}');
    for (const [k, v] of Object.entries(extra)) {
      const key = k.toLowerCase();
      if (!DROP.has(key) && typeof v === 'string') headers[key] = v;
    }
  } catch {
    // ignore malformed header bag
  }
  if (req.headers['content-type']) headers['content-type'] = req.headers['content-type'];

  // ?redirect=manual answers with just the upstream status code as text
  // (used to tell Shorts, which answer 200, from videos, which redirect).
  if (req.query.redirect === 'manual') {
    try {
      const r = await fetch(target, { method: 'HEAD', headers, redirect: 'manual' });
      res.setHeader('content-type', 'text/plain');
      res.setHeader('cache-control', 'public, max-age=86400');
      return res.status(200).send(String(r.status));
    } catch {
      return res.status(502).send('Upstream error');
    }
  }

  const init = { method: req.method, headers, redirect: 'follow' };
  if (req.method === 'POST') init.body = await readBody(req);

  try {
    const r = await fetch(target, init);
    const buf = Buffer.from(await r.arrayBuffer());
    res.status(r.status);
    res.setHeader('content-type', r.headers.get('content-type') || 'text/plain');
    res.setHeader('cache-control', 'no-store');
    return res.send(buf);
  } catch (e) {
    return res.status(502).send('Upstream error');
  }
};

// Keep the raw body for POST forwarding.
module.exports.config = { api: { bodyParser: false } };
