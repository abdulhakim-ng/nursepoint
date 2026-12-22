/* NursePoint Academy - Stage 3: small self-contained QR Code generator (no external service, no library download).
   Byte mode, error-correction level M, versions 1-16 (up to 330 bytes), automatic mask choice. Used to draw the verification QR on certificates.
   Algorithm follows the QR Code Model 2 specification (ISO/IEC 18004). The output is checked in the tests by decoding it with a real QR reader. */
(function () {
  'use strict';
  var NP = window.NP = window.NP || {};
  var ECC = [-1, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28];      // error-correction codewords per block, level M
  var BLK = [-1, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10];                    // number of blocks, level M
  function rawModules(v) { var r = (16 * v + 128) * v + 64; if (v >= 2) { var n = Math.floor(v / 7) + 2; r -= (25 * n - 10) * n - 55; if (v >= 7) r -= 36; } return r; }
  function mulGF(x, y) { var z = 0; for (var i = 7; i >= 0; i--) { z = (z << 1) ^ ((z >>> 7) * 0x11D); z ^= ((y >>> i) & 1) * x; } return z; }
  function rsGen(deg) { var r = [], i, j, root = 1; for (i = 0; i < deg - 1; i++) r.push(0); r.push(1); for (i = 0; i < deg; i++) { for (j = 0; j < r.length; j++) { r[j] = mulGF(r[j], root); if (j + 1 < r.length) r[j] ^= r[j + 1]; } root = mulGF(root, 2); } return r; }
  function rsRem(data, gen) { var r = gen.map(function () { return 0; }); data.forEach(function (b) { var f = b ^ r.shift(); r.push(0); gen.forEach(function (c, i) { r[i] ^= mulGF(c, f); }); }); return r; }
  function bit(x, i) { return ((x >>> i) & 1) !== 0; }
  function utf8(s) { return Array.prototype.slice.call(new TextEncoder().encode(s)); }

  function make(text) {
    var bytes = utf8(String(text)), ver, capBits;
    for (ver = 1; ver <= 16; ver++) {
      capBits = (Math.floor(rawModules(ver) / 8) - ECC[ver] * BLK[ver]) * 8;
      if (4 + (ver < 10 ? 8 : 16) + bytes.length * 8 <= capBits) break;
    }
    if (ver > 16) throw new Error('QR text too long');
    var bits = [];
    function put(v, n) { for (var i = n - 1; i >= 0; i--) bits.push((v >>> i) & 1); }
    put(4, 4); put(bytes.length, ver < 10 ? 8 : 16); bytes.forEach(function (b) { put(b, 8); });
    put(0, Math.min(4, capBits - bits.length)); put(0, (8 - bits.length % 8) % 8);
    for (var pad = 0xEC; bits.length < capBits; pad ^= 0xEC ^ 0x11) put(pad, 8);
    var data = []; for (var i = 0; i < bits.length; i += 8) { var b = 0; for (var k = 0; k < 8; k++) b = (b << 1) | bits[i + k]; data.push(b); }

    // error correction + interleave
    var nb = BLK[ver], eccLen = ECC[ver], raw = Math.floor(rawModules(ver) / 8), shortLen = Math.floor(raw / nb), nShort = nb - raw % nb, gen = rsGen(eccLen), blocks = [], pos = 0;
    for (i = 0; i < nb; i++) {
      var dat = data.slice(pos, pos + shortLen - eccLen + (i < nShort ? 0 : 1)); pos += dat.length;
      var ecc = rsRem(dat, gen); if (i < nShort) dat.push(0); blocks.push(dat.concat(ecc));
    }
    var all = []; for (i = 0; i < blocks[0].length; i++) blocks.forEach(function (bl, j) { if (i !== shortLen - eccLen || j >= nShort) all.push(bl[i]); });

    var size = ver * 4 + 17, mod = [], fn = [], y, x;
    for (y = 0; y < size; y++) { mod.push(new Array(size).fill(false)); fn.push(new Array(size).fill(false)); }
    function setF(px, py, v) { mod[py][px] = v; fn[py][px] = true; }
    for (i = 0; i < size; i++) { setF(6, i, i % 2 === 0); setF(i, 6, i % 2 === 0); }
    function finder(cx, cy) { for (var dy = -4; dy <= 4; dy++) for (var dx = -4; dx <= 4; dx++) { var d = Math.max(Math.abs(dx), Math.abs(dy)), xx = cx + dx, yy = cy + dy; if (xx >= 0 && xx < size && yy >= 0 && yy < size) setF(xx, yy, d !== 2 && d !== 4); } }
    finder(3, 3); finder(size - 4, 3); finder(3, size - 4);
    var ap = []; if (ver > 1) { var na = Math.floor(ver / 7) + 2, step = Math.ceil((ver * 4 + 4) / (na * 2 - 2)) * 2; ap = [6]; for (var p = size - 7; ap.length < na; p -= step) ap.splice(1, 0, p); }
    ap.forEach(function (ax, ai) { ap.forEach(function (ay, aj) {
      if ((ai === 0 && aj === 0) || (ai === 0 && aj === ap.length - 1) || (ai === ap.length - 1 && aj === 0)) return;
      for (var dy = -2; dy <= 2; dy++) for (var dx = -2; dx <= 2; dx++) setF(ax + dx, ay + dy, Math.max(Math.abs(dx), Math.abs(dy)) !== 1);
    }); });
    function formatBits(mask) {
      var d = (0 << 3) | mask, r = d; for (var q = 0; q < 10; q++) r = (r << 1) ^ ((r >>> 9) * 0x537);
      var b = ((d << 10) | r) ^ 0x5412, q2;
      for (q2 = 0; q2 <= 5; q2++) setF(8, q2, bit(b, q2)); setF(8, 7, bit(b, 6)); setF(8, 8, bit(b, 7)); setF(7, 8, bit(b, 8)); for (q2 = 9; q2 < 15; q2++) setF(14 - q2, 8, bit(b, q2));
      for (q2 = 0; q2 < 8; q2++) setF(size - 1 - q2, 8, bit(b, q2)); for (q2 = 8; q2 < 15; q2++) setF(8, size - 15 + q2, bit(b, q2)); setF(8, size - 8, true);
    }
    formatBits(0);
    if (ver >= 7) { var rm = ver; for (i = 0; i < 12; i++) rm = (rm << 1) ^ ((rm >>> 11) * 0x1F25); var vb = (ver << 12) | rm; for (i = 0; i < 18; i++) { var col = bit(vb, i), a = size - 11 + i % 3, bb = Math.floor(i / 3); setF(a, bb, col); setF(bb, a, col); } }
    // codewords, zig-zag
    var ci = 0; for (var right = size - 1; right >= 1; right -= 2) { if (right === 6) right = 5;
      for (var vert = 0; vert < size; vert++) for (var j = 0; j < 2; j++) { var xx = right - j, up = ((right + 1) & 2) === 0, yy = up ? size - 1 - vert : vert;
        if (!fn[yy][xx] && ci < all.length * 8) { mod[yy][xx] = bit(all[ci >>> 3], 7 - (ci & 7)); ci++; } } }
    function mask(m) { for (var yy = 0; yy < size; yy++) for (var xx = 0; xx < size; xx++) { var inv;
      switch (m) { case 0: inv = (xx + yy) % 2 === 0; break; case 1: inv = yy % 2 === 0; break; case 2: inv = xx % 3 === 0; break; case 3: inv = (xx + yy) % 3 === 0; break;
        case 4: inv = (Math.floor(xx / 3) + Math.floor(yy / 2)) % 2 === 0; break; case 5: inv = xx * yy % 2 + xx * yy % 3 === 0; break; case 6: inv = (xx * yy % 2 + xx * yy % 3) % 2 === 0; break; default: inv = ((xx + yy) % 2 + xx * yy % 3) % 2 === 0; }
      if (!fn[yy][xx] && inv) mod[yy][xx] = !mod[yy][xx]; } }
    function penalty() {
      var s = 0, r, c, run, dark = 0, line;
      function runs(get) { var sc = 0; for (var a = 0; a < size; a++) { run = 1; for (var b2 = 1; b2 < size; b2++) { if (get(a, b2) === get(a, b2 - 1)) { run++; if (run === 5) sc += 3; else if (run > 5) sc++; } else run = 1; }
        line = ''; for (b2 = 0; b2 < size; b2++) line += get(a, b2) ? '1' : '0'; var m1 = line.match(/(?=(10111010000|00001011101))/g); if (m1) sc += m1.length * 40; } return sc; }
      s += runs(function (a, b2) { return mod[a][b2]; }) + runs(function (a, b2) { return mod[b2][a]; });
      for (r = 0; r < size - 1; r++) for (c = 0; c < size - 1; c++) { var v = mod[r][c]; if (v === mod[r][c + 1] && v === mod[r + 1][c] && v === mod[r + 1][c + 1]) s += 3; }
      for (r = 0; r < size; r++) for (c = 0; c < size; c++) if (mod[r][c]) dark++;
      var tot = size * size; s += (Math.ceil(Math.abs(dark * 20 - tot * 10) / tot) - 1) * 10; return s;
    }
    var best = 0, bestP = Infinity; for (var m = 0; m < 8; m++) { mask(m); formatBits(m); var pn = penalty(); if (pn < bestP) { bestP = pn; best = m; } mask(m); }
    mask(best); formatBits(best);
    return { size: size, version: ver, modules: mod };
  }
  NP.qr = make;
  /* draw the QR (with a 4-module quiet zone) onto a canvas context inside the square x,y,box */
  NP.drawQR = function (ctx, text, x, y, box) {
    var q = make(text), n = q.size + 8, cell = box / n; ctx.fillStyle = '#fff'; ctx.fillRect(x, y, box, box); ctx.fillStyle = '#000';
    for (var r = 0; r < q.size; r++) for (var c = 0; c < q.size; c++) if (q.modules[r][c]) ctx.fillRect(Math.round(x + (c + 4) * cell), Math.round(y + (r + 4) * cell), Math.ceil(cell), Math.ceil(cell));
    return q;
  };
})();
