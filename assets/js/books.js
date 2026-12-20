/* NursePoint Academy - Phase 4: student bookstore (books.html) and the Featured Books strip on the home page.
   Only books the database lets this person see (RLS) are returned. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, access = {}, all = [], term = '';
  function render() {
    var grid = $('#book-grid'); if (!grid) return;
    var t = ($('#book-search').value || '').trim().toLowerCase(), d = $('#book-dept').value, s = $('#book-subject').value;
    var list = all.filter(function (b) {
      var okD = d === 'all' || b.applies_to_all || (b.departments && b.departments.slug === d);
      var okS = !s || b.subject === s;
      var okQ = !t || (b.title + ' ' + b.author).toLowerCase().indexOf(t) > -1;
      return okD && okS && okQ;
    });
    grid.textContent = ''; list.forEach(function (b) { grid.appendChild(NP.bookCard(b, access)); });
    $('#book-count').textContent = list.length + (list.length === 1 ? ' book' : ' books');
    $('#book-empty').hidden = list.length > 0;
  }
  function fillSubjects() {
    var sel = $('#book-subject'), seen = {};
    all.forEach(function (b) { if (b.subject && !seen[b.subject]) { seen[b.subject] = 1; } });
    Object.keys(seen).sort().forEach(function (s) { var o = el('option', s); o.value = s; sel.appendChild(o); });
  }
  async function home() {
    var track = $('#featured-books'); if (!track) return;
    var prob = NP.configProblem(), c = NP.client(), u = !prob && c ? await NP.currentUser() : null, msg = $('#featured-msg');
    track.textContent = '';
    if (!u) { if (msg) { msg.textContent = 'Log in or register to see the books available for your department.'; msg.hidden = false; } return; }
    var r = await c.from('books').select(NP.BOOK_COLS).eq('kind', 'book').eq('featured', true).order('updated_at', { ascending: false }).limit(10), acc = await NP.loadAccess(c);
    if (r.error || !r.data || !r.data.length) { if (msg) { msg.textContent = r.error ? 'Books could not be loaded right now.' : 'No featured books yet.'; msg.hidden = false; } return; }
    if (msg) msg.hidden = true; r.data.forEach(function (b) { track.appendChild(NP.bookCard(b, acc)); });
    track.dispatchEvent(new Event('scroll'));
  }
  document.addEventListener('DOMContentLoaded', async function () {
    if ($('#featured-books')) { home(); }
    var grid = $('#book-grid'); if (!grid) return;
    var m = $('#guard-msg'), p = new URLSearchParams(location.search), pd = p.get('dept');
    try {
      var g = await NP.readerGuard(m, 'books.html'); if (!g) return; sb = g.sb;
      var r = await sb.from('books').select(NP.BOOK_COLS).eq('kind', 'book').order('title', { ascending: true });
      if (r.error) { m.textContent = 'Books could not be loaded. Please refresh the page.'; return; }
      all = r.data || []; access = await NP.loadAccess(sb);
      m.hidden = true; $('#store').hidden = false; fillSubjects();
      if (pd && $('#book-dept option[value="' + pd.replace(/[^a-z-]/g, '') + '"]')) $('#book-dept').value = pd;
      else if (!g.admin && g.profile && g.profile.department_id) { /* default view = everything the student may see (own department + all departments) */ }
      ['input', 'change'].forEach(function (ev) { ['#book-search', '#book-dept', '#book-subject'].forEach(function (s) { $(s).addEventListener(ev, render); }); });
      render();
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
