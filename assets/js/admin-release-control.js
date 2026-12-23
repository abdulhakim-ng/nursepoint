/* NursePoint Academy - Results Release Control (admin): change release time, emergency release, emergency announcement, e-mail status and history.
   Convenience UI only: every rule, permission and e-mail comes from the database (migration 0021) and the send-notifications Edge Function. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, exam = null, ov = null, busy = false;
  var ERR = { already_released: 'The results of this examination are already released.', release_time_not_future: 'The new release time must be in the future. Use "Release Now" if you want to release results immediately.',
    release_time_unchanged: 'That is the same release time as now.', no_recipients: 'There are no students to e-mail for this examination.', invalid_input: 'Please check the values you entered.' };
  function err(e) { var m = String((e && e.message) || ''); for (var k in ERR) if (m.indexOf(k) > -1) return ERR[k]; return NP.examError(e); }
  function key() { return (window.crypto && crypto.randomUUID) ? crypto.randomUUID() : 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, function (c) { var r = Math.random() * 16 | 0; return (c === 'x' ? r : (r & 3 | 8)).toString(16); }); }
  var pending = {};   // idempotency keys: a double click or a retry of the same request reuses the same key
  function msg(t, ok) { var s = $('#rc-msg'); s.textContent = t; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !t; }
  function counts(o) { o = o || {}; var n = 0; for (var k in o) n += o[k]; return n; }
  function emailLine(o) {
    var t = counts(o); if (!t) return 'No e-mails';
    var parts = []; ['pending', 'sending', 'sent', 'delivered', 'failed', 'bounced'].forEach(function (k) { if (o[k]) parts.push(o[k] + ' ' + k); }); return parts.join(', ');
  }
  /* Run the sender once. "sent" only means the provider accepted the message. */
  async function sendQueued() {
    var r = await NP.callFn(sb, 'send-notifications', { exam_id: exam });
    if (r.status === 200 && r.json) return 'E-mails: ' + r.json.sent + ' accepted by the e-mail provider' + (r.json.will_retry ? ', ' + r.json.will_retry + ' will be retried automatically when you press "Send queued e-mails"' : '') + (r.json.failed ? ', ' + r.json.failed + ' failed' : '') + '. "Accepted" does not prove delivery.';
    if (r.json && r.json.error === 'email_not_configured') return 'E-mails are queued but NOT sent yet: e-mail sending is not configured. They will go out once it is set up and you press "Send queued e-mails".';
    return 'E-mails are queued but could not be sent right now. You can press "Send queued e-mails" to try again.';
  }
  function modal(title, bodyNodes, okLabel, danger) {
    return new Promise(function (resolve) {
      var back = el('div', null, 'modal-back'), box = el('div', null, 'modal'); box.setAttribute('role', 'dialog'); box.setAttribute('aria-modal', 'true'); box.setAttribute('aria-label', title);
      box.appendChild(el('h3', title)); bodyNodes.forEach(function (n) { box.appendChild(n); });
      var row = el('div', null, 'row-actions'), ok = el('button', okLabel, 'btn ' + (danger ? 'btn-danger' : 'btn-green') + ' btn-sm'), no = el('button', 'Cancel', 'btn btn-outline btn-sm'); ok.type = 'button'; no.type = 'button'; ok.id = 'rc-confirm-ok'; no.id = 'rc-confirm-cancel';
      function done(v) { back.remove(); document.removeEventListener('keydown', onKey); resolve(v); }
      function onKey(e) { if (e.key === 'Escape') done(false); }
      ok.addEventListener('click', function () { done(true); }); no.addEventListener('click', function () { done(false); }); document.addEventListener('keydown', onKey);
      row.appendChild(ok); row.appendChild(no); box.appendChild(row); back.appendChild(box); document.body.appendChild(back); no.focus();
    });
  }
  function para(t) { return el('p', t); }
  function history(box, title, items, render) {
    box.appendChild(el('h4', title)); if (!items.length) { box.appendChild(el('p', 'Nothing yet.', 'hint')); return; }
    items.forEach(function (x) { box.appendChild(el('p', render(x), 'book-meta')); });
  }
  async function load() {
    exam = $('#xr-exam').value; var box = $('#rc'); box.hidden = !exam; if (!exam) return;
    var r = await sb.rpc('admin_release_overview', { p_exam: exam }); if (r.error) { msg(err(r.error), false); return; } ov = r.data;
    var chip = $('#rc-state'); chip.textContent = ov.state; chip.className = 'chip ' + (ov.state === 'RELEASED' ? 'chip-ok' : ov.state === 'RESCHEDULED' ? 'chip-warn' : '');
    $('#rc-hold').hidden = !ov.hold; $('#rc-current').textContent = NP.fmtDT(ov.release_at);
    $('#rc-last').textContent = ov.release_changed_at ? NP.fmtDT(ov.release_changed_at) + ' (' + ov.release_changes + (ov.release_changes === 1 ? ' change' : ' changes') + ')' : 'Never changed';
    $('#rc-emails').textContent = emailLine(ov.email);
    var released = ov.state === 'RELEASED';
    $('#rc-a-btn').disabled = released; $('#rc-b-btn').disabled = released || ov.phase !== 'closed'; $('#rc-a-note').textContent = released ? 'Results are already released, so the release time can no longer be changed.' : '';
    $('#rc-b-note').textContent = released ? 'Results are already released.' : (ov.phase !== 'closed' ? 'Available once the examination and its late window have ended.' : '');
    $('#rc-new').value = NP.toLocalInput(ov.release_at);
    var h = $('#rc-history'); h.textContent = '';
    history(h, 'Release history', ov.events, function (x) {
      return NP.fmtDate(x.at) + ' - ' + x.admin + ' - ' + (x.action === 'rescheduled' ? 'changed the release time from ' + NP.fmtDT(x.old_release_at) + ' to ' + NP.fmtDT(x.new_release_at) + (x.reason ? '. Reason: ' + x.reason : '') : 'released the results now (planned: ' + NP.fmtDT(x.old_release_at) + ')') + '. E-mails: ' + emailLine(x.email) + '.';
    });
    history(h, 'Emergency announcement history', ov.announcements, function (x) { return NP.fmtDate(x.at) + ' - ' + x.admin + ' - "' + x.title + '" to ' + x.recipients + ' students. E-mails: ' + emailLine(x.email) + '.'; });
  }
  async function doA() {
    if (busy) return; var v = NP.fromLocalInput($('#rc-new').value); if (!v) { msg('Choose the new release date and time.', false); return; }
    var why = $('#rc-reason').value.trim();
    var ok = await modal('Change the release time?', [para('Examination: ' + ov.title), para('Current release: ' + NP.fmtDT(ov.release_at)), para('New release: ' + NP.fmtDT(v)),
      para('About ' + ov.audience_all + ' students will be e-mailed the new date. Results will NOT be released by this change.')], 'Save and notify students', false);
    if (!ok) return; busy = true;
    try {
      pending.a = pending.a || key();
      var r = await sb.rpc('admin_reschedule_results', { p_exam: exam, p_release_at: v, p_reason: why || null, p_key: pending.a });
      if (r.error) { msg(err(r.error), false); return; } pending.a = null;
      var line = await sendQueued(); msg('Release time updated (' + (r.data.queued) + ' e-mails queued). ' + line, true); $('#rc-reason').value = '';
    } finally { busy = false; await load(); if (window.NPXR) await window.NPXR.refresh(); }
  }
  async function doB() {
    if (busy) return;
    var ok = await modal('Release Now (Emergency Release)', [para('Examination: ' + ov.title), para('Students with results who will be e-mailed: ' + ov.audience_completed), para('Planned release: ' + NP.fmtDT(ov.release_at)),
      para('Results will become available to students IMMEDIATELY and the scheduled release will be cancelled. This cannot be undone.')], 'Release results now', true);
    if (!ok) return; busy = true;
    try {
      pending.b = pending.b || key();
      var r = await sb.rpc('admin_emergency_release', { p_exam: exam, p_key: pending.b });
      if (r.error) { msg(err(r.error), false); return; } pending.b = null;
      var line = await sendQueued(); msg('Results released. ' + r.data.queued + ' e-mails queued. ' + line, true);
    } finally { busy = false; await load(); if (window.NPXR) await window.NPXR.refresh(); }
  }
  function previewText() {
    var t = $('#rc-ann-title').value.trim(), m = $('#rc-ann-msg').value.trim(), box = $('#rc-preview'); box.textContent = '';
    if (t.length < 3 || m.length < 10) { box.hidden = false; box.appendChild(el('p', 'Write a title (3+ characters) and a message (10+ characters) first.', 'hint')); return false; }
    box.hidden = false; box.appendChild(el('p', 'Preview of the e-mail', 'hint'));
    var card = el('div', null, 'mail-preview'); card.appendChild(el('div', 'NURSEPOINT ACADEMY', 'mp-head')); var b = el('div', null, 'mp-body');
    b.appendChild(el('p', 'Hello [student name],')); b.appendChild(el('h4', t)); m.split(/\n{2,}/).forEach(function (p) { b.appendChild(el('p', p)); });
    b.appendChild(el('p', 'Regarding: ' + ov.title, 'book-meta')); b.appendChild(el('p', 'Important: this announcement does NOT mean that examination results have been released. Results are released separately and you will be notified.', 'mp-note'));
    b.appendChild(el('p', 'Button: Open my dashboard', 'book-meta')); card.appendChild(b); box.appendChild(card); box.appendChild(el('p', 'Subject: Announcement: ' + t, 'book-meta')); return true;
  }
  async function doC() {
    if (busy) return; if (!previewText()) return; var t = $('#rc-ann-title').value.trim(), m = $('#rc-ann-msg').value.trim();
    var ok = await modal('Send this announcement?', [para('Examination: ' + ov.title), para('Title: ' + t), para('Recipients: ' + ov.audience_all + ' students'),
      para('Results will stay UNRELEASED and the release time will NOT change. The e-mail says clearly that results have not been released.')], 'Send announcement now', false);
    if (!ok) return; busy = true;
    try {
      pending.c = pending.c || key();
      var r = await sb.rpc('admin_create_announcement', { p_exam: exam, p_title: t, p_message: m, p_key: pending.c });
      if (r.error) { msg(err(r.error), false); return; } pending.c = null;
      var line = await sendQueued(); msg('Announcement recorded for ' + r.data.queued + ' students. ' + line, true); $('#rc-ann-title').value = ''; $('#rc-ann-msg').value = ''; $('#rc-preview').hidden = true;
    } finally { busy = false; await load(); }
  }
  async function sendNow() {
    if (busy) return; busy = true; try { msg(await sendQueued(), true); } finally { busy = false; await load(); }
  }
  async function retryFailed() {
    if (busy) return; busy = true;
    try { var r = await sb.rpc('admin_retry_failed_emails', { p_exam: exam }); if (r.error) { msg(err(r.error), false); return; } msg(r.data + ' failed e-mails put back in the queue. ' + await sendQueued(), true); } finally { busy = false; await load(); }
  }
  async function showLog() {
    var box = $('#rc-log'); box.hidden = false; box.textContent = ''; var r = await sb.rpc('admin_email_log', { p_exam: exam, p_limit: 100 }); if (r.error) { box.appendChild(el('p', err(r.error), 'hint')); return; }
    box.appendChild(el('h4', 'E-mail log (latest 100)')); if (!r.data.length) box.appendChild(el('p', 'No e-mails yet.', 'hint'));
    var KIND = { schedule_changed: 'Schedule changed', results_released: 'Results released', announcement: 'Announcement' };
    r.data.forEach(function (x) { box.appendChild(el('p', KIND[x.kind] + ' - ' + x.student_name + ' <' + x.email + '> - ' + x.status.toUpperCase() + (x.attempts ? ' (tries: ' + x.attempts + ')' : '') + (x.provider_message_id ? ' - id ' + x.provider_message_id : '') + (x.error ? ' - ' + x.error : ''), 'book-meta')); });
  }
  function toggle(id) { ['rc-a', 'rc-b', 'rc-c'].forEach(function (p) { $('#' + p).hidden = p !== id || !$('#' + p).hidden; }); }
  NP.initReleaseControl = function (client) {
    sb = client;
    $('#rc-tab-a').addEventListener('click', function () { toggle('rc-a'); }); $('#rc-tab-b').addEventListener('click', function () { toggle('rc-b'); }); $('#rc-tab-c').addEventListener('click', function () { toggle('rc-c'); });
    $('#rc-a-btn').addEventListener('click', doA); $('#rc-b-btn').addEventListener('click', doB); $('#rc-c-preview').addEventListener('click', previewText); $('#rc-c-btn').addEventListener('click', doC);
    $('#rc-send').addEventListener('click', sendNow); $('#rc-retry').addEventListener('click', retryFailed); $('#rc-showlog').addEventListener('click', showLog);
    $('#xr-exam').addEventListener('change', function () { $('#rc-log').hidden = true; load(); });
    return load();
  };
  NP.reloadReleaseControl = load;
})();
