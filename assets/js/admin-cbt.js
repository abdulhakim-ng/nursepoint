/* NursePoint Academy - Stage 1: admin CBT settings and practice results.
   Convenience UI only; RLS on practice_settings / practice_attempts and the table constraints decide what is allowed. */
(function () {
  'use strict';
  var H = window.NP_AUTH_HANDLERS = window.NP_AUTH_HANDLERS || {};
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, rows = [], page = 0, PAGE = 15, total = 0, courses = {};
  function msg(id, t, ok) { var s = $('#' + id); s.textContent = t; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !t; }
  function current() { var c = $('#s-scope').value; for (var i = 0; i < rows.length; i++) if ((rows[i].course_id || '') === c) return rows[i]; return null; }
  function glob() { for (var i = 0; i < rows.length; i++) if (!rows[i].course_id) return rows[i]; return null; }
  function fill() {
    var cur = current(), base = cur || glob() || {}, c = $('#s-scope').value;
    $('#s-enabled').checked = base.enabled !== false; $('#s-maxq').value = base.max_questions || 20; $('#s-dur').value = base.duration_minutes || 30; $('#s-pass').value = base.pass_mark || 50;
    $('#s-attempts').value = base.max_attempts == null ? '' : base.max_attempts; $('#s-diff').checked = base.allow_difficulty_choice !== false; $('#s-results').checked = base.show_results !== false;
    $('#s-answers').checked = base.show_answers !== false; $('#s-expl').checked = base.show_explanations !== false;
    $('#s-note').textContent = !c ? 'These are the default rules for every course.' : (cur ? 'This course has its own rules.' : 'This course uses the default rules. Saving creates rules just for this course.'); $('#s-remove').hidden = !cur || !c;
  }
  async function loadSettings() { var r = await sb.from('practice_settings').select('*'); rows = r.data || []; fill(); }
  function num(id, lo, hi, name, blank) {
    var v = $('#' + id).value.trim(); if (blank && v === '') return null; var n = Number(v);
    if (!/^\d+$/.test(v) || n < lo || n > hi) { $('#' + id + '-err').textContent = name + ' must be a whole number from ' + lo + ' to ' + hi + (blank ? ' (or leave blank).' : '.'); return undefined; } return n;
  }
  H.cbtsettings = async function (form) {
    ['s-maxq', 's-dur', 's-pass', 's-attempts'].forEach(function (i) { $('#' + i + '-err').textContent = ''; });
    var mq = num('s-maxq', 1, 200, 'Questions per practice'), du = num('s-dur', 1, 300, 'Time limit (minutes)'), pm = num('s-pass', 1, 100, 'Pass mark'), at = num('s-attempts', 1, 1000, 'Attempt limit', true);
    if (mq === undefined || du === undefined || pm === undefined || at === undefined) return;
    var p = { enabled: $('#s-enabled').checked, max_questions: mq, duration_minutes: du, pass_mark: pm, max_attempts: at, allow_difficulty_choice: $('#s-diff').checked, show_results: $('#s-results').checked, show_answers: $('#s-answers').checked, show_explanations: $('#s-expl').checked };
    var cur = current(), c = $('#s-scope').value, btn = $('button[type=submit]', form); btn.disabled = true; NP.setStatus(form, 'Saving…', 'ok'); var r;
    if (cur) r = await sb.from('practice_settings').update(p).eq('id', cur.id).select('id'); else if (c) r = await sb.from('practice_settings').insert(Object.assign({ course_id: c }, p)).select('id');
    else { NP.setStatus(form, 'The default rules row is missing in the database.', 'error'); btn.disabled = false; return; }
    btn.disabled = false; if (r.error || !r.data || !r.data.length) { NP.setStatus(form, 'The rules could not be saved. ' + NP.cbtError(r.error), 'error'); return; }
    NP.setStatus(form, 'Rules saved. They apply to new practice attempts; attempts already started keep their original rules.', 'ok'); await loadSettings();
  };
  async function removeOverride() {
    var cur = current(); if (!cur || !cur.course_id || !window.confirm('Remove the special rules for this course? It will use the default rules again.')) return;
    var r = await sb.from('practice_settings').delete().eq('id', cur.id).select('id'); if (r.error) { NP.setStatus($('#s-form'), 'Could not remove the rules.', 'error'); return; }
    NP.setStatus($('#s-form'), 'Course rules removed.', 'ok'); await loadSettings();
  }
  async function loadStats() { var r = await sb.rpc('admin_cbt_stats'), s = r.data || {}; ['attempts', 'completed', 'passed', 'average_score'].forEach(function (k) { $('#cs-' + k).textContent = r.data ? s[k] + (k === 'average_score' ? '%' : '') : '?'; }); }
  async function loadResults() {
    var c = $('#r-course').value, st = $('#r-status').value;
    var q = sb.from('practice_attempts').select('id,started_at,status,total,correct,score_pct,passed,difficulty,profiles(full_name,email),courses(code,title)', { count: 'exact' }).order('started_at', { ascending: false }).range(page * PAGE, page * PAGE + PAGE - 1);
    if (c) q = q.eq('course_id', c); if (st) q = q.eq('status', st); var r = await q, body = $('#r-body'); body.textContent = '';
    if (r.error) { $('#r-count').textContent = 'Could not load results.'; return; }
    total = r.count || 0; $('#r-count').textContent = total + (total === 1 ? ' attempt' : ' attempts'); $('#r-empty').hidden = r.data.length > 0;
    r.data.forEach(function (a) {
      var tr = el('tr'), who = a.profiles ? a.profiles.full_name : 'Unknown';
      [['Student', who + (a.profiles ? ' (' + a.profiles.email + ')' : '')], ['Course', a.courses ? a.courses.code : ''], ['Started', NP.fmtDate(a.started_at)], ['Status', a.status === 'in_progress' ? 'In progress' : a.status === 'expired' ? 'Time up' : 'Submitted'],
       ['Score', a.status === 'in_progress' ? '-' : a.correct + '/' + a.total + ' (' + a.score_pct + '%)'], ['Result', a.passed == null ? '-' : (a.passed ? 'Pass' : 'Fail')]].forEach(function (x) { var td = el('td', x[1]); td.setAttribute('data-label', x[0]); tr.appendChild(td); });
      body.appendChild(tr);
    });
    var pages = Math.max(1, Math.ceil(total / PAGE)); $('#pg-info').textContent = 'Page ' + (page + 1) + ' of ' + pages; $('#pg-prev').disabled = page === 0; $('#pg-next').disabled = page + 1 >= pages;
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#admin-cbt')) return;
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb;
      var cr = await sb.from('courses').select('id,code,title').order('title');
      (cr.data || []).forEach(function (c) { courses[c.id] = c; ['#s-scope', '#r-course'].forEach(function (s) { var o = el('option', (c.code ? c.code + ' - ' : '') + c.title); o.value = c.id; $(s).appendChild(o); }); });
      m.hidden = true; $('#admin-cbt').hidden = false; await loadSettings(); await loadStats(); await loadResults();
      $('#s-scope').addEventListener('change', fill); $('#s-remove').addEventListener('click', removeOverride);
      ['r-course', 'r-status'].forEach(function (id) { $('#' + id).addEventListener('change', function () { page = 0; loadResults(); }); });
      $('#pg-prev').addEventListener('click', function () { if (page > 0) { page--; loadResults(); } }); $('#pg-next').addEventListener('click', function () { page++; loadResults(); });
    } catch (e) { if (window.console) console.error(e); m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
