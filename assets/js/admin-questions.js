/* NursePoint Academy - Stage 1: admin Question Bank.
   Convenience UI only. Validation and permissions are enforced by the database (migration 0015: admin_save_question, RLS, triggers). */
(function () {
  'use strict';
  var H = window.NP_AUTH_HANDLERS = window.NP_AUTH_HANDLERS || {};
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, bySlug = {}, byId = {}, courses = {}, page = 0, PAGE = 15, total = 0, timer = null, editing = null, acctx = null, sel = {};
  function msg(id, t, ok) { var s = $('#' + id); s.textContent = t; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !t; }
  function lab(q) { return q.question_text.length > 90 ? q.question_text.slice(0, 90) + '…' : q.question_text; }
  async function loadStats() {
    var r = await sb.rpc('admin_cbt_stats'), s = r.data || {};
    ['questions', 'published', 'draft', 'archived'].forEach(function (k) { $('#qs-' + k).textContent = r.data ? s[k] : '?'; });
  }
  function checkAllState() { var n = Object.keys(sel).length; $('#bulk-count').textContent = n + ' selected'; $('#bulk-bar').hidden = n === 0; }
  async function loadQuestions() {
    var term = $('#q-search').value.replace(/[%,()*\\"'`]/g, '').trim(), c = $('#q-course-f').value, st = $('#q-status-f').value, df = $('#q-diff-f').value;
    var q = sb.from('questions').select('id,question_type,question_text,explanation,difficulty,topic,course_id,department_id,programme_id,academic_level_id,semester_id,status,usage,updated_at', { count: 'exact' }).order('updated_at', { ascending: false }).range(page * PAGE, page * PAGE + PAGE - 1);
    if (c) q = q.eq('course_id', c); if (st) q = q.eq('status', st); if (df) q = q.eq('difficulty', df);
    if (term) q = q.or('question_text.ilike.%' + term + '%,topic.ilike.%' + term + '%');
    var r = await q, body = $('#q-body'); body.textContent = ''; sel = {}; checkAllState();
    if (r.error) { $('#q-count').textContent = 'Could not load questions.'; return; }
    total = r.count || 0; $('#q-count').textContent = total + (total === 1 ? ' question' : ' questions'); $('#q-empty').hidden = r.data.length > 0;
    r.data.forEach(function (x) {
      var tr = el('tr'), tc = el('td'); tc.setAttribute('data-label', 'Select'); var cb = el('input'); cb.type = 'checkbox'; cb.setAttribute('aria-label', 'Select question: ' + lab(x));
      cb.addEventListener('change', function () { if (cb.checked) sel[x.id] = 1; else delete sel[x.id]; checkAllState(); }); tc.appendChild(cb); tr.appendChild(tc);
      var t = el('td'); t.setAttribute('data-label', 'Question'); t.appendChild(el('strong', lab(x))); if (x.topic) t.appendChild(el('div', 'Topic: ' + x.topic, 'hint')); tr.appendChild(t);
      var cc = courses[x.course_id]; [['Course', cc ? cc.code : 'Not set'], ['Type', x.question_type === 'true_false' ? 'True / False' : 'Multiple choice'], ['Difficulty', NP.DIFFICULTY[x.difficulty]], ['Used for', x.usage === 'exam' ? 'Examinations' : x.usage === 'both' ? 'Practice and examinations' : 'Practice']].forEach(function (a) { var td = el('td', a[1]); td.setAttribute('data-label', a[0]); tr.appendChild(td); });
      var ts = el('td'); ts.setAttribute('data-label', 'Status'); ts.appendChild(NP.pill(NP.QSTATUS[x.status], x.status)); tr.appendChild(ts);
      var ta = el('td'); ta.setAttribute('data-label', ''); var box = el('div', null, 'row-actions'), be = el('button', 'Edit', 'btn btn-outline btn-sm'); be.type = 'button'; be.setAttribute('aria-label', 'Edit question: ' + lab(x)); be.addEventListener('click', function () { showForm(x); }); box.appendChild(be);
      ta.appendChild(box); tr.appendChild(ta); body.appendChild(tr);
    });
    var pages = Math.max(1, Math.ceil(total / PAGE)); $('#pg-info').textContent = 'Page ' + (page + 1) + ' of ' + pages; $('#pg-prev').disabled = page === 0; $('#pg-next').disabled = page + 1 >= pages;
  }
  async function bulk(status) {
    var ids = Object.keys(sel); if (!ids.length) return;
    var r = await sb.rpc('admin_set_question_status', { p_ids: ids, p_status: status });
    if (r.error) { msg('list-msg', r.error.message && r.error.message.indexOf('question_not_ready') > -1 ? NP.cbtError(r.error) : 'The change could not be saved. ' + NP.cbtError(r.error), false); return; }
    msg('list-msg', r.data + ' question(s) set to ' + NP.QSTATUS[status].toLowerCase() + '.', true); loadQuestions(); loadStats();
  }
  function showList() { $('#form-view').hidden = true; $('#list-view').hidden = false; editing = null; window.scrollTo(0, 0); }
  /* ---- option editor ---- */
  function optRow(o, i) {
    var row = el('div', null, 'opt-row'), r = el('input'); r.type = 'radio'; r.name = 'q-correct'; r.checked = !!(o && o.is_correct); r.setAttribute('aria-label', 'Mark option ' + (i + 1) + ' as the correct answer');
    var t = el('input'); t.type = 'text'; t.maxLength = 500; t.value = o ? o.label : ''; t.setAttribute('aria-label', 'Option ' + (i + 1) + ' text'); if (o && o.id) t.setAttribute('data-oid', o.id);
    row.appendChild(r); row.appendChild(t);
    if ($('#q-type').value === 'true_false') t.readOnly = true; else { var x = el('button', 'Remove', 'btn btn-outline btn-sm'); x.type = 'button'; x.setAttribute('aria-label', 'Remove option ' + (i + 1)); x.addEventListener('click', function () { row.remove(); relabel(); }); row.appendChild(x); }
    return row;
  }
  function relabel() { $('#q-opts').querySelectorAll('.opt-row').forEach(function (r, i) { r.querySelector('input[type=radio]').setAttribute('aria-label', 'Mark option ' + (i + 1) + ' as the correct answer'); r.querySelector('input[type=text]').setAttribute('aria-label', 'Option ' + (i + 1) + ' text'); }); $('#opt-add').hidden = $('#q-type').value === 'true_false' || $('#q-opts').children.length >= 6; }
  function setOptions(list) { var box = $('#q-opts'); box.textContent = ''; list.forEach(function (o, i) { box.appendChild(optRow(o, i)); }); relabel(); }
  function typeChanged() {
    var tf = $('#q-type').value === 'true_false', cur = readOpts();
    if (tf) { var keep = cur.filter(function (o) { return o.is_correct; })[0]; setOptions([{ label: 'True', is_correct: !!(keep && /^true$/i.test(keep.label)) }, { label: 'False', is_correct: !!(keep && /^false$/i.test(keep.label)) }]); }
    else if (cur.length < 2 || (cur.length === 2 && /^(true|false)$/i.test(cur[0].label))) setOptions([{ label: '' }, { label: '' }, { label: '' }, { label: '' }]); else setOptions(cur);
  }
  function readOpts() { var out = []; $('#q-opts').querySelectorAll('.opt-row').forEach(function (r) { var t = r.querySelector('input[type=text]'), o = { label: t.value.trim(), is_correct: r.querySelector('input[type=radio]').checked }; if (t.getAttribute('data-oid')) o.id = t.getAttribute('data-oid'); out.push(o); }); return out; }
  async function showForm(q) {
    editing = q || null; $('#form-view').hidden = false; $('#list-view').hidden = true; $('#form-title').textContent = q ? 'Edit question' : 'Add a new question';
    $('#q-type').value = q ? q.question_type : 'mcq'; $('#q-text').value = q ? q.question_text : ''; $('#q-expl').value = q ? q.explanation : ''; $('#q-diff').value = q ? q.difficulty : 'medium'; $('#q-topic').value = q ? q.topic : '';
    $('#q-course').value = q && q.course_id ? q.course_id : ''; $('#q-dept').value = q && q.department_id ? (byId[q.department_id] ? byId[q.department_id].slug : '') : ''; $('#q-status').value = q ? q.status : 'draft'; $('#q-usage').value = q && q.usage ? q.usage : 'practice';
    if (acctx) { acctx.refresh(); $('#q-prog').value = q && q.programme_id ? q.programme_id : ''; $('#q-prog').dispatchEvent(new Event('change')); if (q && q.academic_level_id) { $('#q-alevel').value = q.academic_level_id; $('#q-alevel').dispatchEvent(new Event('change')); } if (q && q.semester_id) $('#q-sem').value = q.semester_id; }
    $('#btn-delete').hidden = !q; var fs = $('#q-form .form-status'); fs.textContent = ''; fs.className = 'form-status'; ['q-text', 'q-opts'].forEach(function (i) { var e = $('#' + i + '-err'); if (e) e.textContent = ''; });
    if (q) { var r = await sb.from('question_options').select('id,label,is_correct,position').eq('question_id', q.id).order('position'); setOptions(r.data || []); }
    else setOptions([{ label: '' }, { label: '' }, { label: '' }, { label: '' }]);
    window.scrollTo(0, 0); $('#q-text').focus();
  }
  H.question = async function (form) {
    var fe = function (id, t) { $('#' + id + '-err').textContent = t; }; fe('q-text', ''); fe('q-opts', '');
    var text = $('#q-text').value.trim(); if (text.length < 5) { fe('q-text', 'Write the question (at least 5 characters).'); return; }
    var opts = readOpts(), filled = opts.filter(function (o) { return o.label; });
    if (filled.length !== opts.length) { fe('q-opts', 'Fill in every option or remove the empty ones.'); return; }
    if (opts.length < 2) { fe('q-opts', 'Add at least two answer options.'); return; }
    if (opts.filter(function (o) { return o.is_correct; }).length !== 1) { fe('q-opts', 'Choose exactly one correct answer.'); return; }
    var st = $('#q-status').value; if (st === 'published' && !$('#q-course').value) { NP.setStatus(form, 'Choose a course before publishing.', 'error'); return; }
    var slug = $('#q-dept').value, p = { id: editing ? editing.id : null, question_type: $('#q-type').value, question_text: text, explanation: $('#q-expl').value.trim(), difficulty: $('#q-diff').value, topic: $('#q-topic').value.trim(),
      course_id: $('#q-course').value || null, department_id: slug && bySlug[slug] ? bySlug[slug].id : null, programme_id: null, academic_level_id: null, semester_id: null, status: st, usage: $('#q-usage').value, options: opts };
    if (acctx && slug) { var av = acctx.value(); p.programme_id = av.programme_id; p.academic_level_id = av.level_id; p.semester_id = av.semester_id; }
    var btn = $('button[type=submit]', form); btn.disabled = true; NP.setStatus(form, 'Saving…', 'ok');
    var r = await sb.rpc('admin_save_question', { p: p }); btn.disabled = false;
    if (r.error) { NP.setStatus(form, 'The question could not be saved. ' + NP.cbtError(r.error), 'error'); return; }
    showList(); msg('list-msg', 'Question saved.', true); loadQuestions(); loadStats();
  };
  async function del() {
    if (!editing || !window.confirm('Delete this question permanently? This cannot be undone.')) return;
    var r = await sb.rpc('admin_delete_question', { p_id: editing.id });
    if (r.error) { NP.setStatus($('#q-form'), NP.cbtError(r.error), 'error'); return; }
    showList(); msg('list-msg', 'Question deleted.', true); loadQuestions(); loadStats();
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#admin-q')) return;
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb;
      var dr = await sb.from('departments').select('id,name,slug').order('name'); (dr.data || []).forEach(function (d) { bySlug[d.slug] = d; byId[d.id] = d; });
      var cr = await sb.from('courses').select('id,code,title').order('title');
      (cr.data || []).forEach(function (c) { courses[c.id] = c; ['#q-course', '#q-course-f'].forEach(function (s) { var o = el('option', (c.code ? c.code + ' - ' : '') + c.title); o.value = c.id; $(s).appendChild(o); }); });
      var cat = NP.academic ? await NP.academic.load(sb) : null;
      if (cat) { acctx = NP.academic.bind({ cat: cat, dept: function () { return $('#q-dept').value; }, prog: $('#q-prog'), level: $('#q-alevel'), sem: $('#q-sem'), note: $('#q-acad-note'), optional: true }); $('#q-dept').addEventListener('change', function () { acctx.refresh(); }); }
      else NP.academic && NP.academic.hideAll({ prog: $('#q-prog'), level: $('#q-alevel'), sem: $('#q-sem') });
      m.hidden = true; $('#admin-q').hidden = false; await loadStats(); await loadQuestions();
      $('#q-search').addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(function () { page = 0; loadQuestions(); }, 300); });
      ['q-course-f', 'q-status-f', 'q-diff-f'].forEach(function (id) { $('#' + id).addEventListener('change', function () { page = 0; loadQuestions(); }); });
      $('#pg-prev').addEventListener('click', function () { if (page > 0) { page--; loadQuestions(); } }); $('#pg-next').addEventListener('click', function () { page++; loadQuestions(); });
      $('#btn-new').addEventListener('click', function () { showForm(null); }); $('#btn-cancel').addEventListener('click', showList); $('#btn-delete').addEventListener('click', del);
      $('#q-type').addEventListener('change', typeChanged); $('#opt-add').addEventListener('click', function () { var b = $('#q-opts'); b.appendChild(optRow({ label: '' }, b.children.length)); relabel(); });
      $('#bulk-publish').addEventListener('click', function () { bulk('published'); }); $('#bulk-draft').addEventListener('click', function () { bulk('draft'); }); $('#bulk-archive').addEventListener('click', function () { bulk('archived'); });
    } catch (e) { if (window.console) console.error(e); m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
