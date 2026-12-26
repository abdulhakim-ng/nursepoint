/* NursePoint Academy - Stage 2: admin Examinations (schedule, courses, eligibility, release time, publish/cancel).
   Convenience UI only. Validation, eligibility, timing and marking are enforced by the database (migrations 0016/0017). */
(function () {
  'use strict';
  var H = window.NP_AUTH_HANDLERS = window.NP_AUTH_HANDLERS || {};
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, bySlug = {}, byId = {}, courses = {}, pool = {}, page = 0, PAGE = 12, total = 0, editing = null, locked = false, acctx = null;
  function msg(id, t, ok) { var s = $('#' + id); s.textContent = t; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !t; }
  function cname(c) { return (c.code ? c.code + ' - ' : '') + c.title; }
  async function loadStats() {
    var out = {}; for (var s of ['draft', 'published', 'cancelled']) { var r = await sb.from('exams').select('id', { count: 'exact', head: true }).eq('status', s); out[s] = r.error ? '?' : (r.count || 0); }
    var a = await sb.from('exam_attempts').select('id', { count: 'exact', head: true });
    $('#xs-draft').textContent = out.draft; $('#xs-published').textContent = out.published; $('#xs-cancelled').textContent = out.cancelled; $('#xs-attempts').textContent = a.error ? '?' : (a.count || 0);
  }
  function phase(x) { var n = Date.now(), s = new Date(x.start_at).getTime(), e = new Date(x.end_at).getTime(), l = e + (x.late_window_enabled ? x.late_window_hours * 3600000 : 0); return n < s ? 'Upcoming' : n < e ? 'Open now' : n < l ? 'Late window' : 'Closed'; }
  async function act(fn, args, ok) { var r = await sb.rpc(fn, args); if (r.error) { msg('list-msg', NP.examError(r.error), false); return false; } msg('list-msg', ok, true); await loadStats(); await loadList(); return true; }
  async function loadList() {
    var st = $('#x-status-f').value, q = sb.from('exams').select('*', { count: 'exact' }).order('start_at', { ascending: false }).range(page * PAGE, page * PAGE + PAGE - 1);
    if (st) q = q.eq('status', st); var r = await q, body = $('#x-body'); body.textContent = '';
    if (r.error) { $('#x-count').textContent = 'Could not load examinations.'; return; }
    total = r.count || 0; $('#x-count').textContent = total + (total === 1 ? ' examination' : ' examinations'); $('#x-empty').hidden = r.data.length > 0;
    r.data.forEach(function (x) {
      var tr = el('tr'); var t = el('td'); t.setAttribute('data-label', 'Examination'); t.appendChild(el('strong', x.title)); t.appendChild(el('div', x.duration_minutes + ' min · ' + x.total_marks + ' marks · pass ' + x.pass_mark + '%', 'hint')); tr.appendChild(t);
      [['Scheduled', NP.fmtDate(x.start_at) + ' → ' + NP.fmtDate(x.end_at)], ['Results release', NP.fmtDate(x.release_at) + (x.results_hold ? ' (on hold)' : '')], ['Timing', x.status === 'published' ? phase(x) : '-']].forEach(function (a) { var td = el('td', a[1]); td.setAttribute('data-label', a[0]); tr.appendChild(td); });
      var ts = el('td'); ts.setAttribute('data-label', 'Status'); ts.appendChild(NP.pill(NP.EXSTATUS[x.status].split(' - ')[0], x.status === 'cancelled' ? 'archived' : x.status)); tr.appendChild(ts);
      var ta = el('td'); ta.setAttribute('data-label', ''); var box = el('div', null, 'row-actions');
      function btn(label, cls, fn) { var b = el('button', label, 'btn ' + cls + ' btn-sm'); b.type = 'button'; b.setAttribute('aria-label', label + ': ' + x.title); b.addEventListener('click', fn); box.appendChild(b); }
      btn('Edit', 'btn-outline', function () { showForm(x); });
      if (x.status === 'draft') btn('Publish', 'btn-green', function () { act('admin_set_exam_status', { p_id: x.id, p_status: 'published' }, 'Examination published. Eligible students can now see it.'); });
      if (x.status === 'published') { btn('Cancel exam', 'btn-danger', function () { if (window.confirm('Cancel this examination? Running attempts are closed and students can no longer start it.')) act('admin_set_exam_status', { p_id: x.id, p_status: 'cancelled' }, 'Examination cancelled.'); });
        btn('Extra attempt', 'btn-navy', function () { extra(x); }); }
      var a = el('a', 'Results', 'btn btn-outline btn-sm'); a.href = 'admin-exam-results.html?exam=' + encodeURIComponent(x.id); box.appendChild(a);
      ta.appendChild(box); tr.appendChild(ta); body.appendChild(tr);
    });
    var pages = Math.max(1, Math.ceil(total / PAGE)); $('#pg-info').textContent = 'Page ' + (page + 1) + ' of ' + pages; $('#pg-prev').disabled = page === 0; $('#pg-next').disabled = page + 1 >= pages;
  }
  async function extra(x) {
    var email = window.prompt('Student e-mail address to give an extra attempt for “' + x.title + '”:'); if (!email) return;
    var n = window.prompt('How many extra attempts (1-10)?', '1'); if (!n) return; var why = window.prompt('Reason (required, recorded in the audit log):'); if (!why) return;
    act('admin_grant_extra_attempt', { p_exam: x.id, p_student_email: email.trim(), p_extra: Number(n), p_reason: why }, 'Extra attempt granted.');
  }
  function courseRow(c) {
    var row = el('div', null, 'course-row'), s = el('select'); s.setAttribute('aria-label', 'Course'); var o0 = el('option', 'Choose a course'); o0.value = ''; s.appendChild(o0);
    Object.keys(courses).forEach(function (id) { var o = el('option', cname(courses[id])); o.value = id; s.appendChild(o); });
    var n = el('input'); n.type = 'text'; n.inputMode = 'numeric'; n.placeholder = 'Questions'; n.setAttribute('aria-label', 'Number of questions from this course'); n.size = 6;
    var hint = el('span', '', 'hint'); function upd() { hint.textContent = s.value ? ' (' + (pool[s.value] || 0) + ' exam questions available)' : ''; } s.addEventListener('change', upd);
    var rm = el('button', 'Remove', 'btn btn-outline btn-sm'); rm.type = 'button'; rm.addEventListener('click', function () { row.remove(); });
    if (c) { s.value = c.course_id; n.value = c.question_count; upd(); } row.appendChild(s); row.appendChild(n); row.appendChild(hint); row.appendChild(rm); return row;
  }
  function readCourses() { var out = []; $('#x-courses').querySelectorAll('.course-row').forEach(function (r) { var s = r.querySelector('select').value, n = r.querySelector('input').value.trim(); if (s || n) out.push({ course_id: s, question_count: /^\d+$/.test(n) ? Number(n) : 0 }); }); return out; }
  var relLocked = false;
  function setLocked(on) {
    locked = on; $('#x-locked').hidden = !on;
    ['x-dept', 'x-prog', 'x-alevel', 'x-sem', 'x-start', 'x-end', 'x-late', 'x-lateh', 'x-dur', 'x-marks', 'x-pass', 'x-attempts', 'x-rule', 'x-shq', 'x-sho', 'x-students', 'x-addcourse'].forEach(function (i) { var e = $('#' + i); if (e) e.disabled = on; });
    $('#x-courses').querySelectorAll('select,input,button').forEach(function (e) { e.disabled = on; });
  }
  async function showForm(x) {
    editing = x || null; $('#form-view').hidden = false; $('#list-view').hidden = true; $('#form-title').textContent = x ? 'Edit examination' : 'Add a new examination';
    var d = x || {}; $('#x-title').value = d.title || ''; $('#x-desc').value = d.description || ''; $('#x-instr').value = d.instructions || '';
    $('#x-dept').value = d.department_id && byId[d.department_id] ? byId[d.department_id].slug : '';
    if (acctx) { acctx.refresh(); $('#x-prog').value = d.programme_id || ''; $('#x-prog').dispatchEvent(new Event('change')); if (d.academic_level_id) { $('#x-alevel').value = d.academic_level_id; $('#x-alevel').dispatchEvent(new Event('change')); } if (d.semester_id) $('#x-sem').value = d.semester_id; }
    $('#x-start').value = NP.toLocalInput(d.start_at); $('#x-end').value = NP.toLocalInput(d.end_at); $('#x-late').checked = x ? !!d.late_window_enabled : true; $('#x-lateh').value = d.late_window_hours || 24;
    $('#x-dur').value = d.duration_minutes || 60; $('#x-marks').value = d.total_marks || 100; $('#x-pass').value = d.pass_mark || 50; $('#x-release').value = NP.toLocalInput(d.release_at); relLocked = !!(x && (x.status !== 'draft' || x.release_locked)); $('#x-release').disabled = relLocked; $('#x-release-locked').hidden = !relLocked;
    $('#x-attempts').value = d.max_attempts || 1; $('#x-rule').value = d.scoring_rule || 'best'; $('#x-shq').checked = x ? !!d.shuffle_questions : true; $('#x-sho').checked = x ? !!d.shuffle_options : true; $('#x-review').checked = !!d.show_review;
    var box = $('#x-courses'); box.textContent = ''; $('#x-students').value = '';
    var pr = await sb.rpc('admin_exam_question_pool'); pool = {}; (pr.data || []).forEach(function (p) { pool[p.course_id] = p.available; });
    if (x) {
      var cr = await sb.from('exam_courses').select('course_id,question_count').eq('exam_id', x.id); (cr.data || []).forEach(function (c) { box.appendChild(courseRow(c)); });
      var er = await sb.from('exam_eligibility').select('student_id').eq('exam_id', x.id);
      if (er.data && er.data.length) { var pr2 = await sb.from('profiles').select('id,email').in('id', er.data.map(function (e) { return e.student_id; })); $('#x-students').value = (pr2.data || []).map(function (p) { return p.email; }).join('\n'); }
      var at = await sb.from('exam_attempts').select('id', { count: 'exact', head: true }).eq('exam_id', x.id); setLocked(!!(at.count > 0));
    } else { box.appendChild(courseRow(null)); setLocked(false); }
    $('#btn-delete').hidden = !x || x.status !== 'draft'; var fs = $('#x-form .form-status'); fs.textContent = ''; fs.className = 'form-status'; $('#x-err').textContent = '';
    window.scrollTo(0, 0); $('#x-title').focus();
  }
  function showList() { $('#form-view').hidden = true; $('#list-view').hidden = false; editing = null; }
  function intv(id, lo, hi, name) { var v = $('#' + id).value.trim(), n = Number(v); if (!/^\d+$/.test(v) || n < lo || n > hi) return name + ' must be a whole number from ' + lo + ' to ' + hi + '.'; return ''; }
  H.exam = async function (form) {
    var fe = $('#x-err'); fe.textContent = '';
    var title = $('#x-title').value.trim(); if (title.length < 3) { fe.textContent = 'Write the examination title (at least 3 characters).'; return; }
    var start = NP.fromLocalInput($('#x-start').value), end = NP.fromLocalInput($('#x-end').value), rel = relLocked && editing ? editing.release_at : NP.fromLocalInput($('#x-release').value);
    if (!start || !end) { fe.textContent = 'Choose the scheduled start and closing date and time.'; return; } if (new Date(end) <= new Date(start)) { fe.textContent = 'The closing time must be after the start time.'; return; }
    if (!rel) { fe.textContent = 'Choose the result release date and time.'; return; }
    var errs = [intv('x-dur', 1, 600, 'Duration (minutes)'), intv('x-marks', 1, 10000, 'Total marks'), intv('x-pass', 1, 100, 'Pass mark'), intv('x-attempts', 1, 10, 'Attempts'), $('#x-late').checked ? intv('x-lateh', 1, 168, 'Late window (hours)') : ''].filter(Boolean);
    if (errs.length) { fe.textContent = errs[0]; return; }
    var lateMs = $('#x-late').checked ? Number($('#x-lateh').value) * 3600000 : 0;
    if (new Date(rel).getTime() < new Date(end).getTime() + lateMs) { fe.textContent = 'The result release time must be after the closing time' + (lateMs ? ' plus the late-start window.' : '.'); return; }
    var cs = readCourses(); if (!locked && (!cs.length || cs.some(function (c) { return !c.course_id || c.question_count < 1; }))) { fe.textContent = 'Choose at least one course and enter how many questions to take from each.'; return; }
    var emails = $('#x-students').value.split(/[\s,;]+/).map(function (s) { return s.trim(); }).filter(Boolean);
    var slug = $('#x-dept').value, p = { id: editing ? editing.id : null, title: title, description: $('#x-desc').value.trim(), instructions: $('#x-instr').value.trim(), department_id: slug && bySlug[slug] ? bySlug[slug].id : null,
      programme_id: null, academic_level_id: null, semester_id: null, start_at: start, end_at: end, late_window_enabled: $('#x-late').checked, late_window_hours: Number($('#x-lateh').value) || 24, duration_minutes: Number($('#x-dur').value),
      total_marks: Number($('#x-marks').value), pass_mark: Number($('#x-pass').value), release_at: rel, max_attempts: Number($('#x-attempts').value), scoring_rule: $('#x-rule').value,
      shuffle_questions: $('#x-shq').checked, shuffle_options: $('#x-sho').checked, show_review: $('#x-review').checked, courses: cs };
    if (!locked) p.student_emails = emails;
    if (acctx && slug) { var av = acctx.value(); p.programme_id = av.programme_id; p.academic_level_id = av.level_id; p.semester_id = av.semester_id; }
    var btn = $('button[type=submit]', form); btn.disabled = true; NP.setStatus(form, 'Saving…', 'ok'); var r = await sb.rpc('admin_save_exam', { p: p }); btn.disabled = false;
    if (r.error) { NP.setStatus(form, 'The examination could not be saved. ' + NP.examError(r.error) + (/ex_release|ex_times|ex_pass|ex_duration|ex_attempts|ex_late/.test(r.error.message || '') ? '' : ''), 'error'); return; }
    showList(); msg('list-msg', editing || p.id ? 'Examination saved.' : 'Examination saved as a draft. Publish it when you are ready.', true); await loadStats(); await loadList();
  };
  async function del() {
    if (!editing || !window.confirm('Delete this draft examination permanently?')) return; var r = await sb.rpc('admin_delete_exam', { p_id: editing.id });
    if (r.error) { NP.setStatus($('#x-form'), NP.examError(r.error), 'error'); return; } showList(); msg('list-msg', 'Examination deleted.', true); await loadStats(); await loadList();
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#admin-x')) return;
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb;
      var dr = await sb.from('departments').select('id,name,slug').order('name'); (dr.data || []).forEach(function (d) { bySlug[d.slug] = d; byId[d.id] = d; });
      var cr = await sb.from('courses').select('id,code,title').order('title'); (cr.data || []).forEach(function (c) { courses[c.id] = c; });
      var cat = NP.academic ? await NP.academic.load(sb) : null;
      if (cat) { acctx = NP.academic.bind({ cat: cat, dept: function () { return $('#x-dept').value; }, prog: $('#x-prog'), level: $('#x-alevel'), sem: $('#x-sem'), note: $('#x-acad-note'), optional: true }); $('#x-dept').addEventListener('change', function () { acctx.refresh(); }); }
      else NP.academic && NP.academic.hideAll({ prog: $('#x-prog'), level: $('#x-alevel'), sem: $('#x-sem') });
      m.hidden = true; $('#admin-x').hidden = false; await loadStats(); await loadList();
      $('#x-status-f').addEventListener('change', function () { page = 0; loadList(); });
      $('#pg-prev').addEventListener('click', function () { if (page > 0) { page--; loadList(); } }); $('#pg-next').addEventListener('click', function () { page++; loadList(); });
      $('#btn-new').addEventListener('click', function () { showForm(null); }); $('#btn-cancel').addEventListener('click', showList); $('#btn-delete').addEventListener('click', del);
      $('#x-addcourse').addEventListener('click', function () { $('#x-courses').appendChild(courseRow(null)); });
    } catch (e) { if (window.console) console.error(e); m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
