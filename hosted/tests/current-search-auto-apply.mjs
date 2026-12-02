import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';

const project = fileURLToPath(new URL('../', import.meta.url));
const require = createRequire(path.join(project, 'package.json'));
const ts = require('typescript');
function execute(file, loader = require) {
  const source = fs.readFileSync(path.join(project, file), 'utf8');
  const code = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS,
    target: ts.ScriptTarget.ES2022, esModuleInterop: true } }).outputText;
  const context = { exports: {}, require: loader, Date, Error, URL, URLSearchParams, Map, Set };
  vm.runInNewContext(code, context, { filename: file });
  return context.exports;
}
const { APIError } = execute('app/components/api.ts');
const historical = execute('app/phone/historical-text.ts');
const transport = execute('app/phone/read-transport.ts', name => name === '../components/api' ? { APIError } : name === './historical-text' ? historical : require(name));
const model = execute('app/phone/model.ts', name => name === './historical-text' ? historical : name === './read-transport' ? transport : require(name));
const auto = execute('app/phone/current-search-auto-apply.ts', name => name === './model' ? model : require(name));
const catalog = JSON.parse(fs.readFileSync(path.join(project, 'app/i18n/messages.ar.json'), 'utf8'));
const i18n = execute('app/i18n/core.ts', name => name === './messages.ar.json' ? catalog : require(name));
const stamp = '2026-12-02T12:00:00.000Z';
const source = { id: 'lever:global:synthetic', name: 'Synthetic board', provider: 'lever',
  boardUrl: 'https://jobs.lever.co/synthetic', status: 'fresh', checkedAt: stamp,
  availableCount: 47, matchedCount: 47, limited: false, error: null };
const filters = { query: 'Software', location: 'Riyadh', remoteOnly: false, sources: [source.boardUrl] };
const job = index => ({ id: `synthetic-${index}`, title: `Synthetic role ${index}`, company: 'Synthetic employer',
  url: `https://jobs.lever.co/synthetic/${index}`, location: 'Riyadh', country: 'SA', remote: false,
  summary: 'Test only', checkedAt: stamp, stale: false, sourceName: source.name, autoApplySupported: true });
const page = (jobs, cursor, total = 47) => ({ ok: true, version: 1, generatedAt: stamp, status: 'complete',
  jobs, sources: [{ ...source, matchedCount: total }], nextCursor: cursor, totalMatches: total, limited: false, notice: 'Synthetic search' });
const emptyWorkspace = () => ({ jobs: [], recoverablePlans: [], attempts: [] });

test('freezes every cursor page before splitting 47 eligible jobs into 20/20/7 exact reviews', async () => {
  const calls = [], first = page(Array.from({ length: 20 }, (_, i) => job(i)), 'page-2');
  const frozen = await auto.freezeCurrentSearch(first, filters, async cursor => {
    calls.push(cursor);
    return cursor === 'page-2' ? page(Array.from({ length: 20 }, (_, i) => job(i + 20)), 'page-3')
      : page(Array.from({ length: 7 }, (_, i) => job(i + 40)), null);
  });
  assert.deepEqual(calls, ['page-2', 'page-3']);
  assert.equal(frozen.jobs.length, 47);
  const selection = auto.selectCurrentSearchJobs(frozen, [], emptyWorkspace());
  assert.equal(selection.eligible.length, 47);
  assert.equal(selection.dispositions.length, 47);
  assert.deepEqual(Array.from(auto.currentSearchChunks(selection.eligible), chunk => chunk.length), [20, 20, 7]);
  const capacity = auto.currentSearchCapacity(selection.eligible, emptyWorkspace());
  assert.equal(capacity.enough, true);
  assert.equal(capacity.requiredPlans, 3);
  const saves = [], reviews = [], prepared = await auto.prepareCurrentSearchChunks(selection.eligible, {
    assertCurrent() {},
    async saveJob(candidate) { saves.push(candidate.id); return { ...candidate, country: 'SA', remoteId: `remote-${candidate.id}` }; },
    async prepareChunk(chunk) {
      assert.equal(saves.length, 47, 'every candidate is resolved before the first plan');
      reviews.push(chunk.map(item => item.remoteId));
      return { id: `review-${reviews.length}`, items: chunk };
    },
  });
  assert.deepEqual(reviews.map(chunk => chunk.length), [20, 20, 7]);
  assert.equal(prepared.plans.length, 3);
});

