import assert from 'node:assert/strict';
import {readFile, readdir, writeFile} from 'node:fs/promises';
import {Miniflare, convertV4MiniflareOptions} from 'miniflare';
import {createDiscoveryHandler} from '../server/discovery.mjs';
import {SERVICE_ORIGIN} from '../server/applications.mjs';

const output = process.argv[2];
assert(output, 'Pass an output file for the offline worker payload');
const now = Date.now();
const mf = new Miniflare(convertV4MiniflareOptions({modules: true,
  script: 'export default {fetch(){return new Response("offline")}}', compatibilityDate: '2026-05-15', d1Databases: ['DB']}));
try {
  const db = await mf.getD1Database('DB');
  for (const file of (await readdir(new URL('../drizzle/', import.meta.url))).filter(name => name.endsWith('.sql')).sort()) {
    for (const sql of (await readFile(new URL('../drizzle/' + file, import.meta.url), 'utf8'))
      .split('--> statement-breakpoint').map(part => part.trim()).filter(Boolean)) await db.prepare(sql).run();
  }
  const row = (id, title) => ({job_id: '00000000-0000-4000-8000-' + String(id).padStart(12, '0'),
    currentness: 'current', stale: false, title: {state: 'known', value: title},
    employer_name: {state: 'known', value: 'Fictional Private Employer'},
    description: {state: 'known', value: 'Fictional private description'},
    postings: [{posting_status: 'listed', source_posted_at: new Date(now - 86_400_000).toISOString(),
      posting_url: {state: 'known', value: 'https://careers.example.org/jobs/' + id},
      location: {state: 'known', value: {country: 'SA', city: 'Riyadh'}}}]});
  const handler = createDiscoveryHandler({clock: () => now, fetchImpl: async () => Response.json({data: [
    row(1, 'Healthcare Supply Chain Manager'), row(2, 'Logistics Analyst')], next_cursor: null})});
  const response = await handler(new Request(SERVICE_ORIGIN + '/api/discovery/saudi-cv?title=Healthcare+Supply+Chain+Manager'),
    {DB: db, CAREER_HEADCOUNT_API_KEY: 'fictional-offline-key'});
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.jobs.length, 2);
  assert(payload.jobs.every(job => job.company === '' && job.summary === '' && job.attribution === payload.attribution));
  assert(!JSON.stringify(payload).includes('Fictional Private Employer'));
  await writeFile(output + '.complete.json', JSON.stringify(payload));
  const emptyHandler = createDiscoveryHandler({clock: () => now,
    fetchImpl: async () => Response.json({data: [], next_cursor: null})});
  const empty = await emptyHandler(new Request(SERVICE_ORIGIN + '/api/discovery/saudi-cv?title=No+Fixture'),
    {DB: db, CAREER_HEADCOUNT_API_KEY: 'fictional-offline-key'});
  assert.equal(empty.status, 200);
  assert.equal((await empty.clone().json()).status, 'complete');
  await writeFile(output + '.empty.json', await empty.text());
  const unconfigured = await handler(new Request(SERVICE_ORIGIN + '/api/discovery/saudi-cv?title=No+Fixture'), {DB: db});
  assert.equal(unconfigured.status, 200);
  assert.equal((await unconfigured.clone().json()).status, 'unconfigured');
  await writeFile(output + '.unconfigured.json', await unconfigured.text());
  console.log('PASS offline worker emitted redacted, checked-zero and unconfigured native CV payloads');
} finally { await mf.dispose(); }
