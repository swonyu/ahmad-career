import {createServer} from 'node:https';
import {readFileSync, appendFileSync, writeFileSync} from 'node:fs';

const port = Number(process.argv[2]);
const certificate = readFileSync(process.argv[3]);
const key = readFileSync(process.argv[4]);
const logPath = process.argv[5];
if (!Number.isInteger(port) || port < 1024 || port > 65535 || !logPath) {
  throw new Error('Usage: linkedin-status-loopback.mjs <port> <cert.pem> <key.pem> <log.jsonl>');
}
let mode = 'email-blank';
const modes = new Set(['email-blank', 'disabled', 'malformed', 'hang', 'offline']);
const body = request => new Promise((resolve, reject) => {
  const chunks = [];
  request.on('data', chunk => chunks.push(chunk));
  request.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
  request.on('error', reject);
});

const server = createServer({cert: certificate, key}, async (request, response) => {
  const url = new URL(request.url, `https://10.0.2.2:${port}`);
  if (request.method === 'POST' && url.pathname === '/__fixture/reset') {
    writeFileSync(logPath, '');
    mode = 'email-blank';
    response.writeHead(204).end();
    return;
  }
  const record = {
    method: request.method,
    path: url.pathname,
    query: url.search,
    authorization: request.headers.authorization ? 'present' : null,
    cookie: request.headers.cookie ?? null,
    emailQuery: url.searchParams.has('email')
  };
  appendFileSync(logPath, JSON.stringify(record) + '\n');
  if (request.method === 'POST' && url.pathname === '/__fixture/mode') {
    const next = (await body(request)).trim();
    if (!modes.has(next)) { response.writeHead(400).end(); return; }
    mode = next;
    response.writeHead(204).end();
    return;
  }
  if (request.method === 'GET' && url.pathname === '/__fixture/log') {
    response.writeHead(200, {'content-type': 'application/x-ndjson'}).end(readFileSync(logPath));
    return;
  }
  if (request.method !== 'GET' || url.pathname !== '/api/auth/status' || url.search !== '') {
    response.writeHead(404).end();
    return;
  }
  if (mode === 'offline') { request.socket.destroy(); return; }
  if (mode === 'hang') return;
  const linkedin = mode === 'malformed' ? {configured: true} : {configured: mode === 'email-blank', signInSupported: true, connected: false};
  const result = {ok: true, account: mode === 'email-blank' ? {id: 'synthetic-owner', email: ''} : null,
    providers: {linkedin}};
  response.writeHead(200, {'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store'});
  response.end(JSON.stringify(result));
});
server.listen(port, '127.0.0.1');