test('checks all pages when no employer is configured and never prepares a result', async () => {
  let fetched = 0;
  const unsupported = index => ({ ...job(index), autoApplySupported: undefined });
  const frozen = await auto.freezeCurrentSearch(page([unsupported(0)], 'second', 2), filters, async () => {
    fetched++;
    return page([unsupported(1)], null, 2);
  });
  const selected = auto.selectCurrentSearchJobs(frozen, [], emptyWorkspace());
  assert.equal(fetched, 1);
  assert.equal(selected.eligible.length, 0);
  assert.equal(selected.unavailable, 2);
  assert.deepEqual(Array.from(selected.dispositions, item => item.kind), ['unavailable', 'unavailable']);
});

test('changed cursor snapshot aborts before a review can be prepared', async () => {
  const first = page([job(0)], 'second', 2);
  await assert.rejects(auto.freezeCurrentSearch(first, filters, async () =>
    ({ ...page([job(1)], null, 2), sources: [{ ...source, checkedAt: '2026-12-02T12:01:00.000Z', matchedCount: 2 }] })), /changed/);
});

test('a previously loaded duplicate is counted from the completed search total', async () => {
  const frozen = await auto.freezeCurrentSearch(page([job(0), job(1)], null, 3), filters,
    async () => assert.fail('The current cursor is exhausted'));
  assert.equal(frozen.jobs.length, 2);
  assert.equal(frozen.duplicateResults, 1);
});

test('dispositions separate stale, manual, uncertain, active and expired reviews', () => {
  const jobs = [job(0), { ...job(1), stale: true, autoApplySupported: false },
    { ...job(2), autoApplySupported: false }, job(3), job(4), job(5)];
  const frozen = { filters, generatedAt: stamp, status: 'partial', limited: false, totalMatches: 6,
    sources: [source], jobs, duplicateResults: 0 };
  const workspace = { ...emptyWorkspace(), recoverablePlans: [
    { id: 'active', stopped: false, expiresAt: '2026-12-03T00:00:00.000Z' },
    { id: 'expired', stopped: false, expiresAt: '2026-12-01T00:00:00.000Z' },
  ], attempts: [
    { url: job(3).url, state: 'uncertain', planId: 'active' },
    { url: job(4).url, state: 'ready', planId: 'active' },
    { url: job(5).url, state: 'ready', planId: 'expired' },
  ] };
  const selected = auto.selectCurrentSearchJobs(frozen, [], workspace, Date.parse(stamp));
  assert.deepEqual(Array.from(selected.dispositions, item => item.kind),
    ['eligible', 'stale', 'unavailable', 'uncertain', 'tracked', 'expired']);
  assert.equal(selected.eligible.length, 2);
  assert.equal(selected.uncertain, 1);
  assert.equal(selected.expiredReviews, 1);
});

test('capacity blocks the whole eligible set instead of silently taking the first twenty', () => {
  const eligible = Array.from({ length: 47 }, (_, i) => job(i));
  const workspace = { ...emptyWorkspace(), jobs: Array.from({ length: 180 }, (_, i) => ({ url: job(i + 100).url })),
    recoverablePlans: Array.from({ length: 98 }, (_, i) => ({ id: String(i) })),
    attempts: Array.from({ length: 480 }, (_, i) => ({ id: String(i) })) };
  const capacity = auto.currentSearchCapacity(eligible, workspace);
  assert.equal(capacity.enough, false);
  assert.equal(capacity.requiredJobs, 47);
  assert.equal(capacity.availableJobs, 20);
  assert.equal(capacity.requiredPlans, 3);
  assert.equal(capacity.availablePlans, 2);
  assert.equal(capacity.requiredAttempts, 47);
  assert.equal(capacity.availableAttempts, 20);
});

