/* NursePoint Academy - Stage 3: admin Hall of Fame management (enable, top N, name visibility, preview, publish, display names).
   Scores cannot be changed here; corrections stay in Exam Results (audited). The database enforces every rule (migration 0020). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null;
  function msg(t, ok) { var s = $('#ah-msg'); s.textContent = t; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !t; }
  var MODES = { anonymous: 'Anonymous identifiers (most private)', display: 'Approved display names', full: 'Full student names' };
  async function save(x, f, publish) {
    var n = f.top.value.trim(); if (!/^\d+$/.test(n) || Number(n) < 1 || Number(n) > 100) { msg('The number of top students must be a whole number from 1 to 100.', false); return; }
    var pub = publish == null ? f.pub.checked : publish;
    var r = await sb.rpc('admin_set_exam_hof', { p_exam: x.exam_id, p_enabled: f.en.checked, p_top_n: Number(n), p_name_mode: f.mode.value, p_published: pub }); if (r.error) { msg(NP.certError(r.error), false); return; }
    msg('Hall of Fame settings saved for "' + x.title + '".' + (pub ? ' It is PUBLISHED.' : ' It is not published.'), true); load();
  }
  function row(x) {
    var tr = el('tr'), f = {}; NP.cell(tr, 'Examination', x.title); NP.cell(tr, 'Results', x.released ? 'Released' : 'Not released'); NP.cell(tr, 'Passed', String(x.passed));
    var a = NP.cell(tr, 'Enabled', ''); f.en = el('input'); f.en.type = 'checkbox'; f.en.checked = x.enabled; f.en.setAttribute('aria-label', 'Hall of Fame enabled for ' + x.title); a.appendChild(f.en);
    var b = NP.cell(tr, 'Top students', ''); f.top = el('input'); f.top.type = 'text'; f.top.inputMode = 'numeric'; f.top.size = 3; f.top.value = x.top_n; f.top.setAttribute('aria-label', 'Number of top students for ' + x.title); b.appendChild(f.top);
    var c = NP.cell(tr, 'Names shown', ''); f.mode = el('select'); Object.keys(MODES).forEach(function (k) { var o = el('option', MODES[k]); o.value = k; f.mode.appendChild(o); }); f.mode.value = x.name_mode; f.mode.setAttribute('aria-label', 'Name visibility for ' + x.title); c.appendChild(f.mode);
    var d = NP.cell(tr, 'Published', ''); f.pub = el('input'); f.pub.type = 'checkbox'; f.pub.checked = x.published; f.pub.setAttribute('aria-label', 'Published for ' + x.title); d.appendChild(f.pub);
    var t = NP.cell(tr, 'Actions', ''); [['Save', function () { save(x, f); }, 'btn btn-navy btn-sm'], ['Preview', function () { preview(x.exam_id); }, 'btn btn-outline btn-sm'], ['Unpublish', function () { f.pub.checked = false; save(x, f, false); }, 'btn btn-outline btn-sm']].forEach(function (p) { var bt = el('button', p[0], p[2]); bt.type = 'button'; bt.addEventListener('click', p[1]); if (p[0] === 'Unpublish') bt.hidden = !x.published; t.appendChild(bt); });
    return tr;
  }
  async function saveName(e, inp, hid) {
    var r = await sb.rpc('admin_set_hof_profile', { p_student: e.student_id, p_display_name: inp.value.trim() || null, p_hidden: hid.checked }); if (r.error) { msg(NP.certError(r.error), false); return; } msg('Saved for ' + e.full_name + '.', true); preview(current);
  }
  var current = null;
  async function preview(id) {
    current = id; var r = await sb.rpc('admin_hall_of_fame_preview', { p_exam: id }); if (r.error) { msg(NP.certError(r.error), false); return; } var p = r.data;
    $('#ah-prev-title').textContent = 'Preview - ' + p.title; $('#ah-prev-note').textContent = 'This is what visitors would see (' + MODES[p.name_mode] + '). ' + (p.published ? 'Currently PUBLISHED' : 'Not published') + (p.released ? '' : '; results are not released yet, so nothing is shown publicly until release.');
    var body = $('#ah-pbody'); body.textContent = ''; $('#ah-prev').hidden = false;
    p.entries.forEach(function (e) {
      var tr = el('tr'); NP.cell(tr, 'Rank', String(e.rank)); NP.cell(tr, 'Shown publicly as', e.public_name); NP.cell(tr, 'Real name (admin only)', e.full_name); NP.cell(tr, 'Programme', e.programme || '-'); NP.cell(tr, 'Score', e.score + ' (' + e.percentage + '%)');
      var td = NP.cell(tr, 'Display name', ''), inp = el('input'); inp.type = 'text'; inp.maxLength = 60; inp.value = e.display_name || ''; inp.setAttribute('aria-label', 'Display name for ' + e.full_name); td.appendChild(inp);
      var tdh = NP.cell(tr, 'Hide', ''), hid = el('input'); hid.type = 'checkbox'; hid.setAttribute('aria-label', 'Hide ' + e.full_name); tdh.appendChild(hid);
      var tds = NP.cell(tr, '', ''), sv = el('button', 'Save name', 'btn btn-outline btn-sm'); sv.type = 'button'; sv.addEventListener('click', function () { saveName(e, inp, hid); }); tds.appendChild(sv); body.appendChild(tr);
    }); $('#ah-pempty').hidden = p.entries.length > 0; $('#ah-prev').scrollIntoView({ behavior: 'smooth' });
  }
  async function load() {
    var r = await sb.rpc('admin_hof_overview'); if (r.error) { msg(NP.certError(r.error), false); return; } var body = $('#ah-body'); body.textContent = ''; (r.data || []).forEach(function (x) { body.appendChild(row(x)); }); $('#ah-empty').hidden = (r.data || []).length > 0;
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#admin-ah')) return;
    try { var g = await NP.adminGuard(m); if (!g) return; sb = g.sb; m.hidden = true; $('#admin-ah').hidden = false; load(); } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
