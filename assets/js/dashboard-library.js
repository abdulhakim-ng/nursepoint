/* NursePoint Academy - Phase 7: "Recently viewed" and "Bookmarks" cards on the student dashboard (own rows only, RLS). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el;
  function item(b) { var li = el('li'), a = el('a', b.title); a.href = NP.readUrl(b); li.appendChild(a); li.appendChild(el('span', ' (' + NP.KIND_LABEL[b.kind] + ')', 'hint')); return li; }
  document.addEventListener('DOMContentLoaded', async function () {
    var box = $('#lib-recent'); if (!box) return;
    try {
      var sb = NP.client(), u = sb ? await NP.currentUser() : null; if (!u) return;
      var h = await sb.from('reading_history').select('book_id,last_read_at,books(id,title,kind)').order('last_read_at', { ascending: false }).limit(5);
      var k = await sb.from('resource_bookmarks').select('book_id,created_at,books(id,title,kind)').order('created_at', { ascending: false }).limit(5);
      function fill(listId, emptyId, rows) { var ul = $('#' + listId); ul.textContent = ''; var good = (rows || []).filter(function (x) { return x.books; }); $('#' + emptyId).hidden = good.length > 0; good.forEach(function (x) { ul.appendChild(item(x.books)); }); }
      if (h.error || k.error) { $('#lib-note').textContent = 'Your library information could not be loaded.'; $('#lib-note').hidden = false; return; }
      fill('lib-recent', 'lib-recent-empty', h.data); fill('lib-marks', 'lib-marks-empty', k.data);
    } catch (e) { $('#lib-note').textContent = 'Your library information could not be loaded.'; $('#lib-note').hidden = false; }
  });
})();
