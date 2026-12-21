/* NursePoint Academy - Stage 1: student CBT Practice home (cbt.html). Which courses and questions a student may use is decided by the database. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null;
  function note(t, ok) { var s = $('#cbt-msg'); s.textContent = t; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !t; }
  function opt(sel, v, t) { var o = el('option', t); o.value = v; sel.appendChild(o); }
  function card(c) {
    var box = el('article', null, 'card cbt-card'); box.setAttribute('data-course', c.code); box.appendChild(el('h3', c.code + ' - ' + c.title));
    var r = c.rules;
    box.appendChild(el('p', c.question_count + ' questions available (' + c.easy + ' easy, ' + c.medium + ' medium, ' + c.hard + ' hard)', 'book-meta'));
    box.appendChild(el('p', 'Up to ' + r.max_questions + ' questions • ' + r.duration_minutes + ' minutes • pass mark ' + r.pass_mark + '% • ' + (r.max_attempts ? 'attempts: ' + c.attempts_used + ' of ' + r.max_attempts : 'unlimited attempts (' + c.attempts_used + ' used)'), 'book-meta'));
    if (!r.enabled) { box.appendChild(el('p', 'Practice is currently switched off for this course.', 'hint')); return box; }
    if (c.open_attempt) {
      var a = el('a', 'Resume your attempt', 'btn btn-green'); a.href = 'cbt-exam.html?id=' + encodeURIComponent(c.open_attempt); box.appendChild(a); return box;
    }
    var f = el('div', null, 'fgrid cols2'), n = el('div', null, 'field'), id = 'n-' + c.code.replace(/\W/g, '');
    var ln = el('label', 'Number of questions'); ln.setAttribute('for', id); var inp = el('input'); inp.id = id; inp.type = 'number'; inp.min = 1; inp.max = Math.min(r.max_questions, c.question_count); inp.value = Math.min(r.max_questions, c.question_count, 10);
    n.appendChild(ln); n.appendChild(inp); f.appendChild(n);
    var dsel = el('select'); dsel.id = 'd-' + id;
    if (r.allow_difficulty_choice) { var dd = el('div', null, 'field'), dl = el('label', 'Difficulty'); dl.setAttribute('for', dsel.id); opt(dsel, '', 'Mixed'); ['easy', 'medium', 'hard'].forEach(function (k) { if (c[k]) opt(dsel, k, NP.DIFFICULTY[k] + ' (' + c[k] + ')'); }); dd.appendChild(dl); dd.appendChild(dsel); f.appendChild(dd); }
    var tsel = el('select'); tsel.id = 't-' + id;
    if (c.topics.length) { var td = el('div', null, 'field'), tl = el('label', 'Topic'); tl.setAttribute('for', tsel.id); opt(tsel, '', 'All topics'); c.topics.forEach(function (x) { opt(tsel, x, x); }); td.appendChild(tl); td.appendChild(tsel); f.appendChild(td); }
    box.appendChild(f);
    var b = el('button', 'Start practice', 'btn btn-green'); b.type = 'button'; b.addEventListener('click', async function () {
      b.disabled = true; note('');
      var n2 = parseInt(inp.value, 10); if (!(n2 >= 1)) { note('Enter how many questions you want.'); b.disabled = false; return; }
      var res = await sb.rpc('start_practice', { p_course: c.course_id, p_count: n2, p_difficulty: dsel.value || null, p_topic: tsel.value || null });
      if (res.error) { note(NP.cbtError(res.error)); b.disabled = false; return; }
      location.href = 'cbt-exam.html?id=' + encodeURIComponent(res.data.id);
    });
    box.appendChild(b); return box;
  }
  async function history() {
    var r = await sb.rpc('my_practice_history'), body = $('#cbt-hist-body'); body.textContent = '';
    var rows = r.data || []; $('#cbt-hist-empty').hidden = rows.length > 0;
    rows.forEach(function (h) {
      var tr = el('tr');
      [['Course', h.course], ['Date', NP.fmtDate(h.started_at)], ['Status', h.status === 'in_progress' ? 'In progress' : h.status === 'expired' ? 'Time up (auto-submitted)' : 'Submitted'], ['Score', h.score_pct == null ? (h.status === 'in_progress' ? '-' : 'Hidden') : h.correct + '/' + h.total + ' (' + h.score_pct + '%)'], ['Result', h.passed == null ? '-' : (h.passed ? 'Pass' : 'Fail')]].forEach(function (x) { var td = el('td', x[1]); td.setAttribute('data-label', x[0]); tr.appendChild(td); });
      var ta = el('td'); ta.setAttribute('data-label', ''); var a = el('a', h.status === 'in_progress' ? 'Continue' : 'Open', 'btn btn-outline btn-sm'); a.href = 'cbt-exam.html?id=' + encodeURIComponent(h.id); ta.appendChild(a); tr.appendChild(ta); body.appendChild(tr);
    });
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var root = $('#cbt'); if (!root) return; var m = $('#guard-msg');
    try {
      var g = await NP.readerGuard(m, 'cbt.html'); if (!g) return; sb = g.sb;
      var r = await sb.rpc('practice_catalog');
      if (r.error) { m.textContent = g.admin ? 'CBT practice is for student accounts. Use the Question Bank to manage questions.' : 'CBT practice could not be loaded. Please refresh.'; return; }
      m.hidden = true; root.hidden = false; var list = $('#cbt-list'); list.textContent = '';
      (r.data || []).forEach(function (c) { list.appendChild(card(c)); }); $('#cbt-empty').hidden = (r.data || []).length > 0;
      await history();
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
