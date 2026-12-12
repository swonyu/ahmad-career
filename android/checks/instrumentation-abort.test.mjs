import assert from 'node:assert/strict';
import test from 'node:test';
import {captureInstrumentationAbort} from './instrumentation-abort.mjs';

test('aborted instrumentation requests crash diagnostics even beside a misleading count', async()=>{
  const crash='onError: commandError=false message=INSTRUMENTATION_ABORTED: System has crashed.\nINSTRUMENTATION_ABORTED: System has crashed.\n';
  let captures=0;
  assert.equal(await captureInstrumentationAbort(crash+'OK (105 tests)',async()=>{captures++}),true);
  assert.equal(await captureInstrumentationAbort('INSTRUMENTATION_STATUS_CODE: 0\nOK (105 tests)',async()=>{captures++}),false);
  assert.equal(captures,1);
});
