/* NursePoint Academy - Phase 7: online Study Guide reader (guide.html?id=...). Content comes from study_guide_content,
   which the database only returns to people with Read Online access (RLS). Everything is inserted as plain text. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  var SECTIONS = [['learning_objectives', 'Learning objectives', 'list'], ['key_concepts', 'Key concepts', 'text'], ['definitions', 'Important definitions', 'list'],
    ['summary_notes', 'Summary notes', 'text'], ['revision_points', 'Revision points', 'list'], ['practice_questions', 'Practice questions', 'olist'], ['recommended_reading', 'Recommended reading', 'text']];
  function section(box, title, text, kind) {
    if (!text) return; var s = el('section', null, 'card guide-sec'); s.appendChild(el('h3', title));
    if (kind === 'text') { s.appendChild(el('p', text)).style.whiteSpace = 'pre-wrap'; }
    else { var ul = el(kind === 'olist' ? 'ol' : 'ul'); text.split(/\r?\n/).map(function (x) { return x.trim(); }).filter(Boolean).forEach(function (x) { ul.appendChild(el('li', x)); }); s.appendChild(ul); }
    box.appendChild(s);
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'), id = new URLSearchParams(location.search).get('id');
    try {
      if (!id || !UUID.test(id)) { m.textContent = 'This study guide link is not valid.'; return; }
      var g = await NP.readerGuard(m, 'study-guides.html'); if (!g) return; var sb = g.sb;
      var r = await sb.from('books').select(NP.BOOK_COLS).eq('id', id).eq('kind', 'study_guide').maybeSingle();
      if (r.error) { m.textContent = 'The study guide could not be loaded. Please try again.'; return; }
      if (!r.data) { m.textContent = 'This study guide was not found or is not available to you.'; return; }
      var b = r.data; m.hidden = true; $('#guide').hidden = false; document.title = b.title + ' | NursePoint Academy';
      $('#gd-title').textContent = b.title; $('#gd-meta').textContent = [b.author, NP.bookDept(b), b.subject, b.topic].filter(Boolean).join(' • ');
      $('#gd-details').href = 'book.html?id=' + encodeURIComponent(b.id);
      var ok = g.admin || (await sb.rpc('book_access_allowed', { p_book_id: id, p_mode: 'read_online' })).data === true;
      if (!ok) { $('#gd-deny').hidden = false; $('#gd-deny a').href = 'book.html?id=' + encodeURIComponent(b.id); return; }
      var c = await sb.from('study_guide_content').select('*').eq('book_id', id).maybeSingle(), box = $('#gd-body'); box.textContent = '';
      if (c.error || !c.data) { $('#gd-deny').hidden = false; $('#gd-deny a').href = 'book.html?id=' + encodeURIComponent(b.id); return; }
      if (b.description) section(box, 'About this guide', b.description, 'text');
      SECTIONS.forEach(function (x) { section(box, x[1], c.data[x[0]], x[2]); });
      if (!g.admin) {
        sb.rpc('record_guide_view', { p_book_id: id });                                   // "recently viewed"
        var br = await sb.from('resource_bookmarks').select('book_id').eq('book_id', id), on = !!(br.data && br.data.length), bt = $('#gd-bm'); bt.hidden = false;
        var paint = function () { bt.textContent = on ? '★ Bookmarked' : '☆ Bookmark'; bt.setAttribute('aria-pressed', on ? 'true' : 'false'); }; paint();
        bt.addEventListener('click', async function () { var t = await sb.rpc('toggle_resource_bookmark', { p_book_id: id }); if (!t.error) { on = !!t.data; paint(); } });
      }
      if (b.pdf_size_bytes && NP.canUse(b, await NP.loadAccess(sb), 'download')) {
        var d = $('#gd-dl'); d.hidden = false;
        d.addEventListener('click', async function () {
          var s = $('#gd-status'), a = await sb.rpc('book_access_allowed', { p_book_id: id, p_mode: 'download' });
          if (a.data !== true) { s.textContent = 'You do not have Download access.'; s.className = 'form-status show err'; return; }
          var u = await sb.storage.from('book-files').createSignedUrl(id + '/download.pdf', 60, { download: (b.title.replace(/[^A-Za-z0-9 _-]/g, '').trim().slice(0, 80) || 'guide') + '.pdf' });
          if (u.error || !u.data) { s.textContent = 'The download could not be started.'; s.className = 'form-status show err'; return; }
          var l = document.createElement('a'); l.href = u.data.signedUrl; l.rel = 'noopener'; document.body.appendChild(l); l.click(); l.remove();
        });
      }
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
