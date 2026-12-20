/* NursePoint Academy - Phase 7: student Lecture Notes (lecture-notes.html) and Study Guides (study-guides.html) catalogue.
   Display + filtering only. Which items a student can see and open is decided by the database (RLS, book_access_allowed). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, KIND = 'lecture_note', all = [], access = {}, marks = {}, levelName = {}, semName = {};
  function bm() { return { has: function (id) { return !!marks[id]; }, toggle: toggle }; }
  async function toggle(b, btn) {
    btn.disabled = true; var r = await sb.rpc('toggle_resource_bookmark', { p_book_id: b.id }); btn.disabled = false;
    if (r.error) { $('#res-msg').textContent = 'The bookmark could not be changed. ' + NP.bookError(r.error); $('#res-msg').hidden = false; return; }
    if (r.data) marks[b.id] = true; else delete marks[b.id];
    btn.textContent = marks[b.id] ? '★ Bookmarked' : '☆ Bookmark'; btn.setAttribute('aria-pressed', marks[b.id] ? 'true' : 'false');
    if ($('#res-bm').checked) render();
  }
  function render() {
    var grid = $('#res-grid'), t = ($('#res-search').value || '').trim().toLowerCase(), d = $('#res-dept').value, c = $('#res-course').value, l = $('#res-level').value, s = $('#res-sem').value, onlyBm = $('#res-bm').checked;
    var list = all.filter(function (b) {
      if (d && !(d === 'all' ? b.applies_to_all : (b.applies_to_all || (b.departments && b.departments.slug === d)))) return false;
      if (c && b.course_id !== c) return false;
      if (l && levelName[b.academic_level_id] !== l) return false;
      if (s && semName[b.semester_id] !== s) return false;
      if (onlyBm && !marks[b.id]) return false;
      return !t || (b.title + ' ' + b.author + ' ' + b.subject + ' ' + b.topic).toLowerCase().indexOf(t) > -1;
    });
    grid.textContent = ''; list.forEach(function (b) { grid.appendChild(NP.bookCard(b, access, bm())); });
    $('#res-count').textContent = list.length + ' ' + (list.length === 1 ? NP.KIND_LABEL[KIND] : NP.KIND_LABEL[KIND] + 's');
    $('#res-empty').hidden = list.length > 0;
  }
  function fill(sel, pairs) { pairs.forEach(function (p) { var o = el('option', p[1]); o.value = p[0]; sel.appendChild(o); }); }
  document.addEventListener('DOMContentLoaded', async function () {
    var root = $('#res'); if (!root) return; KIND = root.getAttribute('data-kind'); var m = $('#guard-msg');
    try {
      var g = await NP.readerGuard(m, NP.listUrl(KIND)); if (!g) return; sb = g.sb;
      var r = await sb.from('books').select(NP.BOOK_COLS).eq('kind', KIND).order('title', { ascending: true });
      if (r.error) { m.textContent = 'This page could not be loaded. Please refresh.'; return; }
      all = r.data || []; access = await NP.loadAccess(sb);
      var br = await sb.from('resource_bookmarks').select('book_id'); (br.data || []).forEach(function (x) { marks[x.book_id] = true; });
      var cr = await sb.from('courses').select('id,code,title').order('title'); fill($('#res-course'), (cr.data || []).filter(function (c) { return all.some(function (b) { return b.course_id === c.id; }); }).map(function (c) { return [c.id, (c.code ? c.code + ' - ' : '') + c.title]; }));
      var cat = NP.academic ? await NP.academic.load(sb) : null, ln = {}, sn = {};
      (cat || []).forEach(function (p) { (p.levels || []).forEach(function (lv) { ln[lv.name] = 1; (lv.semesters || []).forEach(function (se) { sn[se.name] = 1; levelName[lv.id] = lv.name; semName[se.id] = se.name; }); levelName[lv.id] = lv.name; }); });
      fill($('#res-level'), Object.keys(ln).sort().map(function (x) { return [x, x]; })); fill($('#res-sem'), Object.keys(sn).sort().map(function (x) { return [x, x]; }));
      m.hidden = true; root.hidden = false;
      var p = new URLSearchParams(location.search).get('dept'); if (p && $('#res-dept option[value="' + p.replace(/[^a-z-]/g, '') + '"]')) $('#res-dept').value = p;
      ['input', 'change'].forEach(function (ev) { ['#res-search', '#res-dept', '#res-course', '#res-level', '#res-sem', '#res-bm'].forEach(function (s) { $(s).addEventListener(ev, render); }); });
      render();
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
