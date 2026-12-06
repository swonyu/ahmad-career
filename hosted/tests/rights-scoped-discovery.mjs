import assert from 'node:assert/strict';
import {readFile, readdir} from 'node:fs/promises';
import {after, test} from 'node:test';
import {Miniflare, convertV4MiniflareOptions} from 'miniflare';
import {createDiscoveryHandler} from '../server/discovery.mjs';
import {SERVICE_ORIGIN} from '../server/applications.mjs';

const now = Date.UTC(2026, 11, 6, 12);
const mf = new Miniflare(convertV4MiniflareOptions({modules: true,
  script: 'export default {fetch(){return new Response("offline")}}', compatibilityDate: '2026-05-15', d1Databases: ['DB']}));
after(() => mf.dispose());
const db = await mf.getD1Database('DB');
for (const file of (await readdir(new URL('../drizzle/', import.meta.url))).filter(name => name.endsWith('.sql')).sort()) {
  for (const sql of (await readFile(new URL('../drizzle/' + file, import.meta.url), 'utf8'))
    .split('--> statement-breakpoint').map(part => part.trim()).filter(Boolean)) await db.prepare(sql).run();
}

const row = (id, postedAt, country = 'SA') => ({
  job_id: '00000000-0000-4000-8000-' + String(id).padStart(12, '0'), currentness: 'current', stale: false,
  title: {state: 'known', value: 'Software Engineer'},
  employer_name: {state: 'known', value: 'Fictional Private Employer'},
  description: {state: 'known', value: 'Fictional private description'},
  postings: [{posting_status: 'listed', source_posted_at: postedAt,
    posting_url: {state: 'known', value: 'https://careers.example.org/jobs/' + id},
    location: {state: 'known', value: {country, city: 'Riyadh'}}}]
});
const request = (handler, path, env = {}) => handler(new Request(SERVICE_ORIGIN + path,
  {headers: {'cf-connecting-ip': '192.0.2.42'}}), env);

test('public employer-board catalog and search expose no listings or provider traffic', async () => {
  let upstream = 0;
  const handler = createDiscoveryHandler({clock: () => now, fetchImpl: () => {upstream++; throw Error('unexpected provider call')}});
  const catalog = await request(handler, '/api/discovery/sources');
  const directory = await catalog.json();
  assert.equal(catalog.status, 200);
  assert.deepEqual(directory.defaultSources, []);
  assert.deepEqual(directory.sources, []);
  assert.match(directory.notice, /source display rights/);
  const search = await request(handler, '/api/discovery/search?source=greenhouse:tamara&q=Engineer&cursor=old');
  assert.equal(search.status, 503);
  assert.equal((await search.json()).error.code, 'source_rights_limited');
  assert.equal(upstream, 0);
});

test('unconfigured Headcount is unavailable, not a completed zero-job search', async () => {
  const handler = createDiscoveryHandler({clock: () => now, fetchImpl: () => {throw Error('unexpected provider call')}});
  const response = await request(handler, '/api/discovery/saudi-cv?title=Software+Engineer');
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {ok: true, version: 1, status: 'unconfigured', jobs: [], limited: false});
});

