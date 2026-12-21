/* NursePoint Academy - Stage 2: scheduled examination runner (exam-run.html?id=<attempt id>).
   The server owns the clock, the answers and the marks. This page only shows questions, saves each answer as it is chosen
   (with a local retry queue if the connection drops) and displays the result the server calculated. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  var A = null, idx = 0, byId = {}, offset = 0, ticker = null, qkey = '', finishing = false, flushing = false;
  function pend() { try { return JSON.parse(localStorage.getItem(qkey) || '{}'); } catch (e) { return {}; } }
  function setPend(o) { try { localStorage.setItem(qkey, JSON.stringify(o)); } catch (e) { } }
  function saveState(t, bad) { var s = $('#ex-save'); s.textContent = t; s.className = 'hint' + (bad ? ' save-bad' : ''); }
  function sync(r) { if (r && r.server_now) offset = new Date(r.server_now).getTime() - Date.now(); }
  function remaining() { return new Date(A.deadline).getTime() - (Date.now() + offset); }
  function tick() {
    var ms = remaining(); if (ms < 0) ms = 0; var s = Math.ceil(ms / 1000), mm = Math.floor(s / 60), ss = s % 60;
    var t = $('#ex-timer'); t.textContent = (mm < 10 ? '0' : '') + mm + ':' + (ss < 10 ? '0' : '') + ss; t.className = 'ex-timer' + (s <= 60 ? ' low' : '');
    if (ms <= 0 && !finishing) finish(true);
  }
  async function flush() {
    if (flushing || !A || A.status !== 'in_progress') return; var p = pend(), keys = Object.keys(p); if (!keys.length) return; flushing = true;
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i], v = p[k]; var r = await sb.rpc('save_exam_answer', { p_attempt: A.id, p_question: k, p_option: v.option || null, p_marked: v.marked == null ? null : v.marked });
      if (r.error && !/^(42501|22023|P0002)$/.test(r.error.code || '')) { flushing = false; saveState('Offline - your answers are kept on this device and will be saved when you reconnect.', true); return; }
      if (r.data && r.data.closed) { flushing = false; setPend({}); return load(); }
      var cur = pend(); delete cur[k]; setPend(cur); sync(r.data);
    }
    flushing = false; saveState('All answers saved.');
  }
  async function persist(q, option, marked) {
    var p = pend(); p[q.id] = { option: option || (p[q.id] && p[q.id].option) || null, marked: marked == null ? (p[q.id] ? p[q.id].marked : null) : marked }; setPend(p); saveState('Saving…'); await flush();
  }
  function stat(q) { return q.selected_option_id ? 'answered' : 'open'; }
  function renderGrid() {
    var g = $('#ex-grid'); g.textContent = '';
    A.questions.forEach(function (q, i) { var b = el('button', String(i + 1), 'ex-cell ' + stat(q) + (q.marked ? ' marked' : '') + (i === idx ? ' current' : '')); b.type = 'button';
      b.setAttribute('aria-label', 'Question ' + (i + 1) + (q.selected_option_id ? ', answered' : ', not answered') + (q.marked ? ', marked for review' : '')); if (i === idx) b.setAttribute('aria-current', 'true'); b.addEventListener('click', function () { idx = i; render(); }); g.appendChild(b); });
    var ans = A.questions.filter(function (q) { return q.selected_option_id; }).length; $('#ex-progress').textContent = ans + ' of ' + A.questions.length + ' answered';
  }
  function render() {
    var q = A.questions[idx]; $('#ex-qnum').textContent = 'Question ' + (idx + 1) + ' of ' + A.questions.length; $('#ex-qtext').textContent = q.text;
    var box = $('#ex-options'); box.textContent = '';
    q.options.forEach(function (o, i) { var lab = el('label', null, 'ex-opt' + (q.selected_option_id === o.id ? ' chosen' : '')), r = el('input'); r.type = 'radio'; r.name = 'opt'; r.value = o.id; r.checked = q.selected_option_id === o.id;
      r.addEventListener('change', function () { q.selected_option_id = o.id; persist(q, o.id, null); renderGrid(); box.querySelectorAll('.ex-opt').forEach(function (x) { x.classList.remove('chosen'); }); lab.classList.add('chosen'); });
      lab.appendChild(r); lab.appendChild(el('span', String.fromCharCode(65 + i) + '. ' + o.label)); box.appendChild(lab); });
    var m = $('#ex-mark'); m.textContent = q.marked ? '★ Marked for review' : '☆ Mark for review'; m.setAttribute('aria-pressed', q.marked ? 'true' : 'false');
    $('#ex-prev').disabled = idx === 0; $('#ex-next').disabled = idx === A.questions.length - 1; renderGrid();
  }
  function resultView(r) {
    $('#ex-run').hidden = true; $('#ex-result').hidden = false; clearInterval(ticker); var s = $('#ex-summary'); s.textContent = '';
    /* NO marks are ever shown here: the server returns none until the release time. */
    s.appendChild(el('h3', 'EXAMINATION SUBMITTED SUCCESSFULLY!', 'ex-done'));
    s.appendChild(el('p', 'Your examination has been submitted and securely recorded. Your results will be released on ' + NP.fmtDT(r.release_at) + '. Please return to your Student Dashboard on the result release date.', 'ex-verdict'));
    if (r.status === 'auto_submitted') s.appendChild(el('p', 'Time was up, so your examination was submitted automatically with the answers you had saved.', 'hint'));
  }
  async function finish(auto) {
    if (finishing) return; finishing = true; $('#ex-submit').disabled = true;
    await flush(); var r = await sb.rpc('submit_exam', { p_attempt: A.id });
    if (r.error) { finishing = false; $('#ex-submit').disabled = false; saveState('The examination could not be submitted. Check your connection and try again.', true); return; }
    setPend({}); sync(r.data); A = r.data; resultView(A); window.scrollTo(0, 0);
  }
  async function load() {
    var r = await sb.rpc('get_exam_attempt', { p_id: A ? A.id : new URLSearchParams(location.search).get('id') });
    if (r.error) { $('#guard-msg').hidden = false; $('#guard-msg').textContent = r.error.code === 'P0002' ? 'This examination attempt was not found.' : 'The examination could not be loaded. Please refresh.'; $('#exam').hidden = true; return; }
    A = r.data; sync(A); qkey = 'np-exam-pending-' + A.id;
    if (A.status !== 'in_progress') { resultView(A); return; }
    $('#ex-run').hidden = false; $('#ex-result').hidden = true; $('#ex-instr').textContent = A.exam.instructions || ''; $('#ex-course').textContent = A.exam.title;
    var p = pend(); A.questions.forEach(function (q) { if (p[q.id]) { if (p[q.id].option) q.selected_option_id = p[q.id].option; if (p[q.id].marked != null) q.marked = p[q.id].marked; } });
    render(); tick(); clearInterval(ticker); ticker = setInterval(tick, 1000); flush();
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var root = $('#exam'); if (!root) return; var m = $('#guard-msg'), id = new URLSearchParams(location.search).get('id');
    try {
      if (!id || !UUID.test(id) && !/^ea-/.test(id)) { m.textContent = 'This examination link is not valid.'; return; }
      var g = await NP.readerGuard(m, 'exams.html'); if (!g) return; sb = g.sb; m.hidden = true; root.hidden = false;
      await load();
      $('#ex-prev').addEventListener('click', function () { if (idx > 0) { idx--; render(); } });
      $('#ex-next').addEventListener('click', function () { if (idx < A.questions.length - 1) { idx++; render(); } });
      $('#ex-mark').addEventListener('click', function () { var q = A.questions[idx]; q.marked = !q.marked; persist(q, null, q.marked); render(); });
      $('#ex-clear').addEventListener('click', async function () { var q = A.questions[idx]; q.selected_option_id = null; var p = pend(); if (p[q.id]) { p[q.id].option = null; setPend(p); } await sb.rpc('clear_exam_answer', { p_attempt: A.id, p_question: q.id }); render(); });
      $('#ex-submit').addEventListener('click', function () {
        var left = A.questions.filter(function (q) { return !q.selected_option_id; }).length, mk = A.questions.filter(function (q) { return q.marked; }).length;
        var t = 'Submit your examination now?' + (left ? '\n' + left + ' question(s) are unanswered and will count as incorrect.' : '') + (mk ? '\n' + mk + ' question(s) are marked for review.' : '');
        if (window.confirm(t)) finish(false);
      });
      window.addEventListener('online', flush); setInterval(flush, 8000);
      document.addEventListener('visibilitychange', function () { if (document.hidden && A && A.status === 'in_progress' && !finishing) sb.rpc('exam_focus_lost', { p_attempt: A.id }); });
    } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
