const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const httpProxy = require('http-proxy');

const root = path.join(__dirname, 'public');
const port = Number(process.env.PORT || 3000);
const upstreamApi = String(
  process.env.UPSTREAM_API || 'https://bestoffer-production.up.railway.app'
).replace(/\/$/, '');
const proxy = httpProxy.createProxyServer({
  target: upstreamApi,
  changeOrigin: true,
  ws: true,
  xfwd: true,
  secure: true
});

proxy.on('proxyReq', (proxyRequest) => {
  // Browser Origin belongs to the backup host. This is a same-origin gateway,
  // so the upstream receives a normal server-to-server request instead.
  proxyRequest.removeHeader('origin');
});

proxy.on('error', (error, _request, response) => {
  console.error('[proxy]', error.message);
  if (!response || response.headersSent) return;
  response.writeHead(502, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store'
  });
  response.end(JSON.stringify({ error: 'UPSTREAM_UNAVAILABLE' }));
});

function isBackendPath(url = '') {
  return /^\/(api|socket\.io)(\/|\?|$)/.test(url);
}

const contentTypes = {
  '.css': 'text/css; charset=utf-8',
  '.gif': 'image/gif',
  '.html': 'text/html; charset=utf-8',
  '.ico': 'image/x-icon',
  '.jpeg': 'image/jpeg',
  '.jpg': 'image/jpeg',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.otf': 'font/otf',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.ttf': 'font/ttf',
  '.wasm': 'application/wasm',
  '.webp': 'image/webp',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2'
};

const noCache = new Set([
  '/',
  '/index.html',
  '/main.dart.js',
  '/flutter_bootstrap.js',
  '/flutter_service_worker.js',
  '/firebase-messaging-sw.js',
  '/manifest.json',
  '/maslaki-release.json',
  '/version.json'
]);

function sendFile(requestPath, response, { headOnly = false } = {}) {
  let relative = decodeURIComponent(requestPath.split('?')[0]);
  if (relative === '/') relative = '/index.html';

  const candidate = path.resolve(root, `.${relative}`);
  const rootPrefix = `${path.resolve(root)}${path.sep}`;
  if (!candidate.startsWith(rootPrefix)) {
    response.writeHead(400);
    response.end('Bad request');
    return;
  }

  let file = candidate;
  try {
    if (!fs.statSync(file).isFile()) file = path.join(root, 'index.html');
  } catch (_) {
    file = path.join(root, 'index.html');
  }

  const extension = path.extname(file).toLowerCase();
  const effectivePath = file.endsWith('index.html') ? '/index.html' : relative;
  const headers = {
    'Content-Type': contentTypes[extension] || 'application/octet-stream',
    'Permissions-Policy': 'camera=(self), microphone=(self), geolocation=(self)',
    'X-Content-Type-Options': 'nosniff'
  };

  if (noCache.has(effectivePath)) {
    headers['Cache-Control'] = 'no-cache, no-store, must-revalidate';
  } else {
    headers['Cache-Control'] = 'public, max-age=31536000, immutable';
  }

  response.writeHead(200, headers);
  if (headOnly) {
    response.end();
    return;
  }
  fs.createReadStream(file).pipe(response);
}

const server = http.createServer((request, response) => {
  if (request.url === '/healthz') {
    response.writeHead(200, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store'
    });
    response.end(JSON.stringify({ ok: true, service: 'maslaki-web-backup' }));
    return;
  }

  if (request.method !== 'GET' && request.method !== 'HEAD') {
    if (isBackendPath(request.url)) {
      proxy.web(request, response);
      return;
    }
    response.writeHead(405, { Allow: 'GET, HEAD' });
    response.end();
    return;
  }

  if (isBackendPath(request.url)) {
    proxy.web(request, response);
    return;
  }

  sendFile(request.url || '/', response, { headOnly: request.method === 'HEAD' });
});

server.on('upgrade', (request, socket, head) => {
  if (!isBackendPath(request.url)) {
    socket.destroy();
    return;
  }
  delete request.headers.origin;
  proxy.ws(request, socket, head);
});

server.listen(port, '0.0.0.0', () => {
  console.log(`Maslaki web backup listening on ${port}`);
});
