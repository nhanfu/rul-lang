// examples/checklist/web/term.js: the part of an ANSI terminal that packages/ui writes: CSI H (move), 2J (clear),
// m (style) and UTF-8 text. The page draws `cells`; headless.js reads them for the screen test.
'use strict';

class Term {
  constructor(cols, rows) {
    this.cols = cols;
    this.rows = rows;
    this.x = 0;
    this.y = 0;
    this.style = { bold: false, dim: false, reverse: false, fg: 0 };
    this.decoder = new TextDecoder();
    this.esc = null; // null outside a sequence, else the text after ESC
    this.clear();
  }

  clear() {
    const blank = () => ({ ch: ' ', bold: false, dim: false, reverse: false, fg: 0 });
    this.cells = Array.from({ length: this.rows }, () => Array.from({ length: this.cols }, blank));
  }

  // bytes may end inside a character or a sequence; the next call goes on
  write(bytes) {
    for (const ch of this.decoder.decode(bytes, { stream: true })) this.put(ch);
  }

  put(ch) {
    if (this.esc !== null) {
      this.esc += ch;
      if (this.esc.length === 1) {
        if (ch !== '[') this.esc = null;
      } else if (ch >= '@' && ch <= '~') {
        this.csi(this.esc.slice(1, -1), ch);
        this.esc = null;
      }
    } else if (ch === '\x1b') {
      this.esc = '';
    } else if (this.y >= 0 && this.y < this.rows && this.x >= 0 && this.x < this.cols) {
      this.cells[this.y][this.x] = { ch, ...this.style };
      this.x += 1;
    }
  }

  csi(params, final) {
    const n = params.split(';').map(Number);
    if (final === 'H') {
      this.y = (n[0] || 1) - 1;
      this.x = (n[1] || 1) - 1;
    } else if (final === 'J') {
      this.clear();
    } else if (final === 'm') {
      for (const code of n) {
        if (code === 0) this.style = { bold: false, dim: false, reverse: false, fg: 0 };
        else if (code === 1) this.style = { ...this.style, bold: true };
        else if (code === 2) this.style = { ...this.style, dim: true };
        else if (code === 7) this.style = { ...this.style, reverse: true };
        else if (code >= 30 && code <= 37) this.style = { ...this.style, fg: code };
      }
    }
  }

  lines() {
    return this.cells.map((row) => row.map((c) => c.ch).join(''));
  }
}

if (typeof module !== 'undefined') module.exports = { Term };
