import test from 'node:test';
import assert from 'node:assert/strict';
import https from 'node:https';
import {createServer} from 'node:net';
import {mkdtemp, readFile, realpath, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {bundleNativeJourney, captureNativeJourneySourceInputs, createNativeJourneyHarness} from './harness.mjs';
import {startNativeJourneyBridge} from './bridge.mjs';
import {cvRoute} from './contract.mjs';

function get(origin, target, ca, capability) {
  return new Promise((resolve, reject) => {
    const request = https.get(origin + target, {ca, headers:{'x-native-journey-bridge':capability,
      'x-career-saudi-cv-pages':'2', cookie:''}}, response => {
      const chunks = [];
      let bytes = 0;
      response.on('error', reject);
      response.on('data', chunk => {
        bytes += chunk.length;
        if (bytes > 65536) response.destroy(new Error('Fixture response too large')); else chunks.push(chunk);
      });
      response.on('end', () => {
        try {
          assert.equal(response.statusCode, 200);
          resolve(JSON.parse(Buffer.concat(chunks).toString('utf8')));
        } catch (error) { reject(error); }
      });
    });
    request.setTimeout(8000, () => request.destroy(new Error('Fixture response timed out')));
    request.on('error', reject);
  });
}

test('owned TLS bridge and hosted adapter return redacted broad and Arabic CV rows', {timeout:60000}, async () => {
  const temp = await realpath(await mkdtemp(path.join(tmpdir(), 'career-cv-wire-')));
  let harness, bridge, verified = false;
  try {
    const {expectedInputs} = await captureNativeJourneySourceInputs();
    const bundle = await bundleNativeJourney(expectedInputs);
    harness = await createNativeJourneyHarness({stateDirectory:path.join(temp, 'state'), expectedInputs,
      expectedWorkerSHA256:bundle.sha256});
    // No account/session/provision step is needed for this entirely public host-only check.
    const reserve = createServer();
    await new Promise((resolve, reject) => { reserve.once('error', reject); reserve.listen(0, '127.0.0.1', resolve); });
    const port = reserve.address().port;
    await new Promise((resolve, reject) => reserve.close(error => error ? reject(error) : resolve()));
    bridge = await startNativeJourneyBridge({harness, port});
    const ca = await readFile(bridge.caPath);
    for (const [query, title] of [['','Fixture broad Saudi role'], ['?title=' + encodeURIComponent('مهندس برمجيات'),'مهندس برمجيات']]) {
      const response = await get(bridge.privateConfiguration.iosOrigin, cvRoute + query, ca,
        bridge.privateConfiguration.bridgeToken);
      assert.equal(response.status, 'complete');
      assert.equal(response.jobs.length, 1);
      const [job] = response.jobs;
      assert.equal(job.title, title);
      assert.equal(job.company, '');
      assert.equal(job.summary, '');
      assert.equal(job.country, 'SA');
      assert.equal(job.sourceName, 'Headcount Labs');
      assert.equal(job.autoApplySupported, false);
      assert.match(job.attribution, /ODbL 1\.0/);
      assert.equal(job.attribution, response.attribution);
      assert.ok(!JSON.stringify(response).includes('Fictional private'));
    }
    const proof = await bridge.evidence();
    assert.equal(proof.nativeCalls.length, 2);
    assert.ok(proof.nativeCalls.every(call => call.path === cvRoute && call.method === 'GET' &&
      call.status === 200 && call.requestBytes === 0 && call.nativeTokenPresent === false));
    assert.equal(proof.providerGets, 2);
    assert.equal(proof.providerPostAttempts, 0);
    assert.equal(proof.outboundAttempts, 0);
    assert.equal(proof.forbiddenDispatchAttempts, 0);
    assert.equal(proof.bridge.deniedRequests, 0);
    assert.equal(proof.workspaces.length, 0);
    assert.equal(proof.jobs.length + proof.plans.length + proof.attempts.length, 0);
    verified = true;
  } finally {
    try { await bridge?.close(); } finally {
      await harness?.dispose();
    }
    if (verified) await rm(temp, {recursive:true, force:true});
  }
});
