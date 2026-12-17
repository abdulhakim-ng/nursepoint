/* NursePoint Academy - Phase 4: My Books (access list, reading progress and purchase history). Own rows only (RLS). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el;
  function cell(tr, label, text) { var td = el('td', text); td.setAttribute('data-label', label); tr.appendChild(td); return td; }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg');
    try {
      var g = await NP.studentGuard(m, 'my-books.html'); if (!g) return; var sb = g.sb;
      var ar = await sb.from('book_access').select('id,book_id,access_type,status,source,granted_at,expires_at,books(id,title,author,cover_image_path,applies_to_all,department_id,departments(name,slug))').order('granted_at', { ascending: false });
      var pr = await sb.from('book_purchases').select('id,purchase_type,amount,currency,payment_status,access_status,transaction_reference,purchased_at,books(title)').order('purchased_at', { ascending: false });
      var hr = await sb.from('reading_history').select('book_id,last_page,page_count,last_read_at');
      if (ar.error || pr.error) { m.textContent = 'Your books could not be loaded. Please refresh the page.'; return; }
      m.hidden = true; $('#mybooks').hidden = false;
      var hist = {}; (hr.data || []).forEach(function (h) { hist[h.book_id] = h; });
      var byBook = {}; (ar.data || []).forEach(function (a) { var k = a.book_id; (byBook[k] = byBook[k] || { book: a.books, items: [] }).items.push(a); });
      var list = $('#mb-list'); list.textContent = ''; var ids = Object.keys(byBook);
      $('#mb-empty').hidden = ids.length > 0;
      ids.forEach(function (id) {
        var e = byBook[id], card = el('article', null, 'book-card mybook'), b = e.book;
        if (!b) { card.appendChild(el('h3', 'A book that is no longer available')); }
        else { card.appendChild(NP.cover(b)); card.appendChild(el('h3', b.title)); card.appendChild(el('p', b.author, 'book-meta')); }
        e.items.forEach(function (a) {
          var active = a.status === 'active' && (!a.expires_at || new Date(a.expires_at) > new Date());
          var line = el('p', null, 'access-line'); line.appendChild(el('span', NP.ACCESS_TYPE[a.access_type] + ': ')); line.appendChild(NP.pill(active ? 'Active' : (a.status === 'revoked' ? 'Revoked' : 'Expired'), active ? 'active' : 'cancelled')); card.appendChild(line);
        });
        if (hist[id]) card.appendChild(el('p', 'Last read: page ' + hist[id].last_page + (hist[id].page_count ? ' of ' + hist[id].page_count : '') + ' (' + NP.fmtDate(hist[id].last_read_at) + ')', 'hint'));
        var act = el('div', null, 'book-actions'), l = el('a', 'Open', 'btn btn-sm read'); l.href = 'book.html?id=' + encodeURIComponent(id); act.appendChild(l); card.appendChild(act);
        list.appendChild(card);
      });
      var body = $('#ph-body'); body.textContent = ''; $('#ph-empty').hidden = (pr.data || []).length > 0; $('#ph-table').hidden = (pr.data || []).length === 0;
      (pr.data || []).forEach(function (p) {
        var tr = el('tr'); cell(tr, 'Date', NP.fmtDate(p.purchased_at)); cell(tr, 'Book', p.books ? p.books.title : '—'); cell(tr, 'Type', NP.ACCESS_TYPE[p.purchase_type]);
        cell(tr, 'Amount', p.currency + ' ' + Number(p.amount).toLocaleString()); cell(tr, 'Payment', NP.PAY_STATUS[p.payment_status] || p.payment_status); cell(tr, 'Access', p.access_status === 'granted' ? 'Granted' : (p.access_status === 'revoked' ? 'Revoked' : 'Pending'));
        cell(tr, 'Reference', p.transaction_reference || '—'); body.appendChild(tr);
      });
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
