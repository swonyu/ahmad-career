export async function captureInstrumentationAbort(output,capture) {
  if (!/\bINSTRUMENTATION_ABORTED:/.test(output))return false;
  await capture();
  return true;
}
