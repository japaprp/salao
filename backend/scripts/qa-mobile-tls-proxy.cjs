const fs = require('node:fs');
const http = require('node:http');
const https = require('node:https');

// Deliberately no external host, forwarded credentials config or public binding.
if (process.env.LU_QA_DISPOSABLE !== 'true' || process.argv.length !== 4) {
  throw new Error('Use only the isolated mobile QA TLS fixture.');
}
https.createServer({
  key: fs.readFileSync(process.argv[2]),
  cert: fs.readFileSync(process.argv[3]),
  minVersion: 'TLSv1.2',
}, (request, response) => {
  if (!request.url?.startsWith('/api/')) {
    response.writeHead(404).end();
    return;
  }
  const upstream = http.request({
    hostname: '127.0.0.1',
    port: 3100,
    path: request.url,
    method: request.method,
    headers: { ...request.headers, 'x-forwarded-proto': 'https' },
    timeout: 10000,
  }, upstreamResponse => {
    response.writeHead(upstreamResponse.statusCode || 502, upstreamResponse.headers);
    upstreamResponse.pipe(response);
  });
  upstream.on('timeout', () => upstream.destroy());
  upstream.on('error', () => {
    if (!response.headersSent) {
      response.writeHead(502).end();
    } else {
      response.destroy();
    }
  });
  request.pipe(upstream);
}).listen(3443, '127.0.0.1');
