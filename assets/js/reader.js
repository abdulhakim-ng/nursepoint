/* NursePoint Academy - Phase 4: online PDF reader (reader.html?id=...).
   The reading copy of the PDF sits in a PRIVATE storage bucket. This page asks the database whether the person has
   Read Online access, then requests a short-lived signed link for <book_id>/read.pdf only. The file the storage
   policy hands out here is never the Download file, and no public URL exists. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  var PDFJS_SRC = 'https://cdn.jsdelivr.net/npm/pdfjs-dist@3.11.174/build/pdf.min.js', WORKER_SRC = 'https://cdn.jsdelivr.net/npm/pdfjs-dist@3.11.174/build/pdf.worker.min.js';
  var pdf = null, pageNo = 1, total = 0, zoom = 1, fit = true, rendering = false, pending = null, sb = null, bookId = null, saveTimer = null, canSave = false;

  function loadPdfJs() {
    return new Promise(function (res, rej) {
      if (window.pdfjsLib) return res(window.pdfjsLib);
      var s = document.createElement('script'); s.src = PDFJS_SRC; s.crossOrigin = 'anonymous';
      s.onload = function () { window.pdfjsLib ? res(window.pdfjsLib) : rej(new Error('pdfjs')); }; s.onerror = function () { rej(new Error('pdfjs')); };
      document.head.appendChild(s);
    });
  }
  function status(t, kind) { var s = $('#rd-status'); s.textContent = t || ''; s.className = 'form-status' + (t ? ' show ' + (kind || 'ok') : ''); }
  async function render() {
    if (!pdf) return;
    if (rendering) { pending = true; return; }
    rendering = true;
    try {
      var page = await pdf.getPage(pageNo), wrap = $('#rd-canvas-wrap'), base = page.getViewport({ scale: 1 });
      var avail = Math.max(200, wrap.clientWidth - 8), scale = fit ? avail / base.width : zoom * (avail / base.width);
      scale = Math.min(Math.max(scale, 0.3), 6);
      var vp = page.getViewport({ scale: scale }), cv = $('#rd-canvas'), ratio = Math.min(window.devicePixelRatio || 1, 2);
      cv.width = Math.floor(vp.width * ratio); cv.height = Math.floor(vp.height * ratio); cv.style.width = Math.floor(vp.width) + 'px'; cv.style.height = Math.floor(vp.height) + 'px';
      var ctx = cv.getContext('2d'); ctx.setTransform(ratio, 0, 0, ratio, 0, 0);
      await page.render({ canvasContext: ctx, viewport: vp }).promise;
    } catch (e) { status('This page could not be shown.', 'err'); }
    rendering = false; if (pending) { pending = false; render(); }
  }
  function ui() {
    $('#rd-page').value = pageNo; $('#rd-total').textContent = '/ ' + total;
    $('#rd-prev').disabled = pageNo <= 1; $('#rd-next').disabled = pageNo >= total;
    $('#rd-zoom-label').textContent = fit ? 'Fit' : Math.round(zoom * 100) + '%';
  }
  function go(n) { n = Math.min(Math.max(1, Math.round(n) || 1), total); if (n === pageNo && $('#rd-canvas').width) { ui(); return; } pageNo = n; ui(); render(); scheduleSave(); window.scrollTo(0, 0); }
  function scheduleSave() {
    if (!canSave) return; clearTimeout(saveTimer);
    saveTimer = setTimeout(function () { sb.rpc('save_reading_progress', { p_book_id: bookId, p_page: pageNo, p_page_count: total }); }, 1200);
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'), p = new URLSearchParams(location.search); bookId = p.get('id');
    try {
      if (!bookId || !UUID.test(bookId)) { m.textContent = 'This book link is not valid.'; return; }
      var g = await NP.readerGuard(m, 'books.html'); if (!g) return; sb = g.sb;
      var br = await sb.from('books').select('id,title,author').eq('id', bookId).maybeSingle();
      if (br.error || !br.data) { m.textContent = 'This book was not found or is not available to you.'; return; }
      $('#rd-title').textContent = br.data.title; $('#rd-author').textContent = 'by ' + br.data.author; document.title = br.data.title + ' | NursePoint Academy';
      var back = $('#rd-back'); back.href = 'book.html?id=' + encodeURIComponent(bookId);
      var ok = await sb.rpc('book_access_allowed', { p_book_id: bookId, p_mode: 'read_online' });
      m.hidden = true; $('#reader').hidden = false;
      if (ok.error || ok.data !== true) { $('#rd-deny').hidden = false; $('#rd-tools').hidden = true; $('#rd-canvas-wrap').hidden = true; return; }
      status('Opening the book…');
      var sg = await sb.storage.from('book-files').createSignedUrl(bookId + '/read.pdf', 300);
      if (sg.error || !sg.data || !sg.data.signedUrl) { status('The book file could not be opened. It may not have been uploaded yet.', 'err'); return; }
      var lib = await loadPdfJs(); lib.GlobalWorkerOptions.workerSrc = WORKER_SRC;
      pdf = await lib.getDocument({ url: sg.data.signedUrl }).promise; total = pdf.numPages;
      var hr = await sb.from('reading_history').select('last_page').eq('book_id', bookId).maybeSingle();
      if (hr.data && hr.data.last_page >= 1 && hr.data.last_page <= total) pageNo = hr.data.last_page;
      canSave = !g.admin; status(''); ui(); render();
      $('#rd-prev').addEventListener('click', function () { go(pageNo - 1); }); $('#rd-next').addEventListener('click', function () { go(pageNo + 1); });
      $('#rd-page').addEventListener('change', function () { go(Number(this.value)); });
      $('#rd-zoom-in').addEventListener('click', function () { if (fit) { zoom = 1; fit = false; } zoom = Math.min(4, +(zoom + 0.25).toFixed(2)); ui(); render(); });
      $('#rd-zoom-out').addEventListener('click', function () { if (fit) { zoom = 1; fit = false; } zoom = Math.max(0.5, +(zoom - 0.25).toFixed(2)); ui(); render(); });
      $('#rd-fit').addEventListener('click', function () { fit = true; zoom = 1; ui(); render(); });
      document.addEventListener('keydown', function (e) { if (e.target && /INPUT|TEXTAREA|SELECT/.test(e.target.tagName)) return; if (e.key === 'ArrowRight') go(pageNo + 1); if (e.key === 'ArrowLeft') go(pageNo - 1); });
      var rt; window.addEventListener('resize', function () { clearTimeout(rt); rt = setTimeout(render, 150); });
    } catch (e) { status('The reader could not be loaded. Check your internet connection and refresh the page.', 'err'); if (m) m.hidden = true; $('#reader').hidden = false; }
  });
})();
