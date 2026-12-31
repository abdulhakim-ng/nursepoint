/* NursePoint Academy - Event Center (Stage E1): administrator page. Create, edit, cancel, start and end events, nominate a host, restrict an event by
   department / programme / level, publish event history, and review the activity log. The database enforces every rule (migration 0023). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, ec = NP.ec, sb = null, events = [], hosts = [], cat = [], depts = [], editing = null, tab = 'overview';

  function msg(t, ok) { var s = $('#ev-msg'); s.textContent = t || ''; s.className = 'ec-form-status ' + (t ? 'show ' + (ok ? 'ok' : 'err') : ''); if (t) s.scrollIntoView({ behavior: 'smooth', block: 'nearest' }); }
  function btn(label, cls, fn) { var b = el('button', label, cls); b.type = 'button'; b.addEventListener('click', fn); return b; }

  /* ---------- data ---------- */
  async function loadAll() {
    var r = await Promise.all([sb.rpc('admin_events'), sb.rpc('admin_event_overview'), sb.rpc('admin_event_hosts')]);
    if (r[0].error) { msg(NP.eventError(r[0].error), false); return; }
    events = r[0].data || []; hosts = r[2].data || []; stats(r[1].data || {}); render();
  }
  function stats(o) {
    $('#st-live').textContent = o.live != null ? o.live : '–'; $('#st-sched').textContent = o.scheduled != null ? o.scheduled : '–'; $('#st-ended').textContent = o.ended != null ? o.ended : '–';
    $('#st-canc').textContent = o.cancelled != null ? o.cancelled : '–'; $('#st-stud').textContent = o.active_students != null ? o.active_students : '–';
  }

  /* ---------- actions ---------- */
  async function act(label, fn, okText) {
    msg(''); var r = await fn(); if (r.error) { msg(NP.eventError(r.error), false); await loadAll(); return; } msg(okText, true); await loadAll();
  }
  function start(x) { if (!window.confirm('Start "' + x.title + '" now? Students will see it as LIVE.')) return; act('start', function () { return sb.rpc('admin_start_event', { p_event: x.id }); }, 'The event is now live.'); }
  function end(x) { if (!window.confirm('End "' + x.title + '"? This cannot be undone.')) return; act('end', function () { return sb.rpc('admin_end_event', { p_event: x.id }); }, 'The event has ended. You can now publish its history.'); }
  function cancelBox(x, card) {
    var old = card.querySelector('.ec-cancel'); if (old) { old.remove(); return; }
    var f = el('form', null, 'ec-form ec-cancel'); f.noValidate = true; var fl = el('div', null, 'ec-field'), l = el('label', 'Reason for cancelling (shown only to administrators)'), t = el('textarea'); t.maxLength = 500; t.required = true; t.style.minHeight = '80px'; t.setAttribute('aria-label', 'Reason for cancelling');
    fl.appendChild(l); fl.appendChild(t); f.appendChild(fl);
    var a = el('div', null, 'ec-actions'), ok = el('button', 'Confirm cancellation', 'btn btn-navy btn-sm'); ok.type = 'submit'; a.appendChild(ok); a.appendChild(btn('Keep event', 'btn btn-outline btn-sm', function () { f.remove(); })); f.appendChild(a);
    f.addEventListener('submit', async function (e) {
      e.preventDefault(); msg(''); ok.disabled = true; var r = await sb.rpc('admin_cancel_event', { p_event: x.id, p_reason: t.value }); ok.disabled = false;
      if (r.error) { msg(NP.eventError(r.error), false); if (r.error.message.indexOf('reason_required') < 0) await loadAll(); return; }   /* a short reason keeps the box open */
      msg('The event was cancelled.', true); await loadAll();
    });
    card.querySelector('.ec-event-body').appendChild(f); t.focus();
  }

  /* ---------- cards ---------- */
  function adminCard(x) {
    var acts = [], c;
    if (x.status === 'scheduled') {
      acts.push(btn('Start event', 'btn btn-green btn-sm', function () { start(x); }));
      acts.push(btn('Edit', 'btn btn-outline btn-sm', function () { openForm(x); }));
      acts.push(btn('Cancel', 'btn btn-outline btn-sm', function () { cancelBox(x, c); }));
    } else if (x.status === 'live') {
      acts.push(btn('End event', 'btn btn-gold btn-sm', function () { end(x); }));
      acts.push(btn('Edit', 'btn btn-outline btn-sm', function () { openForm(x); }));
    }
    if (x.status === 'live' || x.status === 'ended') { var rm = el('a', 'Open event room', 'btn btn-navy btn-sm'); rm.href = 'admin-event-room.html?id=' + encodeURIComponent(x.id); acts.unshift(rm); }
    else if (x.status === 'scheduled') { var rm2 = el('a', 'Event room', 'btn btn-outline btn-sm'); rm2.href = 'admin-event-room.html?id=' + encodeURIComponent(x.id); acts.push(rm2); }
    c = ec.card(x, { admin: true, actions: acts }); return c;
  }
  function fill(box, list, emptyIcon, emptyTitle, emptyText) {
    box.textContent = ''; if (!list.length) { box.appendChild(ec.empty(emptyIcon, emptyTitle, emptyText)); return; }
    list.forEach(function (x) { box.appendChild(adminCard(x)); });
  }
  function by(s) { return events.filter(function (x) { return x.status === s; }); }

  /* ---------- history tab ---------- */
  function histCard(x) {
    var c = ec.card(x, { admin: true }), body = c.querySelector('.ec-event-body');
    if (x.status !== 'ended') return c;
    var f = el('form', null, 'ec-form'); f.noValidate = true;
    var fl = el('div', null, 'ec-field'), l = el('label', 'Approved record for students (optional summary shown in Event History)'), t = el('textarea'); t.maxLength = 2000; t.value = x.history_note || ''; t.style.minHeight = '80px'; t.setAttribute('aria-label', 'History note');
    fl.appendChild(l); fl.appendChild(t); f.appendChild(fl);
    var st = el('p', x.history_published ? 'Visible to eligible students in Event History.' : 'Hidden from students.', 'ec-modal-note');
    var a = el('div', null, 'ec-actions'); f.appendChild(st);
    var pub = el('button', x.history_published ? 'Save note' : 'Publish to students', 'btn btn-green btn-sm'); pub.type = 'submit'; a.appendChild(pub);
    if (x.history_published) a.appendChild(btn('Hide from students', 'btn btn-outline btn-sm', function () { act('hide', function () { return sb.rpc('admin_set_event_history', { p_event: x.id, p_published: false, p_note: t.value }); }, 'The history is now hidden from students.'); }));
    f.appendChild(a);
    f.addEventListener('submit', function (e) { e.preventDefault(); act('pub', function () { return sb.rpc('admin_set_event_history', { p_event: x.id, p_published: true, p_note: t.value }); }, 'The history is published to eligible students.'); });
    body.appendChild(f); return c;
  }

  /* ---------- activity tab ---------- */
  var ACT = { event_created: 'Event created', event_updated: 'Event edited', event_started: 'Event started', event_ended: 'Event ended', event_cancelled: 'Event cancelled', event_host_set: 'Host changed', history_published: 'History published', history_hidden: 'History hidden' };
  async function loadAudit() {
    var box = $('#ev-audit'); box.textContent = ''; var r = await sb.rpc('admin_event_audit', { p_limit: 100 });
    if (r.error) { box.appendChild(el('p', NP.eventError(r.error))); return; }
    if (!(r.data || []).length) { box.appendChild(ec.empty('clock', 'No activity yet', 'Every important action will be recorded here.')); return; }
    var ul = el('ul', null, 'ec-list'); r.data.forEach(function (a) {
      var li = el('li'); li.appendChild(el('strong', (ACT[a.action] || a.action) + (a.event_title ? ' - ' + a.event_title : ''))); li.appendChild(el('small', (a.admin_name || 'Administrator') + ' • ' + new Date(a.created_at).toLocaleString('en-GB', { dateStyle: 'medium', timeStyle: 'short' }))); ul.appendChild(li);
    }); box.appendChild(ul);
  }

  /* ---------- render ---------- */
  function render() {
    var live = by('live'), sch = by('scheduled');
    fill($('#ov-live'), live, 'live', 'No live event right now', 'When you start an event it appears here.');
    fill($('#ov-up'), sch.slice(0, 3), 'calendar', 'No upcoming events', 'Create an event to get started.');
    $('#ov-live-sec').hidden = !live.length;
    var sel = $('#mg-filter').value, list = events.filter(function (x) { return !sel || x.status === sel; });
    fill($('#mg-list'), list, 'calendar', 'No events', sel ? 'There are no events with this status.' : 'Create your first event.');
    var past = events.filter(function (x) { return x.status === 'ended' || x.status === 'cancelled'; }), hb = $('#hi-list'); hb.textContent = '';
    if (!past.length) hb.appendChild(ec.empty('flag', 'No past events yet', 'Ended and cancelled events are kept here.')); else past.forEach(function (x) { hb.appendChild(histCard(x)); });
  }

  /* ---------- tabs ---------- */
  var KEYS = ['overview', 'manage', 'prepare', 'live', 'awards', 'certs', 'audience', 'comms', 'reports', 'history', 'activity'];
  function showTab(n) {
    tab = n; KEYS.forEach(function (k) { var b = $('#tab-' + k), p = $('#panel-' + k); if (b) b.setAttribute('aria-selected', String(k === n)); if (p) p.hidden = k !== n; });
    if (n === 'activity') loadAudit();
    window.dispatchEvent(new CustomEvent('ws:tab', { detail: n }));
  }
  window.NP.adminShowTab = showTab;

  /* ---------- form ---------- */
  function F() { return { title: $('#ev-title'), desc: $('#ev-desc'), start: $('#ev-start'), end: $('#ev-end'), cap: $('#ev-cap'), ret: $('#ev-ret'), root: $('#ev-form') }; }
  function opt(sel, v, t) { var o = el('option', t); o.value = v; sel.appendChild(o); }
  function fillSelect(sel, items, first) { sel.textContent = ''; opt(sel, '', first); items.forEach(function (i) { opt(sel, i.id, i.name); }); }
  function cascade(keep) {
    var d = $('#ev-dep').value, p = $('#ev-prog'), l = $('#ev-lvl');
    var progs = cat.filter(function (x) { return x.department_id === d; }); fillSelect(p, progs, 'All programmes'); p.disabled = !d;
    if (keep && keep.programme_id) p.value = keep.programme_id;
    var pr = cat.filter(function (x) { return x.id === p.value; })[0]; fillSelect(l, pr ? pr.levels : [], 'All levels'); l.disabled = !pr;
    if (keep && keep.level_id) l.value = keep.level_id;
  }
  function openForm(x) {
    showTab('manage'); editing = x || null; var live = x && x.status === 'live'; msg('');
    $('#form-title').textContent = x ? (live ? 'Edit live event' : 'Edit event') : 'Create an event';
    $('#form-note').hidden = !live; var f = F(); f.root.reset();
    fillSelect($('#ev-dep'), depts, 'All departments');
    var h = $('#ev-host'); h.textContent = ''; hosts.forEach(function (a) { opt(h, a.id, a.full_name); });
    f.title.value = x ? x.title : ''; f.desc.value = x ? x.description : ''; f.start.value = x ? NP.toLocalInput(x.starts_at) : ''; f.end.value = x && x.expected_end_at ? NP.toLocalInput(x.expected_end_at) : '';
    f.cap.value = x ? x.participant_cap : 150; f.ret.value = x ? x.chat_retention_days : 90;
    var th = x ? ec.theme(x) : 'navy'; Array.prototype.forEach.call(f.root.querySelectorAll('input[name=theme]'), function (r) { r.checked = r.value === th; });
    if (x) { $('#ev-dep').value = x.department_id || ''; cascade(x); } else cascade(null);
    h.value = x ? (x.host_id || '') : (hosts.some(function (a) { return a.id === window.__adminId; }) ? window.__adminId : (hosts[0] ? hosts[0].id : ''));
    ['title', 'start', 'end'].forEach(function (k) { f[k].disabled = !!live; }); ['ev-dep', 'ev-prog', 'ev-lvl'].forEach(function (id) { if (live) $('#' + id).disabled = true; });
    Array.prototype.forEach.call(f.root.querySelectorAll('input[name=theme]'), function (r) { r.disabled = !!live; });
    $('#sheet').hidden = false; $('#sheet').scrollIntoView({ behavior: 'smooth' }); f.title.focus();
  }
  async function submit(e) {
    e.preventDefault(); var f = F(), live = editing && editing.status === 'live', theme = f.root.querySelector('input[name=theme]:checked');
    var start = NP.fromLocalInput(f.start.value), end = f.end.value ? NP.fromLocalInput(f.end.value) : null;
    var cap = f.cap.value.trim(), ret = f.ret.value.trim();
    if (!live && f.title.value.trim().length < 3) { msg('The title needs at least 3 characters.', false); return; }
    if (!live && !start) { msg('Please choose the date and time the event starts.', false); return; }
    if (end && start && new Date(end) <= new Date(start)) { msg('The expected end must be after the start.', false); return; }
    if (!/^\d+$/.test(cap) || +cap < 1 || +cap > 200) { msg('The participant limit must be a whole number from 1 to 200.', false); return; }
    if (!/^\d+$/.test(ret) || +ret < 1 || +ret > 365) { msg('Chat records can be kept for 1 to 365 days.', false); return; }
    var p = { description: f.desc.value, expected_end_at: end, participant_cap: +cap, chat_retention_days: +ret };
    if (!live) { p.title = f.title.value.trim(); p.starts_at = start; p.banner_theme = theme ? theme.value : 'navy'; p.department_id = $('#ev-dep').value || null; p.programme_id = $('#ev-prog').value || null; p.level_id = $('#ev-lvl').value || null; }
    if (editing) p.id = editing.id; else p.host_id = $('#ev-host').value || null;
    var b = f.root.querySelector('button[type=submit]'); b.disabled = true;
    var r = await sb.rpc('admin_save_event', { p: p });
    if (!r.error && editing && $('#ev-host').value && $('#ev-host').value !== editing.host_id) r = await sb.rpc('admin_set_event_host', { p_event: editing.id, p_host: $('#ev-host').value });
    b.disabled = false; if (r.error) { msg(NP.eventError(r.error), false); return; }
    $('#sheet').hidden = true; msg(editing ? 'The event was updated.' : 'The event was created.', true); editing = null; await loadAll();
  }

  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#admin-ec')) return;
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb; NP.adminSb = sb; window.__adminId = g.user.id; m.hidden = true; $('#admin-ec').hidden = false; if (NP.initEventSignature) NP.initEventSignature(sb);
      $('#ec-welcome').textContent = 'Welcome, ' + ((g.admin && g.admin.full_name) || 'Administrator');
      KEYS.forEach(function (k) { $('#tab-' + k).addEventListener('click', function () { showTab(k); }); });
      $('#mg-filter').addEventListener('change', render); $('#ev-form').addEventListener('submit', submit);
      $('#ev-dep').addEventListener('change', function () { cascade(null); }); $('#ev-prog').addEventListener('change', function () { cascade(null); });
      $('#btn-new').addEventListener('click', function () { showTab('manage'); openForm(null); }); $('#btn-new2').addEventListener('click', function () { openForm(null); });
      $('#btn-close').addEventListener('click', function () { $('#sheet').hidden = true; editing = null; });
      var d = await sb.from('departments').select('id,name').order('name'); depts = d.data || [];
      var c = await sb.rpc('admin_programme_catalog'); cat = c.error ? [] : (c.data || []);
      ['#ov-live', '#ov-up'].forEach(function (s) { $(s).appendChild(ec.skeleton(1)); });
      await loadAll(); window.dispatchEvent(new Event('ws:ready'));
    } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the Event Center. Please refresh the page.'; }
  });
})();
