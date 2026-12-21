/* NursePoint Academy - Stage 2: student "My Results". Only released results arrive from the server (my_exam_results); marks only unless the admin enabled answer review. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null;
  function msg(t, ok) { var s = $('#mr-msg'); s.textContent = t; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !t; }
  function reviewView(r) {
    var box = $('#mr-review'); box.textContent = ''; $('#mr-review-wrap').hidden = false;
    box.appendChild(el('h3', 'Answer review - ' + r.title));
    r.questions.forEach(function (q) {
      var c = el('article', null, 'card ex-rev ' + (q.is_correct ? 'ok' : 'bad')); c.appendChild(el('h4', q.position + '. ' + q.text));
      q.options.forEach(function (o) { var mine = q.selected_option_id === o.id; c.appendChild(el('p', o.label + (o.is_correct ? ' ✔ correct answer' : '') + (mine ? (o.is_correct ? ' (your answer)' : ' ✘ your answer') : ''), 'ex-rev-opt' + (o.is_correct ? ' right' : (mine ? ' wrong' : '')))); });
      if (!q.selected_option_id) c.appendChild(el('p', 'You did not answer this question.', 'hint'));
      if (q.explanation) c.appendChild(el('p', 'Explanation: ' + q.explanation, 'hint')); box.appendChild(c);
    });
    box.scrollIntoView();
  }
  async function review(id) {
    var r = await sb.rpc('get_exam_review', { p_attempt: id });
    if (r.error) { msg(NP.examError(r.error), false); return; } msg('', true); reviewView(r.data);
  }
  function card(x) {
    var c = el('article', null, 'card result-card'); c.appendChild(el('h3', x.title));
    c.appendChild(el('p', 'Courses: ' + (x.courses.join(', ') || '-') + ' · Exam date: ' + NP.fmtDT(x.exam_date), 'book-meta'));
    c.appendChild(el('p', x.score + ' / ' + x.total_marks + ' marks (' + x.percentage + '%)', 'ex-score ' + (x.passed ? 'pass' : 'fail')));
    c.appendChild(el('p', x.status + ' - pass mark ' + x.pass_mark + '%', 'ex-verdict'));
    if (x.attempts_count > 1) c.appendChild(el('p', 'Attempts: ' + x.attempts_count + '. The ' + (x.scoring_rule === 'best' ? 'best' : 'latest') + ' attempt counts.', 'hint'));
    var tb = el('table', null, 'tbl'); tb.setAttribute('aria-label', 'Attempt history for ' + x.title);
    var th = el('thead'), hr = el('tr'); ['Attempt', 'Submitted', 'Score', 'Result'].concat(x.review_enabled ? ['Review'] : []).forEach(function (h) { var e = el('th', h); e.scope = 'col'; hr.appendChild(e); }); th.appendChild(hr); tb.appendChild(th);
    var body = el('tbody'); x.history.forEach(function (a) {
      var tr = el('tr'); [['Attempt', String(a.attempt_no)], ['Submitted', a.submitted_at ? NP.fmtDate(a.submitted_at) : '-'], ['Score', a.score + ' (' + a.percentage + '%)'], ['Result', a.passed ? 'Pass' : 'Fail']].forEach(function (p) { var td = el('td', p[1]); td.setAttribute('data-label', p[0]); tr.appendChild(td); });
      if (x.review_enabled) { var td = el('td'); td.setAttribute('data-label', ''); var b = el('button', 'Review answers', 'btn btn-outline btn-sm'); b.type = 'button'; b.addEventListener('click', function () { review(a.attempt_id); }); td.appendChild(b); tr.appendChild(td); }
      body.appendChild(tr);
    }); tb.appendChild(body); c.appendChild(tb); c.appendChild(el('p', 'Released on ' + NP.fmtDT(x.released_at) + '.', 'hint')); return c;
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#results')) return;
    try {
      var g = await NP.readerGuard(m, 'my-results.html'); if (!g) return; sb = g.sb; m.hidden = true; $('#results').hidden = false;
      var r = await sb.rpc('my_exam_results'); if (r.error) { msg('Your results could not be loaded. Please refresh.', false); return; }
      var box = $('#mr-list'); (r.data || []).forEach(function (x) { box.appendChild(card(x)); }); $('#mr-empty').hidden = (r.data || []).length > 0;
    } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
