/* NursePoint Academy - Event Center (Stages E2-E7): the administrator's event room. One page per event with tabs: Participants, Awards, Winners, Certificates,
   Chat and Feedback. Display only - every rule is enforced by the database (migrations 0024-0029); all database text is inserted with textContent. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, ec = NP.ec, sb = null, id = null, ev = null, me = null, tab = 'participants', timers = {}, panels = {};
  var TABS = [['participants', 'Participants'], ['awards', 'Awards'], ['winners', 'Winners'], ['certificates', 'Certificates'], ['chat', 'Chat'], ['feedback', 'Feedback']];

  function msg(t, ok) { var s = $('#er-msg'); s.textContent = t || ''; s.className = 'ec-form-status ' + (t ? 'show ' + (ok ? 'ok' : 'err') : ''); }
  function btn(label, cls, fn) { var b = el('button', label, cls || 'btn btn-outline btn-sm'); b.type = 'button'; if (fn) b.addEventListener('click', fn); return b; }
  function field(label, node, hint) { var f = el('div', null, 'ec-field'), l = el('label', label), uid = 'f' + Math.random().toString(36).slice(2, 8); node.id = uid; l.setAttribute('for', uid); f.appendChild(l); f.appendChild(node); if (hint) f.appendChild(el('p', hint, 'hint')); return f; }
  function input(type, ph, val) { var i = el('input'); i.type = type || 'text'; if (ph) i.placeholder = ph; if (val != null) i.value = val; return i; }
  function select(opts, val) { var s = el('select'); opts.forEach(function (o) { var op = el('option', o[1]); op.value = o[0]; s.appendChild(op); }); if (val != null) s.value = val; return s; }
  function card(title) { var c = el('section', null, 'ec-card ec-room-card'); if (title) c.appendChild(el('h3', title)); return c; }
  function row(main, sub, actions, cls) {
    var r = el('div', null, 'ec-row ' + (cls || '')), t = el('div', null, 'ec-row-main'); t.appendChild(el('strong', main)); if (sub) t.appendChild(el('small', sub)); r.appendChild(t);
    if (actions && actions.length) { var a = el('div', null, 'ec-row-actions'); actions.forEach(function (n) { a.appendChild(n); }); r.appendChild(a); } return r;
  }
  function empty(text) { return el('p', text, 'hint'); }
  async function call(fn, args, ok, after) {
    msg(''); var r = await sb.rpc(fn, args || {}); if (r.error) { msg(NP.eventError(r.error), false); return null; }
    if (ok) msg(ok, true); if (after) await after(); return r;
  }
  function stopTimers() { Object.keys(timers).forEach(function (k) { clearInterval(timers[k]); delete timers[k]; }); }
  function every(name, ms, fn) { clearInterval(timers[name]); timers[name] = setInterval(function () { if (!document.hidden) fn(); }, ms); }
  function isHost() { return ev && me && (ev.host_id === me || !ev.host_id); }
  function ended() { return ev.status === 'ended' || ev.status === 'cancelled'; }

  /* ================= header ================= */
  async function loadEvent() {
    var r = await sb.rpc('admin_events', { p_status: null }); if (r.error) { msg(NP.eventError(r.error), false); return false; }
    ev = (r.data || []).filter(function (x) { return x.id === id; })[0]; if (!ev) { $('#er-title').textContent = 'Event not found'; $('#er-body').textContent = ''; return false; }
    $('#er-title').textContent = ev.title; var h = $('#er-sub'); h.textContent = ''; h.appendChild(ec.pill(ev.status)); h.appendChild(document.createTextNode(' ' + ec.when(ev) + ' • Host: ' + (ev.host_name || 'none')));
    var a = $('#er-actions'); a.textContent = '';
    if (ev.status === 'scheduled') a.appendChild(btn('Start event', 'btn btn-green btn-sm', async function () { if (window.confirm('Start "' + ev.title + '" now?')) { await call('admin_start_event', { p_event: id }, 'The event is live.', refreshAll); } }));
    if (ev.status === 'live') a.appendChild(btn('End event', 'btn btn-gold btn-sm', async function () { if (window.confirm('End "' + ev.title + '"? This cannot be undone.')) { await call('admin_end_event', { p_event: id }, 'The event has ended.', refreshAll); } }));
    if (ev.host_id !== me && !ended()) a.appendChild(btn('Make me the host', 'btn btn-outline btn-sm', async function () { await call('admin_set_event_host', { p_event: id, p_host: me }, 'You are now the host.', refreshAll); }));
    return true;
  }
  async function refreshAll() { await loadEvent(); showTab(tab); }

  /* ================= participants (E2) ================= */
  panels.participants = async function (box) {
    box.textContent = '';
    var stats = el('div', null, 'ec-stats'), tools = card(), list = el('div', null, 'ec-list');
    var add = el('form', null, 'ec-form ec-inline'), em = input('email', 'student@example.com'); add.noValidate = true; add.appendChild(field('Add a student by e-mail', em));
    var ab = el('button', 'Add student', 'btn btn-gold btn-sm'); ab.type = 'submit'; add.appendChild(ab);
    add.addEventListener('submit', async function (e) { e.preventDefault(); if (await call('admin_event_add_participant', { p_event: id, p_email: em.value }, 'Student added.')) { em.value = ''; load(); } });
    var fl = select([['', 'Everyone'], ['online', 'In the room now'], ['attended', 'Attended'], ['not_attended', 'Registered, not attended'], ['removed', 'Removed']]), q = input('search', 'Search name or e-mail');
    var fr = el('div', null, 'ec-form two'); fr.appendChild(field('Show', fl)); fr.appendChild(field('Search', q));
    if (!ended()) tools.appendChild(add); tools.appendChild(fr);
    box.appendChild(stats); box.appendChild(tools); box.appendChild(list);
    async function load() {
      var s = await sb.rpc('admin_event_stats', { p_event: id }); if (!s.error) {
        var d = s.data; stats.textContent = ''; [['In room', d.online + ' / ' + d.participant_cap], ['Registered', d.registered], ['Attended', d.attended], ['Eligible', d.eligible], ['Peak', d.peak_online], ['Avg minutes', d.average_minutes]].forEach(function (x) { var st = el('div', null, 'ec-stat' + (x[0] === 'In room' && d.online >= d.participant_cap ? ' live' : '')); st.appendChild(el('strong', String(x[1]))); st.appendChild(el('span', x[0])); stats.appendChild(st); });
        if (d.online >= d.participant_cap && ev.status === 'live') stats.appendChild(el('p', 'The room is full. New students are told to try again shortly.', 'ec-note'));
      }
      var r = await sb.rpc('admin_event_participants', { p_event: id, p_search: q.value || null, p_filter: fl.value || null, p_limit: 300 }); if (r.error) { msg(NP.eventError(r.error), false); return; }
      list.textContent = ''; if (!(r.data || []).length) { list.appendChild(empty('No participants match.')); return; }
      r.data.forEach(function (p) {
        var acts = []; if (p.online && ev.status === 'live') acts.push(btn('Check out', null, async function () { await call('admin_event_check_out_participant', { p_event: id, p_student: p.student_id }, 'Checked out.', load); }));
        if (p.status === 'registered' && !ended()) acts.push(btn('Remove', null, async function () { var why = window.prompt('Reason for removing this student (optional):', ''); if (why === null) return; await call('admin_event_remove_participant', { p_event: id, p_student: p.student_id, p_reason: why }, 'Student removed.', load); }));
        if (p.status === 'removed' && !ended()) acts.push(btn('Restore', null, async function () { await call('admin_event_add_participant', { p_event: id, p_email: p.email }, 'Student restored.', load); }));
        list.appendChild(row(p.full_name + (p.online ? '  • in room' : ''), p.email + ' • ' + (p.status === 'removed' ? 'removed' : p.sessions + ' session(s), ' + p.minutes + ' min'), acts, p.status === 'removed' ? 'muted' : ''));
      });
    }
    fl.addEventListener('change', load); var qt; q.addEventListener('input', function () { clearTimeout(qt); qt = setTimeout(load, 300); });
    await load(); if (ev.status === 'live') every('p', 10000, load);
  };

  /* ================= awards (E3) ================= */
  panels.awards = async function (box) {
    box.textContent = '';
    var list = el('div', null, 'ec-list'), bar = el('div', null, 'ec-actions');
    if (!isHost() && !ended()) box.appendChild(el('p', 'Only the event host can publish awards. Use "Make me the host" at the top to take over as host.', 'ec-note'));
    var f = el('form', null, 'ec-form'); f.noValidate = true; var fc = card('Prepare an award (draft)'); fc.appendChild(f);
    var em = input('email', 'student@example.com'), kind = select([['recognition', 'Recognition'], ['cbt_recognition', 'CBT recognition (recognition only)'], ['book', 'Book'], ['lecture_note', 'Lecture note'], ['study_guide', 'Study guide']]);
    var item = select([['', '—']]), itemF = field('Material', item), ttl = input('text', 'Award title (optional)'), why = input('text', 'Reason (optional)'), pos = input('text', 'Position (optional)'), nm = select([['full', 'Full name'], ['display', 'Short name'], ['anonymous', 'Anonymous']]), sc = el('input'); sc.type = 'checkbox';
    var scl = el('label', null, 'ec-check'); scl.appendChild(sc); scl.appendChild(document.createTextNode(' Show the score to participants (private by default)'));
    f.appendChild(field('Student e-mail', em)); f.appendChild(field('Award type', kind)); f.appendChild(itemF); f.appendChild(field('Title', ttl)); f.appendChild(field('Reason', why)); f.appendChild(field('Position', pos)); f.appendChild(field('Show name as', nm)); f.appendChild(scl);
    var sv = el('button', 'Save draft', 'btn btn-green btn-sm'); sv.type = 'submit'; f.appendChild(sv);
    async function items() {
      var k = kind.value; item.textContent = ''; var r;
      if (k === 'cbt_recognition') { r = await sb.rpc('admin_event_released_exams', { p_event: id }); (r.data || []).forEach(function (x) { var o = el('option', x.title); o.value = x.id; item.appendChild(o); }); itemF.querySelector('label').textContent = 'Exam'; itemF.hidden = false; }
      else if (k === 'recognition') { itemF.hidden = true; }
      else { r = await sb.rpc('admin_event_award_books', { p_kind: k }); (r.data || []).forEach(function (x) { var o = el('option', x.title); o.value = x.id; item.appendChild(o); }); itemF.querySelector('label').textContent = 'Material'; itemF.hidden = false; }
    }
    kind.addEventListener('change', items); itemF.hidden = true;
    f.addEventListener('submit', async function (e) {
      e.preventDefault(); var k = kind.value, p = { event_id: id, student_email: em.value, kind: k, title: ttl.value, reason: why.value, position: pos.value || null, show_score: sc.checked, name_mode: nm.value };
      if (k === 'cbt_recognition') p.exam_id = item.value; else if (k !== 'recognition') p.book_id = item.value;
      if (await call('admin_save_event_award', { p: p }, 'Draft saved. Students cannot see it until it is published.')) { em.value = ''; ttl.value = ''; why.value = ''; pos.value = ''; load(); }
    });
    if (!ended()) box.appendChild(fc);
    box.appendChild(bar); box.appendChild(list);
    async function load() {
      var r = await sb.rpc('admin_event_awards', { p_event: id }); if (r.error) { msg(NP.eventError(r.error), false); return; }
      list.textContent = ''; bar.textContent = ''; var drafts = r.data.filter(function (a) { return a.status === 'draft'; });
      if (drafts.length && ev.status === 'live') bar.appendChild(btn('Publish all ' + drafts.length + ' draft(s) now', 'btn btn-gold btn-sm', async function () { if (window.confirm('Publish ' + drafts.length + ' award(s) to the participants now?')) await call('admin_event_publish_awards', { p_event: id, p_awards: null }, 'Awards published.', load); }));
      if (!r.data.length) { list.appendChild(empty('No awards yet.')); return; }
      r.data.forEach(function (a) {
        var acts = [];
        if (a.status === 'draft') { if (ev.status === 'live') acts.push(btn('Publish', 'btn btn-green btn-sm', async function () { await call('admin_event_publish_awards', { p_event: id, p_awards: [a.id] }, 'Award published.', load); })); acts.push(btn('Delete', null, async function () { await call('admin_delete_event_award', { p_award: a.id }, 'Draft deleted.', load); })); }
        if (a.status === 'published') acts.push(btn('Revoke', null, async function () { var why2 = window.prompt('Reason for revoking this award (5+ characters). Any access it granted will be removed.', ''); if (why2 === null) return; await call('admin_event_revoke_award', { p_award: a.id, p_reason: why2 }, 'Award revoked.', load); }));
        var sub = a.student_name + ' • ' + a.status.toUpperCase() + (a.position ? ' • position ' + a.position : '') + (a.book_title ? ' • ' + a.book_title : '') + (a.exam_title ? ' • ' + a.exam_title : '') + (a.percentage != null ? ' • ' + a.percentage + '%' + (a.show_score ? ' (public)' : ' (private)') : '');
        list.appendChild(row(a.title, sub, acts, a.status === 'revoked' ? 'muted' : a.status === 'published' ? 'ok' : ''));
      });
    }
    await load(); items();
  };

  /* ================= winners (E4) ================= */
  panels.winners = async function (box) {
    box.textContent = ''; var runs = el('div', null, 'ec-list'), cands = el('div', null, 'ec-list'), cc = card('Collect winners from a released exam');
    var ex = select([['', 'Loading…']]), mode = select([['top_n', 'Top N students'], ['threshold', 'Minimum percentage']]), n = input('text', '', '3'), op = el('input'); op.type = 'checkbox'; op.checked = true;
    var opl = el('label', null, 'ec-check'); opl.appendChild(op); opl.appendChild(document.createTextNode(' Only students who passed'));
    var nf = field('Top how many?', n, 'Students with equal scores share a position (1, 1, 3).');
    mode.addEventListener('change', function () { nf.querySelector('label').textContent = mode.value === 'top_n' ? 'Top how many?' : 'Minimum percentage'; n.value = mode.value === 'top_n' ? '3' : '70'; });
    var f = el('form', null, 'ec-form'); f.noValidate = true; f.appendChild(field('Exam (results released)', ex)); f.appendChild(field('Rule', mode)); f.appendChild(nf); f.appendChild(opl);
    var go = el('button', 'Collect candidates', 'btn btn-green btn-sm'); go.type = 'submit'; f.appendChild(go); cc.appendChild(f);
    cc.appendChild(el('p', 'Nothing is awarded automatically. You review every candidate, confirm the list, then prepare draft awards.', 'hint'));
    f.addEventListener('submit', async function (e) {
      e.preventDefault(); var v = Number(n.value); var r = await call('admin_event_collect_winners', { p_event: id, p_exam: ex.value, p_mode: mode.value, p_top_n: mode.value === 'top_n' ? v : null, p_min_percentage: mode.value === 'threshold' ? v : null, p_only_passed: op.checked }, 'Candidates collected. Review them below.');
      if (r) { await loadRuns(); openRun(r.data); }
    });
    if (!ended() || ev.status === 'ended') box.appendChild(cc); box.appendChild(card('Winner lists')).appendChild(runs); box.appendChild(cands);
    var xs = await sb.rpc('admin_event_released_exams', { p_event: id }); ex.textContent = ''; (xs.data || []).forEach(function (x) { var o = el('option', x.title + ' (' + x.results + ' results)'); o.value = x.id; ex.appendChild(o); }); if (!(xs.data || []).length) { var o2 = el('option', 'No exam has released results yet'); o2.value = ''; ex.appendChild(o2); go.disabled = true; }
    async function loadRuns() {
      var r = await sb.rpc('admin_event_winner_runs', { p_event: id }); runs.textContent = ''; if (r.error) return; if (!r.data.length) { runs.appendChild(empty('No winner lists yet.')); return; }
      r.data.forEach(function (x) { runs.appendChild(row(x.exam_title, (x.mode === 'top_n' ? 'Top ' + x.top_n : '≥ ' + x.min_percentage + '%') + ' • ' + x.status + ' • ' + x.candidate_count + ' candidates • ' + x.confirmed + ' confirmed, ' + x.pending + ' pending • ' + x.prepared + ' awards prepared', [btn('Open', null, function () { openRun(x.id); })], x.status === 'cancelled' ? 'muted' : '')); });
    }
    async function openRun(runId) {
      var r = await sb.rpc('admin_event_winner_candidates', { p_run: runId }), rr = await sb.rpc('admin_event_winner_runs', { p_event: id }); if (r.error) { msg(NP.eventError(r.error), false); return; }
      var run = (rr.data || []).filter(function (x) { return x.id === runId; })[0]; cands.textContent = ''; var c = card('Candidates'); cands.appendChild(c); c.dataset.run = runId;
      r.data.forEach(function (x) {
        var acts = []; if (run.status === 'review') { acts.push(btn('Confirm', x.decision === 'confirmed' ? 'btn btn-green btn-sm' : 'btn btn-outline btn-sm', async function () { await call('admin_event_decide_candidate', { p_candidate: x.id, p_decision: 'confirmed' }, null, function () { return openRun(runId); }); })); acts.push(btn('Reject', x.decision === 'rejected' ? 'btn btn-gold btn-sm' : 'btn btn-outline btn-sm', async function () { await call('admin_event_decide_candidate', { p_candidate: x.id, p_decision: 'rejected' }, null, function () { return openRun(runId); }); })); }
        c.appendChild(row('#' + x.rank + '  ' + x.student_name, x.percentage + '% • ' + (x.passed ? 'passed' : 'not passed') + ' • ' + x.decision + (x.changed ? ' • RESULT CHANGED since collection' : '') + (x.award_id ? ' • award prepared' : ''), acts, x.decision === 'rejected' ? 'muted' : x.decision === 'confirmed' ? 'ok' : ''));
      });
      var a = el('div', null, 'ec-actions');
      if (run.status === 'review') a.appendChild(btn('Confirm this winner list', 'btn btn-green btn-sm', async function () { await call('admin_event_confirm_run', { p_run: runId }, 'Winner list confirmed.', function () { return loadRuns().then(function () { return openRun(runId); }); }); }));
      if (run.status === 'confirmed') {
        var kind = select([['cbt_recognition', 'CBT recognition'], ['recognition', 'General recognition']]), sc = el('input'); sc.type = 'checkbox'; var scl = el('label', null, 'ec-check'); scl.appendChild(sc); scl.appendChild(document.createTextNode(' Show scores publicly'));
        a.appendChild(kind); a.appendChild(scl);
        a.appendChild(btn('Prepare draft awards', 'btn btn-gold btn-sm', async function () { var r2 = await call('admin_event_prepare_winner_awards', { p_run: runId, p_kind: kind.value, p_show_score: sc.checked, p_name_mode: 'full' }, null); if (r2) { msg(r2.data.created + ' draft award(s) prepared. Publish them from the Awards tab.', true); await loadRuns(); await openRun(runId); } }));
      }
      c.appendChild(a);
    }
    await loadRuns();
  };

  /* ================= certificates (E5) ================= */
  panels.certificates = async function (box) {
    box.textContent = ''; var list = el('div', null, 'ec-list'), pc = card('Prepare certificates (drafts)');
    if (ev.status === 'scheduled' || ev.status === 'cancelled') { box.appendChild(el('p', 'Certificates are prepared during or after the event.', 'ec-note')); return; }
    var rs = select([['', 'Choose a confirmed winner list']]), mins = input('text', '', '0'), one = input('email', 'student@example.com'), ach = input('text', 'e.g. Outstanding Contribution');
    var ra = await sb.rpc('admin_event_winner_runs', { p_event: id }); (ra.data || []).filter(function (x) { return x.status === 'confirmed'; }).forEach(function (x) { var o = el('option', x.exam_title + ' (' + x.confirmed + ' winners)'); o.value = x.id; rs.appendChild(o); });
    var fw = el('div', null, 'ec-inline'); fw.appendChild(field('Winners', rs)); fw.appendChild(btn('Prepare for winners', 'btn btn-green btn-sm', async function () { if (!rs.value) { msg('Choose a confirmed winner list first.', false); return; } await call('admin_event_prepare_certificates', { p_event: id, p_source: 'winners', p_run: rs.value }, 'Draft certificates prepared.', load); }));
    var fa = el('div', null, 'ec-inline'); fa.appendChild(field('Attendees: minimum minutes in the room', mins)); fa.appendChild(btn('Prepare for attendees', 'btn btn-green btn-sm', async function () { await call('admin_event_prepare_certificates', { p_event: id, p_source: 'attendees', p_min_minutes: Number(mins.value) || 0 }, 'Draft certificates prepared.', load); }));
    var fo = el('div', null, 'ec-inline'); fo.appendChild(field('One student (e-mail)', one)); fo.appendChild(field('Achievement', ach)); fo.appendChild(btn('Prepare one', 'btn btn-green btn-sm', async function () { var s = await sb.rpc('admin_event_participants', { p_event: id, p_search: one.value, p_filter: null, p_limit: 5 }); var m = (s.data || []).filter(function (p) { return p.email.toLowerCase() === one.value.trim().toLowerCase(); })[0]; if (!m) { msg('That student is not a participant of this event. Add them in the Participants tab first.', false); return; } await call('admin_event_prepare_certificates', { p_event: id, p_source: 'one', p_student: m.student_id, p_achievement: ach.value }, 'Draft certificate prepared.', load); }));
    pc.appendChild(fw); pc.appendChild(fa); pc.appendChild(fo); box.appendChild(pc); var bar = el('div', null, 'ec-actions'); box.appendChild(bar); box.appendChild(list);
    async function load() {
      var r = await sb.rpc('admin_event_certificates', { p_event: id }); if (r.error) { msg(NP.eventError(r.error), false); return; } list.textContent = ''; bar.textContent = '';
      var drafts = r.data.filter(function (c) { return c.status === 'draft'; });
      if (drafts.length) bar.appendChild(btn('Approve and publish all ' + drafts.length + ' draft(s)', 'btn btn-gold btn-sm', async function () { if (window.confirm('Approve ' + drafts.length + ' certificate(s)? Students will see them and the QR codes become valid.')) await call('admin_event_approve_certificates', { p_event: id, p_ids: null }, 'Certificates approved.', load); }));
      if (!r.data.length) { list.appendChild(empty('No certificates yet.')); return; }
      r.data.forEach(function (c) {
        var acts = [];
        if (c.status === 'draft') { acts.push(btn('Fix name', null, async function () { var n = window.prompt('Name to print on the certificate:', c.student_name); if (n === null) return; await call('admin_event_correct_certificate_name', { p_cert: c.id, p_name: n }, 'Name corrected.', load); })); acts.push(btn('Approve', 'btn btn-green btn-sm', async function () { await call('admin_event_approve_certificates', { p_event: id, p_ids: [c.id] }, 'Certificate approved.', load); })); acts.push(btn('Delete', null, async function () { await call('admin_event_delete_certificate_draft', { p_cert: c.id }, 'Draft deleted.', load); })); }
        if (c.status === 'approved') acts.push(btn('Revoke', null, async function () { var w = window.prompt('Reason for revoking (5+ characters):', ''); if (w === null) return; await call('admin_event_revoke_certificate', { p_cert: c.id, p_reason: w }, 'Certificate revoked.', load); }));
        list.appendChild(row(c.student_name + ' — ' + c.achievement, c.certificate_no + ' • ' + c.status.toUpperCase() + (c.original_name ? ' • name corrected from "' + c.original_name + '"' : ''), acts, c.status === 'revoked' ? 'muted' : c.status === 'approved' ? 'ok' : ''));
      });
    }
    await load();
  };

  /* ================= chat (E6) ================= */
  panels.chat = async function (box) {
    box.textContent = ''; var last = 0, shown = {}, c = card('Live chat moderation'), log = el('div', null, 'ec-chat ec-chat-admin'), ctl = el('div', null, 'ec-actions'), info = el('p', '', 'hint'), mutes = el('div', null, 'ec-list');
    var form = el('form', null, 'ec-chat-form'), inp = el('input'), kind = el('input'), kl = el('label', null, 'ec-check'), send = el('button', 'Post', 'btn btn-navy btn-sm');
    inp.type = 'text'; inp.maxLength = 500; inp.placeholder = 'Message to the room…'; inp.setAttribute('aria-label', 'Message'); kind.type = 'checkbox'; kl.appendChild(kind); kl.appendChild(document.createTextNode(' Announcement')); send.type = 'submit';
    form.appendChild(inp); form.appendChild(kl); form.appendChild(send);
    box.appendChild(c); c.appendChild(ctl); c.appendChild(info); c.appendChild(log); if (ev.status === 'live') c.appendChild(form); box.appendChild(card('Muted students')).appendChild(mutes);
    form.addEventListener('submit', async function (e) { e.preventDefault(); if (!inp.value.trim()) return; var r = await call('admin_event_post_message', { p_event: id, p_body: inp.value, p_kind: kind.checked ? 'announcement' : 'message' }, null); if (r) { inp.value = ''; poll(); } });
    function drawMsg(m) {
      if (shown[m.id]) { var old = log.querySelector('[data-id="' + m.id + '"]'); if (old && m.deleted && !old.classList.contains('deleted')) old.classList.add('deleted'), old.querySelector('.ec-b-body').textContent = '[removed] ' + m.body; return; } shown[m.id] = 1; if (m.id > last) last = m.id;
      var b = el('div', null, 'ec-bubble' + (m.kind === 'announcement' ? ' announce' : '') + (m.author_role !== 'student' ? ' staff' : '') + (m.deleted ? ' deleted' : '')); b.dataset.id = m.id;
      b.appendChild(el('b', m.author_name + (m.author_role !== 'student' ? ' • ' + m.author_role : ''))); var t = el('span', (m.deleted ? '[removed] ' : '') + m.body, 'ec-b-body'); b.appendChild(t);
      if (m.author_role === 'student' && ev.status === 'live') { var a = el('div', null, 'ec-bubble-actions'); a.appendChild(btn('Delete', null, async function () { var w = window.prompt('Reason for removing this message (optional):', ''); if (w === null) return; await call('admin_event_delete_message', { p_message: m.id, p_reason: w }, 'Message removed.', function () { b.classList.add('deleted'); t.textContent = '[removed] ' + m.body; }); }));
        a.appendChild(btn('Mute 10 min', null, async function () { await call('admin_event_mute_student', { p_event: id, p_student: m.author_id, p_minutes: 10, p_reason: 'Muted from chat' }, 'Student muted for 10 minutes.', poll); })); b.appendChild(a); }
      log.appendChild(b); log.scrollTop = log.scrollHeight;
    }
    async function poll() {
      var r = await sb.rpc('admin_event_chat', { p_event: id, p_after: 0, p_limit: 1000 }); if (r.error) return; var d = r.data;
      d.messages.forEach(drawMsg); info.textContent = d.count + ' message(s), ' + d.deleted + ' removed. Chat is ' + (ev.chat_enabled ? 'ON' : 'OFF') + '. Messages are kept ' + ev.chat_retention_days + ' days. Unpublished transcripts are visible to administrators only.';
      mutes.textContent = ''; if (!d.mutes.length) mutes.appendChild(empty('Nobody is muted.')); d.mutes.forEach(function (m) { mutes.appendChild(row(m.name, m.until_at ? 'until ' + ec.fmtTime(m.until_at) : 'until the event ends', [btn('Unmute', null, async function () { await call('admin_event_unmute_student', { p_event: id, p_student: m.student_id }, 'Student unmuted.', poll); })])); });
      ctl.textContent = '';
      if (!ended()) ctl.appendChild(btn(ev.chat_enabled ? 'Switch chat OFF' : 'Switch chat ON', ev.chat_enabled ? 'btn btn-outline btn-sm' : 'btn btn-green btn-sm', async function () { await call('admin_event_set_chat', { p_event: id, p_enabled: !ev.chat_enabled }, ev.chat_enabled ? 'Chat is now off.' : 'Chat is now on.', async function () { await loadEvent(); await poll(); }); }));
      if (ev.status === 'ended') ctl.appendChild(btn(d.transcript_published ? 'Hide transcript from students' : 'Approve transcript for students', 'btn btn-gold btn-sm', async function () { await call('admin_event_set_transcript', { p_event: id, p_published: !d.transcript_published }, d.transcript_published ? 'Transcript hidden.' : 'Transcript approved. Students see it only if the event history is published too.', poll); }));
      ctl.appendChild(btn('Delete messages older than the retention period', null, async function () { if (window.confirm('Permanently delete old chat messages of ALL events beyond their retention period?')) { var r2 = await call('admin_event_purge_chat', {}, null); if (r2) msg(r2.data + ' old message(s) deleted.', true); } }));
    }
    await poll(); if (ev.status === 'live') every('c', 4000, poll);
  };

  /* ================= feedback (E7) ================= */
  panels.feedback = async function (box) {
    box.textContent = ''; var r = await sb.rpc('admin_event_feedback_summary', { p_event: id }); if (r.error) { msg(NP.eventError(r.error), false); return; } var d = r.data, c = card('Feedback summary');
    if (ev.status !== 'ended') c.appendChild(el('p', 'Students can give feedback after the event ends.', 'ec-note'));
    var st = el('div', null, 'ec-stats'); [['Responses', d.responses + ' of ' + d.attended], ['Organisation', d.organization_avg != null ? d.organization_avg + ' / 5' : '–'], ['Chat', d.chat_avg != null ? d.chat_avg + ' / 5' : '–'], ['Awards', d.awards_avg != null ? d.awards_avg + ' / 5' : '–']].forEach(function (x) { var s = el('div', null, 'ec-stat'); s.appendChild(el('strong', String(x[1]))); s.appendChild(el('span', x[0])); st.appendChild(s); });
    c.appendChild(st); box.appendChild(c); var sc = card('Comments (anonymous)'); if (!d.suggestions.length) sc.appendChild(empty('No comments yet.')); d.suggestions.forEach(function (s) { var n = el('div', null, 'ec-announce'); n.appendChild(el('p', s.text)); sc.appendChild(n); }); box.appendChild(sc);
    if (ev.status === 'ended') { var hc = card('Event history'); hc.appendChild(el('p', ev.history_published ? 'The record of this event is published to students.' : 'The record is not published yet. Publish it from Event Center > Event history.', 'hint')); var link = el('a', 'Open event history', 'btn btn-outline btn-sm'); link.href = 'admin-event-center.html'; hc.appendChild(link); box.appendChild(hc); }
  };

  /* ================= tabs ================= */
  function showTab(t) {
    tab = t; stopTimers(); document.querySelectorAll('.ec-tab').forEach(function (b) { b.setAttribute('aria-selected', b.dataset.tab === t ? 'true' : 'false'); });
    var box = $('#er-body'); box.textContent = ''; box.appendChild(ec.skeleton(1)); panels[t](box).catch(function () { box.textContent = ''; msg('Something went wrong. Please refresh the page.', false); });
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#admin-er')) return; id = new URLSearchParams(location.search).get('id');
    try {
      var g = await NP.adminGuard(m, 'admin-event-room.html' + location.search); if (!g) return; sb = g.sb; m.hidden = true; $('#admin-er').hidden = false;
      me = g.user.id;
      var tabs = $('#er-tabs'); TABS.forEach(function (x) { var b = el('button', x[1], 'ec-tab'); b.type = 'button'; b.setAttribute('role', 'tab'); b.dataset.tab = x[0]; b.id = 'tab-' + x[0]; b.addEventListener('click', function () { showTab(x[0]); }); tabs.appendChild(b); });
      if (!id) { $('#er-title').textContent = 'No event chosen'; return; }
      if (await loadEvent()) showTab('participants');
    } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the event room. Please refresh the page.'; }
  });
})();
