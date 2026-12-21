/* NursePoint Academy - Stage 2: student "My Exams" page. Display only; the server decides who can start, when, and how many times. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, list = [], offset = 0, ticker = null;
  function now() { return Date.now() + offset; }
  function t(s) { return new Date(s).getTime(); }
  function state(x) {
    if (x.status === 'cancelled') return 'cancelled';
    if (x.open_attempt) return 'continue';
    if (x.submitted && x.attempts_used >= x.attempts_allowed) return t(x.release_at) <= now() ? 'released' : 'submitted';
    if (x.phase === 'before') return 'upcoming';
    if (x.phase === 'main' || x.phase === 'late') return x.attempts_used < x.attempts_allowed ? (x.phase === 'late' ? 'late' : 'open') : (t(x.release_at) <= now() ? 'released' : 'submitted');
    if (x.submitted) return t(x.release_at) <= now() ? 'released' : 'submitted';
    return 'missed';
  }
  var LABEL = { open: 'Open now', late: 'Late start available', upcoming: 'Upcoming', continue: 'In progress', submitted: 'Submitted', released: 'Results released', missed: 'Closed', cancelled: 'Cancelled' };
  var CLS = { open: 'ok', late: 'warn', upcoming: 'info', continue: 'warn', submitted: 'info', released: 'ok', missed: 'bad', cancelled: 'bad' };
  async function start(x, btn) {
    var s = '“' + x.title + '”\nDuration: ' + x.duration_minutes + ' minutes.\n' + (x.instructions ? x.instructions + '\n' : '') +
      'The timer starts now and cannot be paused. Your answers are saved as you go and the exam is submitted automatically when time is up.\n\nStart now?';
    if (!window.confirm(s)) return;
    btn.disabled = true; var r = await sb.rpc('start_exam', { p_exam: x.id });
    if (r.error) { btn.disabled = false; show(NP.examError(r.error), false); return load(); }
    location.href = 'exam-run.html?id=' + encodeURIComponent(r.data.id);
  }
  function show(text, ok) { var s = $('#ex-msg'); s.textContent = text; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !text; }
  function card(x) {
    var st = state(x), c = el('article', null, 'card exam-card'); c.setAttribute('data-state', st);
    var h = el('h3', x.title); c.appendChild(h); c.appendChild(NP.pill(LABEL[st], CLS[st] === 'ok' ? 'published' : CLS[st] === 'bad' ? 'archived' : 'draft'));
    if (x.description) c.appendChild(el('p', x.description, 'hint'));
    c.appendChild(el('p', 'Courses: ' + (x.courses.join(', ') || '-') + ' · ' + x.question_count + ' questions · ' + x.duration_minutes + ' minutes · ' + x.total_marks + ' marks · pass mark ' + x.pass_mark + '%', 'book-meta'));
    c.appendChild(el('p', 'Scheduled: ' + NP.fmtDT(x.start_at) + ' to ' + NP.fmtDT(x.end_at), 'book-meta'));
    if (x.late_window_enabled) c.appendChild(el('p', 'Late start allowed until ' + NP.fmtDT(x.late_end_at) + ' (you still get the full duration).', 'book-meta'));
    c.appendChild(el('p', 'Attempts used: ' + x.attempts_used + ' of ' + x.attempts_allowed, 'book-meta'));
    var info = el('p', '', 'ex-countdown'); info.setAttribute('data-x', x.id);
    if (st === 'upcoming') { info.setAttribute('data-to', x.start_at); info.setAttribute('data-pre', 'Starts in '); }
    else if (st === 'open') { info.setAttribute('data-to', x.end_at); info.setAttribute('data-pre', 'Scheduled period ends in '); }
    else if (st === 'late') { info.setAttribute('data-to', x.late_end_at); info.setAttribute('data-pre', 'You missed the scheduled time. You can still start for another '); }
    else if (st === 'submitted') info.textContent = 'Your examination has been submitted and securely recorded. Results will be released on ' + NP.fmtDT(x.release_at) + '.';
    else if (st === 'released') info.textContent = 'Your result has been released. Open My Results to see your marks.';
    else if (st === 'missed') info.textContent = 'This examination is closed. You did not take it.';
    else if (st === 'cancelled') info.textContent = 'This examination was cancelled by the administrator.';
    c.appendChild(info);
    if (st === 'open' || st === 'late') { var b = el('button', st === 'late' ? 'Start late examination' : 'Start examination', 'btn btn-green'); b.type = 'button'; b.addEventListener('click', function () { start(x, b); }); c.appendChild(b); }
    if (st === 'continue') { var a = el('a', 'Continue examination', 'btn btn-green'); a.href = 'exam-run.html?id=' + encodeURIComponent(x.open_attempt); c.appendChild(a); }
    if (st === 'released') { var r = el('a', 'My Results', 'btn btn-navy'); r.href = 'my-results.html'; c.appendChild(r); }
    return c;
  }
  function tick() {
    document.querySelectorAll('.ex-countdown[data-to]').forEach(function (p) {
      var ms = t(p.getAttribute('data-to')) - now(); p.textContent = p.getAttribute('data-pre') + NP.fmtDur(ms);
      if (ms <= 0) { clearInterval(ticker); setTimeout(load, 800); }
    });
  }
  async function load() {
    var r = await sb.rpc('my_exams'); if (r.error) { show('Your examinations could not be loaded. Please refresh.', false); return; }
    list = r.data || []; if (list.length) offset = t(list[0].server_now) - Date.now();
    var box = $('#ex-list'); box.textContent = ''; $('#ex-empty').hidden = list.length > 0;
    var order = { continue: 0, open: 1, late: 2, upcoming: 3, submitted: 4, released: 5, missed: 6, cancelled: 7 };
    list.slice().sort(function (a, b) { return order[state(a)] - order[state(b)] || t(a.start_at) - t(b.start_at); }).forEach(function (x) { box.appendChild(card(x)); });
    clearInterval(ticker); tick(); ticker = setInterval(tick, 1000);
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#exams')) return;
    try { var g = await NP.readerGuard(m, 'exams.html'); if (!g) return; sb = g.sb; m.hidden = true; $('#exams').hidden = false; await load(); } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