const phoneSource = fs.readFileSync(path.join(project, 'app/phone/PhoneApp.tsx'), 'utf8');
const phoneTree = ts.createSourceFile('PhoneApp.tsx', phoneSource, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
const phoneComponent = phoneTree.statements.find(node => ts.isFunctionDeclaration(node) && node.name?.text === 'PhoneApp');
assert(phoneComponent?.body);
let autoPanel;
function findAutoPanel(node) {
  if (ts.isJsxExpression(node) && node.expression?.getText(phoneTree).startsWith('autoSearch && autoSearch.scope === snapshot?.scope')) autoPanel = node.expression;
  ts.forEachChild(node, findAutoPanel);
}
findAutoPanel(phoneTree);
assert(autoPanel, 'The production current-search review must be visible on Apply');
const panelCode = ts.transpileModule(`globalThis.renderAutoPanel=()=>(${autoPanel.getText(phoneTree)});`,
  { compilerOptions: { module: ts.ModuleKind.None, target: ts.ScriptTarget.ES2022, jsx: ts.JsxEmit.React } }).outputText;
function renderPanel(capture, language, workspace = null) {
  const t = (key, values) => i18n.translate(key, language, values);
  const context = { React, t, language, formatNumber: i18n.formatNumber,
    displayTime: value => i18n.formatDateTime(value, language),
    autoSearch: capture, autoPlanItems: new Map(), autoReadyCount: 0,
    autoDispositionsOpen: true, autoOpenReviews: [], setAutoDispositionsOpen() {}, setAutoOpenReviews() {},
    autoCapacity: workspace && auto.currentSearchCapacity(capture.selection.eligible, workspace),
    snapshot: { scope: capture.scope, profileDirty: false }, account: null, workspace,
    busy: '', cannotSave: false, safetyError: '', formChanged: false,
    profileEssentials: () => ({ name: true, email: true, cv: true }),
    jobIdentity: model.jobIdentity, ReviewDetails: () => null,
    setAutoSearch() {}, navigate() {}, prepareAutoSearch() {}, editAutoSearch() {}, approveAutoSearch() {},
  };
  vm.createContext(context); vm.runInContext(panelCode, context);
  return renderToStaticMarkup(context.renderAutoPanel());
}
const approval = phoneComponent.body.statements.filter(ts.isVariableStatement)
  .flatMap(node => node.declarationList.declarations).find(node => node.name.getText(phoneTree) === 'approveAutoSearch')?.initializer;
assert(approval, 'The production current-search approval handler must exist');
const approvalCode = ts.transpileModule(`globalThis.approveAutoSearch=${approval.getText(phoneTree)};`,
  { compilerOptions: { module: ts.ModuleKind.None, target: ts.ScriptTarget.ES2022 } }).outputText;
function approvalHarness({ confirmed = ['plan-a', 'plan-b'], changedDigest = false, firstReason = 'complete', stopBeforeSubmit = false } = {}) {
  const plans = ['plan-a', 'plan-b'].map((id, index) => ({ id, digest: `digest-${index}`,
    profileRevision: 1, items: [{ state: 'ready' }] }));
  const capture = { id: 'frozen-search', scope: 'synthetic-scope', accountId: 'synthetic-owner',
    workspaceId: 'synthetic-workspace', phase: 'prepared', plans, confirmedPlanIds: confirmed };
  const workspace = { accountId: 'synthetic-owner', workspaceId: 'synthetic-workspace', capabilities: { liveEnabled: true },
    profile: { revision: 1 }, jobs: [], recoverablePlans: plans.map(plan => ({ ...plan })), attempts: [] };
  if (changedDigest) workspace.recoverablePlans[1].digest = 'changed';
  const posts = [], stops = [], context = { autoSearchRef: { current: capture }, stopRequestedRef: { current: false },
    account: { id: 'synthetic-owner' }, formChanged: false, document: { visibilityState: 'visible' },
    local: () => ({ scope: 'synthetic-scope', profileDirty: false, jobs: [], records: [] }), online: () => workspace,
    run: async (_label, action) => action(5), assertCurrent() {}, checkReview() {},
    setStopRequested() {}, setAutoSending() {}, setBatchPlanId() {}, setNotice() {},
    editAutoSearch(_id, transform) { context.autoSearchRef.current = transform(context.autoSearchRef.current); },
    async beginBatch() { if (stopBeforeSubmit) context.stopRequestedRef.current = true; return {}; }, async finishBatch() {},
    async holdStop() {}, async confirmStopped() {}, workspaceFromResponse: value => value, async putWorkspace() {},
    async phoneAPI(route, options) {
      if (route === '/api/phone/stop') { stops.push(options.body.planId); return {}; }
      if (route === '/api/phone/workspace') return workspace;
      assert.equal(route, '/api/phone/submit'); posts.push(options.body); return {};
    },
    async acceptPlanResult() { return workspace; },
    async runApprovedBatch() { return { reason: posts.length === 1 ? firstReason : 'complete' }; },
  };
  vm.createContext(context); vm.runInContext(approvalCode, context);
  return { approve: context.approveAutoSearch, posts, stops };
}

test('actual approval handler requires consent for every exact digest before the first submit', async () => {
  const missing = approvalHarness({ confirmed: ['plan-a'] });
  await assert.rejects(missing.approve(), /every exact current-search review/);
  assert.equal(missing.posts.length, 0);
  const changed = approvalHarness({ changedDigest: true });
  await assert.rejects(changed.approve(), /prepared review changed/);
  assert.equal(changed.posts.length, 0);
});

test('actual approval handler submits only reviewed plans and pauses before the next plan', async () => {
  const all = approvalHarness(); await all.approve();
  assert.deepEqual(Array.from(all.posts, post => [post.planId, post.digest, post.approved, post.reviewSchema]),
    [['plan-a', 'digest-0', true, 3], ['plan-b', 'digest-1', true, 3]]);
  const paused = approvalHarness({ firstReason: 'paused' }); await paused.approve();
  assert.deepEqual(Array.from(paused.posts, post => post.planId), ['plan-a']);
});

test('Stop before the first submit sends no application and stops both prepared reviews', async () => {
  const stopped = approvalHarness({ stopBeforeSubmit: true }); await stopped.approve();
  assert.equal(stopped.posts.length, 0);
  assert.deepEqual(stopped.stops, ['plan-a', 'plan-b']);
});

test('actual review UI reports all zero-support dispositions in English and Arabic without a submit action', async () => {
  const frozen = await auto.freezeCurrentSearch(page([{ ...job(0), autoApplySupported: false }, { ...job(1), autoApplySupported: false }], null, 2), filters,
    async () => assert.fail('No further page'));
  const selection = auto.selectCurrentSearchJobs(frozen, [], null);
  const capture = { id: 'synthetic', scope: 'guest', accountId: null, workspaceId: null,
    frozen, selection, plans: [], confirmedPlanIds: [], preparedJobs: 0, phase: 'captured' };
  for (const language of ['en', 'ar']) {
    const html = renderPanel(capture, language);
    assert.match(html, /Synthetic role 0/);
    assert.match(html, /Synthetic role 1/);
    assert.match(html, new RegExp(i18n.translate('No current result can be sent automatically. Open the original job results to apply on employer sites or save jobs for your records.', language).slice(0, 20)));
    assert(!html.includes(i18n.translate('Approve and submit these exact reviews', language)));
  }
});

test('actual review UI explains full capacity failure before offering approval', () => {
  const jobs = Array.from({ length: 47 }, (_, i) => job(i));
  const frozen = { filters, generatedAt: stamp, status: 'complete', limited: false,
    totalMatches: 47, sources: [source], jobs, duplicateResults: 0 };
  const selection = auto.selectCurrentSearchJobs(frozen, [], emptyWorkspace());
  const capture = { id: 'synthetic', scope: 'guest', accountId: null, workspaceId: null,
    frozen, selection, plans: [], confirmedPlanIds: [], preparedJobs: 0, phase: 'captured' };
  const workspace = { ...emptyWorkspace(), accountId: null, workspaceId: null,
    jobs: Array.from({ length: 200 }, (_, i) => ({ url: job(i + 100).url })),
    capabilities: { liveEnabled: true } };
  const html = renderPanel(capture, 'en', workspace);
  assert.match(html, /47/);
  assert.match(html, /New online job slots needed \/ available/);
  assert(!html.includes('Prepare every eligible result for review'));
  assert(!html.includes('Approve and submit these exact reviews'));
});
