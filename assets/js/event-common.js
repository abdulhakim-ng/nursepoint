/* NursePoint Academy - Event Center (Stage E1): shared display helpers for the admin and student pages.
   Display only: the database decides who may see or do anything. All text from the database is inserted with textContent (never as HTML). */
(function () {
  'use strict';
  var NP = window.NP, el = NP.el;
  var MSG = {
    event_not_found: 'This event was not found, or it is not open to you.',
    event_not_editable: 'This event has ended or been cancelled, so it can no longer be edited.',
    event_bad_state: 'That action is not possible for the event in its current state. Please refresh the page.',
    event_not_ended: 'History can only be published after the event has ended.',
    reason_required: 'Please write a reason of at least 5 characters.',
    invalid_host: 'The host must be an active administrator.',
    invalid_restriction: 'The programme or level you chose does not belong to the selected department or programme.',
    ev_start_required: 'Please choose the date and time the event starts.',
    ev_title_len: 'The title needs between 3 and 150 characters.',
    ev_desc_len: 'The description is too long (4000 characters at most).',
    ev_note_len: 'The history note is too long (2000 characters at most).',
    ev_end_after: 'The expected end must be after the start.',
    ev_cap: 'The participant limit must be between 1 and 200 (the Free plan allows 200 live connections in total).',
    ev_retention: 'Chat records can be kept for 1 to 365 days.',
    ev_theme: 'Please choose one of the banner colours.',
    ev_restrict_prog: 'Choose a department before choosing a programme.',
    ev_restrict_lvl: 'Choose a programme before choosing a level.',
    event_full: 'The live room is full right now. Please wait a moment and try again.',
    registration_blocked: 'An administrator has removed you from this event.',
    event_not_live: 'This event is not live.',
    event_closed: 'This event is closed.',
    not_checked_in: 'Please join the live room first.',
    not_registered: 'Please register for this event first.',
    chat_disabled: 'Chat is switched off for now.',
    muted: 'You cannot send messages right now.',
    rate_limited: 'Please wait a moment before sending another message.',
    invalid_message: 'Write a message of 1 to 500 characters.',
    duplicate_award: 'This student already has that award.',
    award_not_editable: 'Published awards cannot be edited. Revoke the award instead.',
    award_bad_state: 'That award is not in the right state for this action.',
    not_event_host: 'Only the event host can do this. Nominate yourself as host first if needed.',
    book_not_available: 'That book or study material is not published or is the wrong type.',
    exam_required: 'Choose the exam this recognition is for.',
    student_not_eligible: 'That student is not eligible for this event.',
    student_not_found: 'No student was found with that e-mail address.',
    student_not_active: 'That student account is not active.',
    use_certificates: 'Event certificates are made in the Certificates tab.',
    exam_not_released: 'The results of that exam have not been released yet.',
    pending_candidates: 'Confirm or reject every candidate first.',
    no_confirmed_candidates: 'Confirm at least one candidate first.',
    run_not_confirmed: 'Confirm the winner list first.',
    run_not_in_review: 'That winner list is already confirmed or closed.',
    results_changed: 'A result changed after the winners were collected. Collect the winners again.',
    invalid_name: 'Enter a real name of 2 to 100 characters (no e-mail address or long numbers).',
    certificate_not_editable: 'That certificate can no longer be changed.',
    feedback_not_allowed: 'Feedback is open to people who attended, after the event ends.',
    not_event_ended: 'This is only possible after the event has ended.',
  };
  NP.eventError = function (err) {
    if (!err) return '';
    var m = String(err.message || '');
    for (var k in MSG) if (m.indexOf(k) > -1) return MSG[k];
    if (err.code === '42501') return 'You are not allowed to do that.';
    if (err.code === '22007' || err.code === '22008') return 'The date or time is not valid.';
    if (err.code === '23514' || err.code === '22023') return 'One of the values is not valid.';
    return 'Something went wrong. Please try again.';
  };

  var ec = NP.ec = {};
  ec.THEMES = [['navy', 'Navy'], ['gold', 'Gold'], ['emerald', 'Emerald'], ['royal', 'Royal blue']];
  ec.icon = function (name, cls) {
    var s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'); s.setAttribute('class', 'ec-ic ' + (cls || '')); s.setAttribute('aria-hidden', 'true');
    var u = document.createElementNS('http://www.w3.org/2000/svg', 'use'); u.setAttribute('href', '#ec-' + name); s.appendChild(u); return s;
  };
  ec.LABEL = { scheduled: 'Scheduled', live: 'Live', ended: 'Ended', cancelled: 'Cancelled' };
  ec.pill = function (status) { var p = el('span', ec.LABEL[status] || status, 'ec-pill ' + status); return p; };
  ec.fmtDate = function (iso) { try { return new Date(iso).toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' }); } catch (e) { return ''; } };
  ec.fmtTime = function (iso) { try { return new Date(iso).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' }); } catch (e) { return ''; } };
  ec.when = function (x) { return ec.fmtDate(x.starts_at) + ' at ' + ec.fmtTime(x.starts_at); };
  ec.audience = function (x) {
    if (!x.department_id) return 'Open to all active students';
    var s = x.department_name || 'One department';
    if (x.programme_id) s += ' • ' + (x.programme_name || 'One programme');
    if (x.level_id) s += ' • ' + (x.level_name || 'One level');
    return 'Restricted to ' + s;
  };
  ec.initials = function (n) { var p = String(n || '?').trim().split(/\s+/); return ((p[0] || '?')[0] + (p.length > 1 ? p[p.length - 1][0] : '')).toUpperCase(); };
  ec.theme = function (x) { return ['navy', 'gold', 'emerald', 'royal'].indexOf(x.banner_theme) > -1 ? x.banner_theme : 'navy'; };
  ec.banner = function (x, big) {
    var b = el('div', null, 'ec-banner ' + ec.theme(x) + (big ? ' big' : ''));
    var top = el('div', null, 'ec-banner-top'), d = new Date(x.starts_at), db = el('div', null, 'ec-datebadge');
    db.appendChild(el('b', String(d.getDate()))); db.appendChild(el('i', d.toLocaleDateString('en-GB', { month: 'short' })));
    top.appendChild(db); top.appendChild(ec.pill(x.status)); b.appendChild(top);
    var h = el('h3', x.title); if (big) { h.style.fontSize = 'clamp(1.35rem,5vw,1.9rem)'; } b.appendChild(h);
    return b;
  };
  /* A premium event card shared by the admin and student pages. opts.href makes the title area a link; opts.actions is an array of elements. */
  ec.card = function (x, opts) {
    opts = opts || {};
    var c = el('article', null, 'ec-card ec-event' + (x.status === 'live' ? ' is-live' : '') + (x.status === 'cancelled' ? ' is-cancelled' : ''));
    c.appendChild(ec.banner(x));
    var body = el('div', null, 'ec-event-body');
    if (x.description) body.appendChild(el('p', x.description, 'ec-desc'));
    var ul = el('ul', null, 'ec-meta');
    function row(icon, text, small) { var li = el('li'); li.appendChild(ec.icon(icon)); var d = el('div'); d.appendChild(document.createTextNode(text)); if (small) d.appendChild(el('small', small)); li.appendChild(d); ul.appendChild(li); }
    row('calendar', ec.fmtDate(x.starts_at), ec.fmtTime(x.starts_at) + (x.expected_end_at ? ' - ' + ec.fmtTime(x.expected_end_at) : ''));
    row('host', 'Host: ' + (x.host_name || 'To be announced'));
    row('users', ec.audience(x), opts.admin && x.eligible_count != null ? x.eligible_count + ' eligible student' + (x.eligible_count === 1 ? '' : 's') : null);
    if (opts.admin && x.status === 'cancelled' && x.cancel_reason) row('x', 'Cancelled: ' + x.cancel_reason);
    body.appendChild(ul);
    if (opts.href) { var a = el('a', 'View details', 'btn btn-outline btn-sm'); a.href = opts.href; var w = el('div', null, 'ec-actions'); w.appendChild(a); (opts.actions || []).forEach(function (n) { w.appendChild(n); }); body.appendChild(w); }
    else if (opts.actions && opts.actions.length) { var w2 = el('div', null, 'ec-actions'); opts.actions.forEach(function (n) { w2.appendChild(n); }); body.appendChild(w2); }
    c.appendChild(body); return c;
  };
  ec.empty = function (icon, title, text) {
    var d = el('div', null, 'ec-empty'); d.appendChild(ec.icon(icon)); d.appendChild(el('h3', title)); d.appendChild(el('p', text)); return d;
  };
  ec.skeleton = function (n) { var f = document.createDocumentFragment(); for (var i = 0; i < (n || 2); i++) f.appendChild(el('div', null, 'ec-skel')); return f; };
  ec.countdownParts = function (ms) {
    if (ms < 0) ms = 0; var s = Math.floor(ms / 1000);
    return [[Math.floor(s / 86400), 'Days'], [Math.floor(s % 86400 / 3600), 'Hours'], [Math.floor(s % 3600 / 60), 'Minutes'], [s % 60, 'Seconds']];
  };
})();
