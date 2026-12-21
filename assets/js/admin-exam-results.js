/* NursePoint Academy - Stage 2: admin results dashboard (filters, statistics, CSV export, release control, audited corrections).
   Convenience UI only: every figure and every permission comes from the database (migration 0017). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, bySlug = {}, exams = {}, rows = [], acctx = null, courses = {};
  function msg(t, ok) { var s = $('#xr-msg'); s.textContent = t; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !t; }
  var SLABEL = { pass: 'Pass', fail: 'Fail', absent: 'Absent', not_started: 'Not started', in_progress: 'In progress' };
  function filters() {
    var slug = $('#xr-dept').value, av = acctx && slug ? acctx.value() : {};
    return { p_exam: $('#xr-exam').value || null, p_department: slug && bySlug[slug] ? bySlug[slug].id : null, p_programme: av.programme_id || null, p_level: av.level_id || null, p_semester: av.semester_id || null, p_course: $('#xr-course').value || null, p_status: $('#xr-status').value || null };
  }
  async function loadStats() {
    var id = $('#xr-exam').value, box = $('#xr-ctl'); box.hidden = !id; $('#xr-stats').hidden = !id; if (!id) return;
    var r = await sb.rpc('admin_exam_result_stats', { p_exam: id }); if (r.error) { msg(NP.examError(r.error), false); return; } var s = r.data;
    [['eligible', s.eligible], ['completed', s.completed], ['absent', s.absent == null ? '-' : s.absent], ['passed', s.passed], ['failed', s.failed], ['rate', s.pass_rate == null ? '-' : s.pass_rate + '%'], ['avg', s.average == null ? '-' : s.average + '%'], ['high', s.highest == null ? '-' : s.highest + '%'], ['low', s.lowest == null ? '-' : s.lowest + '%']].forEach(function (a) { $('#st-' + a[0]).textContent = a[1]; });
    $('#xr-rel').textContent = (s.released ? 'Results are RELEASED to students.' : (s.results_hold ? 'Results are on HOLD.' : 'Results are not released yet.')) + ' Release time: ' + NP.fmtDT(s.release_at) + '. Exam phase: ' + s.phase + '.';
    $('#xr-release-at').value = NP.toLocalInput(s.release_at); $('#xr-hold').textContent = s.results_hold ? 'Remove hold' : 'Hold results'; $('#xr-hold').setAttribute('data-hold', s.results_hold ? '1' : '0');
    var dist = $('#xr-dist'); dist.textContent = ''; Object.keys(s.distribution).forEach(function (k) { dist.appendChild(el('span', k + '%: ' + s.distribution[k], 'chip')); });
  }
  function cell(tr, label, text) { var td = el('td', text); td.setAttribute('data-label', label); tr.appendChild(td); return td; }
  async function loadRows() {
    var r = await sb.rpc('admin_exam_results', filters()); var body = $('#xr-body'); body.textContent = '';
    if (r.error) { $('#xr-count').textContent = 'Could not load results.'; rows = []; return; } rows = r.data || [];
    $('#xr-count').textContent = rows.length + (rows.length === 1 ? ' student' : ' students'); $('#xr-empty').hidden = rows.length > 0; $('#xr-csv').disabled = rows.length === 0;
    rows.forEach(function (x) {
      var tr = el('tr'); cell(tr, 'Student', x.student_name + ' (' + x.email + ')'); cell(tr, 'Examination', x.exam_title); cell(tr, 'Courses', x.courses.join(', '));
      var has = x.score != null; cell(tr, 'Score', has ? x.score + ' / ' + x.total_marks : '-'); cell(tr, 'Percentage', has ? x.percentage + '%' : '-'); cell(tr, 'Result', SLABEL[x.status] + (x.corrected ? ' (corrected)' : ''));
      cell(tr, 'Attempts', String(x.attempts_count)); cell(tr, 'Tab switches', x.focus_losses ? String(x.focus_losses) : '0');
      var ta = el('td'); ta.setAttribute('data-label', ''); if (has) { var b = el('button', 'Correct', 'btn btn-outline btn-sm'); b.type = 'button'; b.setAttribute('aria-label', 'Correct result of ' + x.student_name); b.addEventListener('click', function () { correct(x); }); ta.appendChild(b); }
      tr.appendChild(ta); body.appendChild(tr);
    });
  }
  async function correct(x) {
    var v = window.prompt('New score for ' + x.student_name + ' (0 to ' + x.total_marks + '). Current: ' + x.score + '.'); if (v == null || v === '') return; var n = Number(v);
    if (!isFinite(n)) { msg('That is not a valid number.', false); return; } var why = window.prompt('Reason for this correction (required, recorded with your name and the previous score):'); if (!why) return;
    var r = await sb.rpc('admin_correct_result', { p_exam: x.exam_id, p_student: x.student_id, p_new_score: n, p_reason: why }); if (r.error) { msg(NP.examError(r.error), false); return; }
    msg('Result corrected. The previous value and your reason were recorded.', true); await refresh();
  }
  function csvCell(v) { var s = v == null ? '' : String(v); if (/^[=+\-@\t\r]/.test(s)) s = "'" + s; return '"' + s.replace(/"/g, '""') + '"'; }
  function exportCsv() {
    var head = ['Examination', 'Student', 'Email', 'Courses', 'Score', 'Total marks', 'Percentage', 'Result', 'Corrected', 'Attempts', 'Tab switches'];
    var lines = [head.map(csvCell).join(',')]; rows.forEach(function (x) { lines.push([x.exam_title, x.student_name, x.email, x.courses.join('; '), x.score == null ? '' : x.score, x.total_marks, x.percentage == null ? '' : x.percentage, SLABEL[x.status], x.corrected ? 'yes' : 'no', x.attempts_count, x.focus_losses].map(csvCell).join(',')); });
    var blob = new Blob(['\ufeff' + lines.join('\r\n')], { type: 'text/csv;charset=utf-8' }), a = el('a'); a.href = URL.createObjectURL(blob); a.download = 'exam-results.csv'; document.body.appendChild(a); a.click(); setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 500);
  }
  async function showAttempts() {
    var id = $('#xr-exam').value; if (!id) return; var r = await sb.rpc('admin_exam_attempts', { p_exam: id }); var box = $('#xr-extra'); box.textContent = ''; box.hidden = false;
    box.appendChild(el('h4', 'Attempt history')); if (!(r.data || []).length) box.appendChild(el('p', 'No attempts yet.', 'hint'));
    (r.data || []).forEach(function (a) { box.appendChild(el('p', a.student_name + ' - attempt ' + a.attempt_no + ' (' + a.window + ' window) - ' + a.status + ' - ' + (a.score == null ? 'not marked' : a.score + ' (' + a.percentage + '%)') + ' - tab switches: ' + a.focus_losses, 'book-meta')); });
  }
  async function showCorrections() {
    var id = $('#xr-exam').value; if (!id) return; var r = await sb.rpc('admin_result_corrections', { p_exam: id }); var box = $('#xr-extra'); box.textContent = ''; box.hidden = false;
    box.appendChild(el('h4', 'Correction history')); if (!(r.data || []).length) box.appendChild(el('p', 'No corrections have been made.', 'hint'));
    (r.data || []).forEach(function (c) { box.appendChild(el('p', NP.fmtDate(c.at) + ' - ' + c.admin + ' changed ' + c.student_name + ' from ' + c.previous_score + ' to ' + c.new_score + '. Reason: ' + c.reason, 'book-meta')); });
  }
  async function refresh() { $('#xr-extra').hidden = true; await loadStats(); await loadRows(); }
  async function releaseNow() { if (!window.confirm('Release these results to students now?')) return; var r = await sb.rpc('admin_release_results_now', { p_exam: $('#xr-exam').value }); if (r.error) { msg(NP.examError(r.error), false); return; } msg('Results released to students.', true); await refresh(); }
  async function toggleHold() { var hold = $('#xr-hold').getAttribute('data-hold') !== '1'; var r = await sb.rpc('admin_set_result_release', { p_exam: $('#xr-exam').value, p_release_at: null, p_hold: hold }); if (r.error) { msg(NP.examError(r.error), false); return; } msg(hold ? 'Results are on hold.' : 'Hold removed.', true); await refresh(); }
  async function reschedule() {
    var v = NP.fromLocalInput($('#xr-release-at').value); if (!v) { msg('Choose the new release date and time.', false); return; }
    var r = await sb.rpc('admin_set_result_release', { p_exam: $('#xr-exam').value, p_release_at: v, p_hold: null }); if (r.error) { msg(NP.examError(r.error) + (r.error.code === '23514' ? ' The release time must be after the examination and its late-start window end.' : ''), false); return; } msg('Release time saved.', true); await refresh();
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#admin-xr')) return;
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb;
      var dr = await sb.from('departments').select('id,name,slug').order('name'); (dr.data || []).forEach(function (d) { bySlug[d.slug] = d; });
      var er = await sb.from('exams').select('id,title,status,start_at').order('start_at', { ascending: false }); (er.data || []).forEach(function (x) { exams[x.id] = x; var o = el('option', x.title + (x.status === 'draft' ? ' (draft)' : x.status === 'cancelled' ? ' (cancelled)' : '')); o.value = x.id; $('#xr-exam').appendChild(o); });
      var cr = await sb.from('courses').select('id,code,title').order('title'); (cr.data || []).forEach(function (c) { courses[c.id] = c; var o = el('option', (c.code ? c.code + ' - ' : '') + c.title); o.value = c.id; $('#xr-course').appendChild(o); });
      var cat = NP.academic ? await NP.academic.load(sb) : null;
      if (cat) { acctx = NP.academic.bind({ cat: cat, dept: function () { return $('#xr-dept').value; }, prog: $('#xr-prog'), level: $('#xr-alevel'), sem: $('#xr-sem'), note: $('#xr-acad-note'), optional: true }); $('#xr-dept').addEventListener('change', function () { acctx.refresh(); }); ['xr-prog', 'xr-alevel', 'xr-sem'].forEach(function (i) { $('#' + i).addEventListener('change', loadRows); }); }
      else NP.academic && NP.academic.hideAll({ prog: $('#xr-prog'), level: $('#xr-alevel'), sem: $('#xr-sem') });
      var pre = new URLSearchParams(location.search).get('exam'); if (pre && exams[pre]) $('#xr-exam').value = pre;
      m.hidden = true; $('#admin-xr').hidden = false; await refresh();
      ['xr-exam'].forEach(function (i) { $('#' + i).addEventListener('change', refresh); }); ['xr-dept', 'xr-course', 'xr-status'].forEach(function (i) { $('#' + i).addEventListener('change', loadRows); });
      $('#xr-csv').addEventListener('click', exportCsv); $('#xr-attempts').addEventListener('click', showAttempts); $('#xr-corr').addEventListener('click', showCorrections);
      $('#xr-releasenow').addEventListener('click', releaseNow); $('#xr-hold').addEventListener('click', toggleHold); $('#xr-save-release').addEventListener('click', reschedule);
    } catch (e) { if (window.console) console.error(e); m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
