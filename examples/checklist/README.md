# checklist

A terminal app on `packages/ui`: `sh examples/checklist/build.sh checklist`, then `stty raw -echo; ./checklist; stty sane`.
`j`, `k`, Tab or the arrows move, Space or Enter toggles, `q` quits. Without `stty` the terminal sends a line at a
time: type the keys and press Enter.

## In a browser

```sh
sh examples/checklist/web/build.sh /tmp/checklist-web
python3 examples/checklist/web/serve.py /tmp/checklist-web
```

The same program, proved and verified as above, is lowered to WebAssembly by `rux/wasm/wasm.rux`. `web/worker.js`
runs it off the page's thread so that its read can wait, `web/wasi.js` gives it the WASI functions it imports,
`web/term.js` reads the escape codes that `packages/ui` writes, and `web/host.js` draws them on a canvas and sends
the keys. The page needs cross-origin isolation (`SharedArrayBuffer`), which `serve.py` turns on. `rux/check_ui.sh`
runs the screen cases through `wasi.js` and `term.js` under node; the canvas and the worker are not covered by a
check.

The frames cross from the program to the page as terminal bytes. A frame ABI of its own (quads and text runs, with a
generated C header) waits for the struct ABI of the GPU work.