test('configured feed returns only recent Saudi source links without excluded employer content', async () => {
  const seen = [];
  const handler = createDiscoveryHandler({clock: () => now, fetchImpl: async (address, options) => {
    seen.push({url: new URL(address), options});
    return Response.json({data: [row(1, new Date(now - 86_400_000).toISOString()),
      row(2, new Date(now - 31 * 86_400_000).toISOString()),
      row(3, new Date(now - 86_400_000).toISOString(), 'US')], next_cursor: null},
      {headers: {'Cache-Control': 'private, no-store'}});
  }});
  const response = await request(handler, '/api/discovery/saudi-cv?title=Software+Engineer',
    {DB: db, CAREER_HEADCOUNT_API_KEY: 'fictional-fixture-key'});
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Cache-Control'), 'no-store');
  assert.match(response.headers.get('Link'), /odbl\/1-0/);
  const result = await response.json();
  assert.equal(result.status, 'complete');
  assert.equal(result.limited, false);
  assert.equal(result.attribution,
    'Job data: Headcount Labs (https://headcountlabs.com), ODbL 1.0. Job descriptions belong to their employers. Location data © OpenStreetMap contributors and Overture Maps.');
  assert.equal(result.sourceUrl, 'https://headcountlabs.com/');
  assert.equal(result.licenseUrl, 'https://opendatacommons.org/licenses/odbl/1-0/');
  assert.equal(result.jobs.length, 1);
  assert.deepEqual([result.jobs[0].provider, result.jobs[0].sourceId, result.jobs[0].url],
    ['headcount', 'headcount:sa', 'https://careers.example.org/jobs/1']);
  assert.equal(result.jobs[0].company, '');
  assert.equal(result.jobs[0].summary, '');
  assert.equal(result.jobs[0].attribution,
    'Job data: Headcount Labs (https://headcountlabs.com), ODbL 1.0. Job descriptions belong to their employers. Location data © OpenStreetMap contributors and Overture Maps.');
  assert(!JSON.stringify(result).includes('Fictional Private Employer'));
  assert(!JSON.stringify(result).includes('Fictional private description'));
  assert.equal(seen.length, 1);
  assert.equal(seen[0].url.origin + seen[0].url.pathname, 'https://api.headcountlabs.com/v1/jobs');
  assert(!seen[0].url.searchParams.get('fields').includes('employer_name'));
  assert(!seen[0].url.searchParams.has('include'));
  assert.equal(seen[0].options.headers.Authorization, 'Bearer fictional-fixture-key');
});

test('contact-bearing Headcount records and private posting links stay out of the public feed', async () => {
  const recent = new Date(now - 86_400_000).toISOString();
  const emailTitle = row(11, recent);
  emailTitle.title.value = 'Email fictional@example.org about this role';
  const emailLink = row(12, recent);
  emailLink.postings[0].posting_url.value = 'https://careers.example.org/jobs/12?contactEmail=fictional%40example.org';
  const inviteLink = row(13, recent);
  inviteLink.postings[0].posting_url.value = 'https://careers.example.org/invite/13';
  const phoneTitle = row(15, recent);
  phoneTitle.title.value = 'Call +966 50 123 4567 for this role';
  const emailCity = row(16, recent);
  emailCity.postings[0].location.value.city = 'fictional@example.org';
  const encodedContact = row(17, recent);
  encodedContact.postings[0].posting_url.value = 'https://careers.example.org/jobs/%2540fictional';
  const clean = row(14, recent);
  clean.postings[0].posting_url.value = 'https://careers.example.org/jobs/14?jobId=14';
  const handler = createDiscoveryHandler({clock: () => now,
    fetchImpl: async () => Response.json({data: [emailTitle, emailLink, inviteLink, phoneTitle, emailCity, encodedContact, clean], next_cursor: null})});
  const response = await request(handler, '/api/discovery/saudi-cv?title=Software+Engineer',
    {DB: db, CAREER_HEADCOUNT_API_KEY: 'fictional-fixture-key'});
  assert.equal(response.status, 200);
  const result = await response.json();
  assert.deepEqual(result.jobs.map(job => job.url), ['https://careers.example.org/jobs/14?jobId=14']);
  assert(!JSON.stringify(result).includes('fictional@example.org'));
});

test('provider quota pause surfaces a retry state instead of zero jobs', async () => {
  const handler = createDiscoveryHandler({clock: () => now, fetchImpl: async () =>
    Response.json({error: 'fixture quota'}, {status: 429, headers: {'Retry-After': '120'}})});
  const response = await request(handler, '/api/discovery/saudi-cv?title=Analyst',
    {DB: db, CAREER_HEADCOUNT_API_KEY: 'fictional-fixture-key'});
  assert.equal(response.status, 429);
  assert.equal(response.headers.get('Retry-After'), '120');
  assert.equal((await response.json()).error.code, 'headcount_rate_limited');
});
