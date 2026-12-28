// examples/checklist/web/host.js: the page's side of the program: draws its screen on a canvas and sends the keys.
'use strict';

const COLS = 40;
const ROWS = 12;
const FONT = '16px ui-monospace, "DejaVu Sans Mono", Menlo, Consolas, monospace';
const LINE = 20;
const COLORS = { 31: '#e06c75', 32: '#98c379', 36: '#56b6c2' };
const BG = '#1e2127';
const FG = '#dcdfe4';

const canvas = document.getElementById('screen');
const status = document.getElementById('status');
const term = new Term(COLS, ROWS);
const context = canvas.getContext('2d');
context.font = FONT;
const width = context.measureText('M').width;
const scale = window.devicePixelRatio || 1;
canvas.width = Math.ceil(COLS * width * scale);
canvas.height = ROWS * LINE * scale;
canvas.style.width = `${Math.ceil(COLS * width)}px`;
canvas.style.height = `${ROWS * LINE}px`;
context.scale(scale, scale);

function draw() {
  context.textBaseline = 'middle';
  term.cells.forEach((row, y) => row.forEach((cell, x) => {
    const fg = cell.dim ? '#7f848e' : COLORS[cell.fg] || FG;
    context.fillStyle = cell.reverse ? fg : BG;
    context.fillRect(x * width, y * LINE, width + 0.5, LINE);
    context.fillStyle = cell.reverse ? BG : fg;
    context.font = cell.bold ? `bold ${FONT}` : FONT;
    context.fillText(cell.ch, x * width, y * LINE + LINE / 2, width);
  }));
}

function bytesOf(event) {
  if (event.ctrlKey || event.metaKey || event.altKey) return null;
  const named = { Enter: '\n', Tab: '\t', Escape: '\x1b', ArrowUp: '\x1b[A', ArrowDown: '\x1b[B', ArrowRight: '\x1b[C', ArrowLeft: '\x1b[D' };
  const text = named[event.key] || (event.key.length === 1 ? event.key : null);
  return text === null ? null : new TextEncoder().encode(text);
}

if (!window.crossOriginIsolated) {
  status.textContent = 'This page needs cross-origin isolation: open it through serve.py.';
} else {
  const ctl = new SharedArrayBuffer(8);
  const ring = new SharedArrayBuffer(4096);
  const index = new Int32Array(ctl);
  const bytes = new Uint8Array(ring);
  const worker = new Worker('worker.js');
  let running = true;
  worker.onmessage = ({ data }) => {
    if (data.out) {
      term.write(data.out);
      draw();
      return;
    }
    running = false;
    status.textContent = data.error ? `The program stopped: ${data.error}` : 'The program ended. Reload to start again.';
  };
  addEventListener('keydown', (event) => {
    const keys = bytesOf(event);
    if (!running || keys === null) return;
    event.preventDefault();
    let put = Atomics.load(index, 0);
    // a key that does not fit in the ring is dropped
    if (put - Atomics.load(index, 1) + keys.length > bytes.length) return;
    for (const b of keys) {
      bytes[(put >>> 0) % bytes.length] = b;
      put += 1;
    }
    Atomics.store(index, 0, put);
    Atomics.notify(index, 0);
  });
  draw();
  worker.postMessage({ ctl, ring });
}
