// examples/checklist/web/worker.js: runs the program off the page's thread, so that its blocking read can wait.
// Keys come in a shared ring: ctl[0] counts the bytes put in by the page, ctl[1] the bytes taken out here.
'use strict';
importScripts('wasi.js');

onmessage = async ({ data: { ctl, ring } }) => {
  const index = new Int32Array(ctl);
  const bytes = new Uint8Array(ring);
  const host = {
    write: (chunk) => postMessage({ out: chunk }),
    read: (max) => {
      if (max < 1) return new Uint8Array(0);
      const taken = Atomics.load(index, 1);
      Atomics.wait(index, 0, taken);
      Atomics.store(index, 1, taken + 1);
      return new Uint8Array([bytes[(taken >>> 0) % bytes.length]]);
    },
  };
  try {
    const module = await WebAssembly.compileStreaming(fetch('app.wasm'));
    postMessage({ exit: run(module, host) });
  } catch (e) {
    postMessage({ error: String(e) });
  }
};
