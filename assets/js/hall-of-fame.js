/* NursePoint Academy - Stage 3: PUBLIC Hall of Fame. Ranking, privacy and publication are decided by the database (hall_of_fame); this page only displays them. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, filtersSet = false;
  function opt(sel, v, t) { var o = el('option', t); o.value = v; sel.appendChild(o); }
  function fillFilters(f) {
    var cur = { d: $('#hf-dept').value, p: $('#hf-prog').value, l: $('#hf-level').value, e: $('#hf-exam').value };
    [['#hf-dept', 'All departments', f.departments], ['#hf-prog', 'All programmes', f.programmes], ['#hf-level', 'All levels', f.levels], ['#hf-exam', 'All examinations', f.exams.map(function (x) { return { id: x.id, name: x.title }; })]].forEach(function (a) {
      var s = $(a[0]); s.textContent = ''; opt(s, '', a[1]); (a[2] || []).forEach(function (x) { opt(s, x.id, x.name); });
    });
    $('#hf-dept').value = cur.d; $('#hf-prog').value = cur.p; $('#hf-level').value = cur.l; $('#hf-exam').value = cur.e;
  }
  function render(data) {
    var box = $('#hf-list'); box.textContent = ''; var exams = data.exams || [];
    $('#hf-empty').hidden = exams.length > 0;
    exams.forEach(function (e) {
      var c = el('section', null, 'card hof-card'); c.appendChild(el('h3', e.title));
      c.appendChild(el('p', 'Examination date: ' + NP.fmtDay(e.exam_date) + ' · Top ' + e.top_n, 'book-meta'));
      var tb = el('table', null, 'tbl hof-tbl'); tb.setAttribute('aria-label', 'Hall of Fame - ' + e.title);
      var th = el('thead'), hr = el('tr'); ['Rank', 'Student', 'Programme', 'Department', 'Level', 'Score', 'Result'].forEach(function (h) { var x = el('th', h); x.scope = 'col'; hr.appendChild(x); }); th.appendChild(hr); tb.appendChild(th);
      var body = el('tbody'); e.entries.forEach(function (r) {
        var tr = el('tr', null, r.rank <= 3 ? 'hof-top hof-r' + r.rank : '');
        NP.cell(tr, 'Rank', r.rank === 1 ? '🥇 1' : r.rank === 2 ? '🥈 2' : r.rank === 3 ? '🥉 3' : String(r.rank)).className = 'hof-rank';
        NP.cell(tr, 'Student', r.name); NP.cell(tr, 'Programme', r.programme || '-'); NP.cell(tr, 'Department', r.department || '-'); NP.cell(tr, 'Level', r.level || '-');
        NP.cell(tr, 'Score', r.score + ' / ' + r.total_marks); NP.cell(tr, 'Result', r.percentage + '%'); body.appendChild(tr);
      }); tb.appendChild(body); c.appendChild(tb); box.appendChild(c);
    });
  }
  async function load() {
    var a = { p_department: $('#hf-dept').value || null, p_programme: $('#hf-prog').value || null, p_level: $('#hf-level').value || null, p_exam: $('#hf-exam').value || null };
    var r = await sb.rpc('hall_of_fame', a); if (r.error) { var e = $('#hf-error'); e.textContent = 'The Hall of Fame could not be loaded. Please try again.'; e.hidden = false; return; }
    $('#hf-error').hidden = true; if (!filtersSet) { fillFilters(r.data.filters); filtersSet = true; } render(r.data);
  }
  document.addEventListener('DOMContentLoaded', function () {
    if (!$('#hf-list')) return; sb = NP.client();
    if (NP.configProblem() || !sb) { var e = $('#hf-error'); e.textContent = NP.configProblem() || 'The Hall of Fame is unavailable right now.'; e.hidden = false; return; }
    ['#hf-dept', '#hf-prog', '#hf-level', '#hf-exam'].forEach(function (s) { $(s).addEventListener('change', load); });
    $('#hf-reset').addEventListener('click', function () { ['#hf-dept', '#hf-prog', '#hf-level', '#hf-exam'].forEach(function (s) { $(s).value = ''; }); load(); });
    load();
  });
})();
