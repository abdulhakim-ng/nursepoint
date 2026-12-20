/* NursePoint Academy - Phase 4: book details page (book.html?id=...). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  function row(box, k, v) { if (!v) return; box.appendChild(el('dt', k)); box.appendChild(el('dd', v)); }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'), id = new URLSearchParams(location.search).get('id');
    try {
      if (!id || !UUID.test(id)) { m.textContent = 'This book link is not valid.'; return; }
      var g = await NP.readerGuard(m, 'books.html'); if (!g) return; var sb = g.sb;
      var r = await sb.from('books').select(NP.BOOK_COLS).eq('id', id).maybeSingle();
      if (r.error) { m.textContent = 'The book could not be loaded. Please try again.'; return; }
      if (!r.data) { m.textContent = 'This book was not found or is not available to you.'; return; }
      var b = r.data, access = await NP.loadAccess(sb); m.hidden = true; $('#book').hidden = false;
      var back = document.querySelector('#book > p a'); if (back) { back.href = NP.listUrl(b.kind); back.lastChild.textContent = ' Back to ' + ({ book: 'books', lecture_note: 'lecture notes', study_guide: 'study guides' }[b.kind] || 'books'); }
      document.title = b.title + ' | NursePoint Academy';
      var cv = $('#bk-cover'); cv.textContent = ''; cv.appendChild(NP.cover(b));
      $('#bk-title').textContent = b.title; $('#bk-author').textContent = 'by ' + b.author;
      var meta = $('#bk-meta'); meta.textContent = '';
      row(meta, 'Department', NP.bookDept(b)); row(meta, 'Subject', b.subject); row(meta, 'Topic', b.topic); row(meta, 'Publication year', b.publication_year ? String(b.publication_year) : ''); row(meta, 'ISBN', b.isbn);
      $('#bk-desc').textContent = b.description || 'No description has been added.';
      $('#bk-toc').textContent = b.table_of_contents || 'The table of contents has not been added.';
      if (!b.status || b.status !== 'published') { $('#bk-draft').hidden = false; }
      var box = $('#bk-products'); box.textContent = '';
      ['read_online', 'download'].forEach(function (type) {
        var st = NP.productState(b, access, type), card = el('div', null, 'product'), h = el('h3', NP.ACCESS_TYPE[type]);
        card.appendChild(h); card.appendChild(el('p', NP.productPrice(b, type), 'product-price')); card.appendChild(el('p', st.text, 'hint'));
        var btn;
        if (type === 'read_online') { btn = el('a', 'Read online', 'btn btn-green'); btn.href = NP.readUrl(b); }
        else { btn = el('button', 'Download PDF', 'btn btn-navy'); btn.type = 'button'; btn.addEventListener('click', function () { download(sb, b, btn); }); }
        if (st.ok || g.admin) card.appendChild(btn);
        else if (st.buy && b.status === 'published') { var buy = el('a', 'Buy ' + NP.ACCESS_TYPE[type] + ' – ' + NP.money(type === 'read_online' ? b.read_price : b.download_price), 'btn btn-green'); buy.href = 'checkout.html?id=' + encodeURIComponent(b.id) + '&type=' + type; card.appendChild(buy); }
        box.appendChild(card);
      });
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
  async function download(sb, b, btn) {
    var s = $('#bk-status'); btn.disabled = true; s.textContent = 'Preparing your download…'; s.className = 'form-status show ok';
    var ok = await sb.rpc('book_access_allowed', { p_book_id: b.id, p_mode: 'download' });
    if (ok.error || ok.data !== true) { btn.disabled = false; s.textContent = 'You do not have Download access to this book.'; s.className = 'form-status show err'; return; }
    var fname = b.title.replace(/[^A-Za-z0-9 _-]/g, '').trim().slice(0, 80) || 'book';
    var r = await sb.storage.from('book-files').createSignedUrl(b.id + '/download.pdf', 60, { download: fname + '.pdf' });
    btn.disabled = false;
    if (r.error || !r.data || !r.data.signedUrl) { s.textContent = 'The download could not be started. You may not have access, or the file is missing.'; s.className = 'form-status show err'; return; }
    s.textContent = 'Your download is starting. The link works for 60 seconds.'; s.className = 'form-status show ok';
    var a = document.createElement('a'); a.href = r.data.signedUrl; a.rel = 'noopener'; a.download = fname + '.pdf'; document.body.appendChild(a); a.click(); a.remove();
  }
})();
