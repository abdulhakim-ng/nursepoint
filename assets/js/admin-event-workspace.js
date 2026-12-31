/* NursePoint Academy - Event Center redesign: administrator WORKSPACE (sections Command Center, Preparation, Live Operations, Awards, Certificates, Audience,
   Communications, Reports). Every action calls a database function (migrations 0023-0031); this file only shows state and sends the administrator's choices. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, ec = NP.ec, sb = null, events = [], cur = '', sec = 'overview', stage = null, sumT = null, listsKey = '', liveBox = null;
  var EVSEC = { prepare: 1, live: 1, awards: 1, certs: 1, audience: 1, comms: 1, reports: 1 };
  var TITLE = { overview: 'Command Center', manage: 'Event Portfolio', prepare: 'Event Preparation', live: 'Live Event Operations', awards: 'Awards and Recognition', certs: 'Certificates Management', audience: 'Audience and Attendance', comms: 'Communications', reports: 'Event Reports', history: 'Event Archive', activity: 'Event Settings' };
  var STX = { speaker_busy: 'Another speaker is already speaking.', duplicate_speaker: 'That student already has an active speaking slot.', student_not_eligible: 'That student is not eligible for this event.', queue_full: 'The queue is full (200 items).', nothing_queued: 'There is nothing left in the queue.', slot_bad_state: 'That is no longer possible. Please refresh.', event_not_live: 'The event must be live first.', event_bad_state: 'This event is no longer open for changes.' };
  function E(e) { var m = String((e && e.message) || ''); for (var k in STX) if (m.indexOf(k) > -1) return STX[k]; return NP.eventError(e); }
  function btn(label, cls, fn) { var b = el('button', label, cls || 'btn btn-outline btn-sm'); b.type = 'button'; if (fn) b.addEventListener('click', function () { fn(b); }); return b; }
  function card(title, extra) { var c = el('section', null, 'eu-card' + (extra ? ' ' + extra : '')); if (title) c.appendChild(el('h3', title)); return c; }
  function say(c, t, ok) { var n = c.querySelector('.eu-note'); if (!n) { n = el('p', '', 'eu-note'); n.setAttribute('role', 'status'); c.appendChild(n); } n.textContent = t || ''; n.className = 'eu-note ' + (t ? (ok ? 'ok' : 'err') : ''); }
  function field(label, node, id) { var f = el('div', null, 'ec-field'), l = el('label', label); node.id = id; l.htmlFor = id; f.appendChild(l); f.appendChild(node); return f; }
  function inp(type, max, ph) { var i = el('input'); i.type = type; if (max) i.maxLength = max; if (ph) i.placeholder = ph; return i; }
  function selOpts(sel, list, first) { sel.textContent = ''; if (first != null) { var o0 = el('option', first); o0.value = ''; sel.appendChild(o0); } list.forEach(function (x) { var o = el('option', x[1]); o.value = x[0]; sel.appendChild(o); }); }
  function curEv() { return events.filter(function (x) { return x.id === cur; })[0] || null; }
  function row(left, sub, tagTxt, tagCls) { var r = el('div', null, 'eu-row'), g = el('div', null, 'grow'); g.appendChild(el('strong', left)); if (sub) g.appendChild(el('small', sub)); r.appendChild(g); if (tagTxt) r.appendChild(el('span', tagTxt, 'eu-tag ' + (tagCls || tagTxt))); return r; }
  function mins(s) { return Math.round(s / 6) / 10 + ' min'; }
  async function act(c, fn, ok, after) { say(c, ''); var r = await fn(); if (r && r.error) { say(c, E(r.error), false); return null; } if (ok) say(c, ok, true); if (after) await after(r); return r || {}; }
  function titleCase(k) { return k.replace(/_/g, ' ').replace(/^./, function (m) { return m.toUpperCase(); }); }
  function kv(o) { var c = el('div', null, 'eu-kpis'); Object.keys(o || {}).forEach(function (k) { var v = o[k]; if (v !== null && typeof v === 'object') return; var d = el('div', null, 'eu-kpi'); d.appendChild(el('strong', v == null ? '–' : String(v))); d.appendChild(el('span', titleCase(k))); c.appendChild(d); }); return c; }

  /* ---------- events, summary, notifications ---------- */
  async function loadEvents() {
    var r = await sb.rpc('admin_events'); events = (r.data || []).filter(function (x) { return x.status !== 'cancelled'; });
    var s = $('#ws-event'), keep = cur; selOpts(s, events.map(function (x) { return [x.id, x.title + ' (' + x.status + ')']; }));
    var pick = events.filter(function (x) { return x.id === keep; })[0] || events.filter(function (x) { return x.status === 'live'; })[0] || events.filter(function (x) { return x.status === 'scheduled'; })[0] || events[0];
    cur = pick ? pick.id : ''; s.value = cur;
  }
  async function summary() {
    var r = await sb.rpc('admin_event_command_summary'); if (r.error || !r.data) return; var d = r.data;
    ['total', 'upcoming', 'live', 'completed', 'participants', 'awards'].forEach(function (k) { var n = $('#kp-' + k); if (n) n.textContent = d[k] != null ? d[k] : '–'; });
    var p = $('#eu-livepill'); p.className = 'eu-pill-live ' + (d.live_event ? 'on' : 'off'); p.textContent = d.live_event ? 'Live Event: ' + d.live_event.title : 'No live event'; consoleBox(d);
  }
  function consoleBox(d) {
    var box = $('#ws-console'); if (!box) return; box.textContent = ''; var c = card(d.live_event ? 'Live now' : 'Live console');
    if (d.live_event) {
      c.appendChild(el('p', d.live_event.title + ' \u2022 ' + d.live_event.online + ' online now')); var b = btn('Open live operations', 'btn btn-green btn-sm', function () { cur = d.live_event.id; $('#ws-event').value = cur; NP.adminShowTab('live'); }); c.appendChild(b);
    } else c.appendChild(el('p', 'No event is live. Prepare the presentation, speakers and certificates in Event Preparation, then start the event from Live Event Operations.', 'hint'));
    box.appendChild(c);
  }
  async function loadBell() {
    var r = await sb.rpc('my_event_notifications', { p_limit: 30 }); if (r.error) return; var n = $('#eu-bell-n'); n.textContent = r.data.unread; n.hidden = !r.data.unread; $('#eu-bell').dataset.items = JSON.stringify(r.data.items || []);
  }
  function openBell() {
    var box = $('#eu-bellbox'), b = $('#eu-bell'), open = box.hidden; box.hidden = !open; b.setAttribute('aria-expanded', String(open)); if (!open) return;
    box.textContent = ''; var items = JSON.parse(b.dataset.items || '[]'); if (!items.length) box.appendChild(el('p', 'No notifications yet.', 'hint'));
    items.forEach(function (x) { var d = el('div', null, 'eu-notif' + (x.read ? '' : ' unread')); d.appendChild(el('b', x.title)); if (x.body) d.appendChild(el('span', x.body)); box.appendChild(d); });
    sb.rpc('event_notifications_mark_read', { p_ids: null }).then(loadBell);
  }

  /* ---------- previews ---------- */
  var sigP = null;
  async function preview(holder, itemId) {
    holder.textContent = ''; var r = await sb.rpc('admin_stage_preview', { p_item: itemId }); if (r.error) { holder.appendChild(el('p', E(r.error), 'eu-note err')); return; }
    var it = r.data, d = el('div', null, 'eu-preview'); d.appendChild(el('h4', 'Preview (only you can see this)'));
    if (it.certificate) { var img = new Image(); img.alt = 'Certificate preview: ' + it.certificate.student_name; sigP = sigP || NP.getEventSignature(sb); img.src = NP.eventCertPreview(await NP.eventCertCanvas(it.certificate, await sigP)); d.appendChild(img); }
    else { d.appendChild(el('strong', it.title)); if (it.body) d.appendChild(el('p', it.body)); }
    holder.appendChild(d);
  }

  /* ---------- queue ---------- */
  async function queueList(c, o) {
    var box = c.querySelector('.eu-q'); if (!box) { box = el('div', null, 'eu-q'); c.appendChild(box); }
    var pv = c.querySelector('.eu-pvh'); if (!pv) { pv = el('div', null, 'eu-pvh'); c.appendChild(pv); }
    var r = await sb.rpc('admin_stage_queue', { p_event: cur }); box.textContent = ''; if (r.error) { say(c, E(r.error)); return []; }
    var list = r.data || []; if (!list.length) box.appendChild(el('p', 'The queue is empty. Add announcements, slides, awards and certificates here.', 'hint'));
    list.forEach(function (i, idx) {
      var x = row(i.title, i.kind + (i.certificate ? ' \u2022 ' + i.certificate.student_name : ''), i.status, i.status), p = el('span', String(idx + 1), 'eu-pos'); x.insertBefore(p, x.firstChild);
      x.dataset.item = i.id; x.appendChild(btn('Preview', 'btn btn-outline btn-sm', function () { preview(pv, i.id); }));
      if (o && o.publish) x.appendChild(btn('Publish to event', 'btn btn-green btn-sm', function () { act(c, function () { return sb.rpc('admin_stage_publish', { p_item: i.id }); }, 'Published to the event.', function () { return o.after(); }); }));
      if (!o || !o.publish) {
        x.appendChild(btn('\u2191', 'btn btn-outline btn-sm', function () { act(c, function () { return sb.rpc('admin_stage_move_item', { p_item: i.id, p_dir: -1 }); }, '', function () { return queueList(c, o); }); })); x.lastChild.setAttribute('aria-label', 'Move up');
        x.appendChild(btn('\u2193', 'btn btn-outline btn-sm', function () { act(c, function () { return sb.rpc('admin_stage_move_item', { p_item: i.id, p_dir: 1 }); }, '', function () { return queueList(c, o); }); })); x.lastChild.setAttribute('aria-label', 'Move down');
        if (i.status === 'queued') x.appendChild(btn('Remove', 'btn btn-outline btn-sm', function () { if (!window.confirm('Remove "' + i.title + '" from the queue?')) return; act(c, function () { return sb.rpc('admin_stage_delete_item', { p_item: i.id }); }, 'Removed.', function () { return queueList(c, o); }); }));
      }
      box.appendChild(x);
    }); return list;
  }

  /* ---------- Event Preparation ---------- */
  async function prepare(box) {
    box.textContent = ''; if (!cur) { box.appendChild(ec.empty('calendar', 'No event selected', 'Create an event in Event Portfolio first.')); return; }
    var q = card('Presentation queue'); q.appendChild(el('p', 'Prepare everything before the event. During the event you publish one item at a time; the queue never reaches students until you publish an item.', 'hint'));
    var f = el('form', null, 'eu-form'), kind = el('select'), t = inp('text', 150), b = el('textarea'); b.maxLength = 1000; selOpts(kind, [['announcement', 'Announcement'], ['slide', 'Slide / message']]);
    f.appendChild(field('Type', kind, 'pq-kind')); f.appendChild(field('Title', t, 'pq-title')); f.appendChild(field('Text (optional)', b, 'pq-body'));
    var add = el('button', 'Add to queue', 'btn btn-gold btn-sm'); add.type = 'submit'; f.appendChild(add);
    f.addEventListener('submit', function (e) { e.preventDefault(); if (t.value.trim().length < 1) { say(q, 'Please enter a title.'); return; } act(q, function () { return sb.rpc('admin_stage_add_item', { p_event: cur, p: { kind: kind.value, title: t.value, body: b.value } }); }, 'Added to the queue.', function () { t.value = ''; b.value = ''; return queueList(q); }); });
    q.appendChild(f); box.appendChild(q); queueList(q);
    /* certificates */
    var pr = await sb.rpc('admin_event_participants', { p_event: cur, p_filter: 'registered' }), studs = (pr.data || []).map(function (s) { return [s.student_id, s.full_name + ' (' + s.email + ')']; });
    var cc = card('Prepare a certificate in advance'); cc.appendChild(el('p', 'Creates a draft Event Certificate (same design and signature as official certificates). It is approved and sent to the student only when you publish it on stage.', 'hint'));
    var cf = el('form', null, 'eu-form'), ss = el('select'), ac = inp('text', 200, 'e.g. Anatomy Examination'); selOpts(ss, studs, 'Choose a student'); cf.appendChild(field('Student', ss, 'pc-student')); cf.appendChild(field('Achievement', ac, 'pc-ach'));
    var cb = el('button', 'Prepare certificate and queue it', 'btn btn-gold btn-sm'); cb.type = 'submit'; cf.appendChild(cb);
    cf.addEventListener('submit', function (e) { e.preventDefault(); if (!ss.value || ac.value.trim().length < 3) { say(cc, 'Choose a student and describe the achievement.'); return; }
      act(cc, function () { return sb.rpc('admin_stage_prepare_certificate', { p_event: cur, p_student: ss.value, p_achievement: ac.value.trim() }); }, 'Certificate prepared and queued.', function () { ac.value = ''; return queueList(q); }); });
    cc.appendChild(cf); box.appendChild(cc);
    /* speakers */
    var sp = card('Speaking session plan'); sp.appendChild(el('p', 'Choose students, their order and how long each may speak. Invitations are sent only when you invite them during the event.', 'hint'));
    var plan = [], pl = el('div', null, 'eu-plan'), sf = el('form', null, 'eu-form'), ss2 = el('select'), dur = inp('text', 3, '5'); dur.inputMode = 'numeric'; dur.value = '5'; selOpts(ss2, studs, 'Choose a student');
    sf.appendChild(field('Student', ss2, 'sp-student')); sf.appendChild(field('Minutes (0.5 to 30)', dur, 'sp-min'));
    var sa = el('button', 'Add speaker', 'btn btn-outline btn-sm'); sa.type = 'submit'; sf.appendChild(sa);
    function drawPlan() { pl.textContent = ''; if (!plan.length) pl.appendChild(el('p', 'No planned speakers yet.', 'hint'));
      plan.forEach(function (p, i) { var r = row(p.name, mins(p.duration_seconds)), n = el('span', String(i + 1), 'eu-pos'); r.insertBefore(n, r.firstChild); r.appendChild(btn('\u2191', 'btn btn-outline btn-sm', function () { if (i) { plan.splice(i - 1, 0, plan.splice(i, 1)[0]); drawPlan(); } })); r.appendChild(btn('Remove', 'btn btn-outline btn-sm', function () { plan.splice(i, 1); drawPlan(); })); pl.appendChild(r); }); }
    sf.addEventListener('submit', function (e) { e.preventDefault(); var m = parseFloat(dur.value); if (!ss2.value || !(m >= 0.5 && m <= 30)) { say(sp, 'Choose a student and a time from 0.5 to 30 minutes.'); return; }
      if (plan.some(function (p) { return p.student_id === ss2.value; })) { say(sp, 'That student is already in the plan.'); return; } say(sp, ''); plan.push({ student_id: ss2.value, name: ss2.options[ss2.selectedIndex].text.split(' (')[0], duration_seconds: Math.round(m * 60) }); drawPlan(); });
    sp.appendChild(sf); sp.appendChild(pl); var sv = btn('Save speaker plan', 'btn btn-green btn-sm', function () { act(sp, function () { return sb.rpc('admin_speaking_plan', { p_event: cur, p: plan.map(function (p) { return { student_id: p.student_id, duration_seconds: p.duration_seconds }; }) }); }, 'Speaker plan saved.', loadSlots); }); sp.appendChild(sv);
    var sl = el('div', null, 'eu-slots'); sp.appendChild(sl);
    async function loadSlots() { var r = await sb.rpc('admin_speaking_slots', { p_event: cur }); sl.textContent = ''; var all = r.data || []; if (all.length) sl.appendChild(el('h4', 'Speakers on record'));
      all.forEach(function (s) { sl.appendChild(row(s.position + '. ' + s.student_name, mins(s.duration_seconds), s.status, s.status)); });
      plan = all.filter(function (s) { return s.status === 'planned'; }).map(function (s) { return { student_id: s.student_id, name: s.student_name, duration_seconds: s.duration_seconds }; }); drawPlan(); }
    await loadSlots(); box.appendChild(sp);
  }

  /* ---------- Live Event Operations ---------- */
  async function live(box) {
    box.textContent = ''; var ev = curEv(); if (!ev) { box.appendChild(ec.empty('live', 'No event selected', 'Create an event in Event Portfolio first.')); return; }
    var top = card(ev.title), st = el('p', 'Status: ' + ev.status, 'hint'); top.appendChild(st);
    var ctl = el('div', null, 'eu-ctl'); top.appendChild(ctl); box.appendChild(top);
    function reload() { return loadEvents().then(function () { return live(box); }); }
    if (ev.status === 'scheduled') ctl.appendChild(btn('Start Event', 'btn btn-green', function () { if (!window.confirm('Start "' + ev.title + '" now? Students will see it as LIVE.')) return; act(top, function () { return sb.rpc('admin_start_event', { p_event: ev.id }); }, 'The event is now live.', function () { summary(); return reload(); }); }));
    if (ev.status === 'live') ctl.appendChild(btn('End Event', 'btn btn-gold', function () { if (!window.confirm('End "' + ev.title + '"? This cannot be undone.')) return; act(top, function () { return sb.rpc('admin_end_event', { p_event: ev.id }); }, 'The event has ended.', function () { summary(); return reload(); }); }));
    if (ev.status === 'ended') { top.appendChild(el('p', 'This event has ended. Open Event Reports or Event Archive.', 'hint')); }
    var g = el('div', null, 'eu-live-grid'), left = el('div', null, 'eu-grid'), right = el('div', null, 'eu-grid'); g.appendChild(left); g.appendChild(right); box.appendChild(g);
    var stBox = el('div'); left.appendChild(stBox); var on = ev.status === 'live', ps = card('Presentation controls'); left.appendChild(ps);
    var pc = el('div', null, 'eu-ctl'); ps.appendChild(pc);
    var qc = card('Presentation queue'), spc = card('Speaking session'); right.appendChild(qc); right.appendChild(spc);
    var after = async function () { if (stage) await stage.refresh(); await lists(); };
    async function lists() { await queueList(qc, { publish: true, after: after }); await slots(); }
    function ctrl(label, cls, fn) { var b = btn(label, cls || 'btn btn-outline', function () { act(ps, fn, '', after); }); b.disabled = !on; pc.appendChild(b); return b; }
    ctrl('Previous', '', function () { return sb.rpc('admin_stage_previous', { p_event: cur }); });
    ctrl('Present Next', 'btn btn-green', function () { return sb.rpc('admin_stage_next', { p_event: cur }); });
    ctrl('Pause', '', function () { return sb.rpc('admin_stage_set_state', { p_event: cur, p_action: 'pause' }); });
    ctrl('Continue', '', function () { return sb.rpc('admin_stage_set_state', { p_event: cur, p_action: 'resume' }); });
    ctrl('End Presentation', 'btn btn-gold', function () { if (!window.confirm('End the presentation? Students will see the closing screen.')) return { error: null, data: null }; return sb.rpc('admin_stage_set_state', { p_event: cur, p_action: 'end' }); });
    var dis = btn('Open Discussion', 'btn btn-outline', function () { var openNow = dis.dataset.open !== '1'; act(ps, function () { return sb.rpc('admin_event_set_chat', { p_event: cur, p_enabled: openNow }); }, openNow ? 'Discussion is open.' : 'Discussion is closed.', async function () { dis.dataset.open = openNow ? '1' : '0'; dis.textContent = openNow ? 'Close Discussion' : 'Open Discussion'; }); }); dis.id = 'lv-discussion'; dis.disabled = !on; dis.dataset.open = ev.chat_enabled ? '1' : '0'; if (ev.chat_enabled) dis.textContent = 'Close Discussion'; pc.appendChild(dis);
    ps.appendChild(el('p', 'Quick present: publishes the next waiting item of that type.', 'hint')); var qp = el('div', null, 'eu-ctl'); ps.appendChild(qp);
    [['Show Announcement', ['announcement', 'slide']], ['Present Award', ['award']], ['Next Certificate', ['certificate']]].forEach(function (x) {
      var b = btn(x[0], 'btn btn-outline', async function () { var r = await sb.rpc('admin_stage_queue', { p_event: cur }), it = (r.data || []).filter(function (i) { return i.status === 'queued' && x[1].indexOf(i.kind) > -1; })[0];
        if (!it) { say(ps, 'Nothing of that type is waiting in the queue.'); return; } act(ps, function () { return sb.rpc('admin_stage_publish', { p_item: it.id }); }, 'Published to the event.', after); }); b.disabled = !on; qp.appendChild(b); });
    ps.appendChild(el('div'));
    /* speaking controls */
    async function slots() {
      var r = await sb.rpc('admin_speaking_slots', { p_event: cur }), keep = spc.querySelector('.eu-note'); spc.textContent = ''; spc.appendChild(el('h3', 'Speaking session')); if (keep) spc.appendChild(keep);
      var list = r.data || []; if (!list.length) spc.appendChild(el('p', 'No speakers planned. Plan them in Event Preparation.', 'hint'));
      list.forEach(function (s) {
        var x = row(s.position + '. ' + s.student_name, mins(s.duration_seconds) + (s.remaining_seconds != null ? ' \u2022 ' + Math.floor(s.remaining_seconds / 60) + ':' + String(s.remaining_seconds % 60).padStart(2, '0') + ' left' : ''), s.status, s.status); x.dataset.slot = s.id;
        function c2(label, action, secs) { x.appendChild(btn(label, 'btn btn-outline btn-sm', function () { act(spc, function () { return sb.rpc('admin_speaking_control', { p_slot: s.id, p_action: action, p_seconds: secs || null }); }, '', after); })); }
        if (s.status === 'planned') x.appendChild(btn('Invite', 'btn btn-green btn-sm', function () { act(spc, function () { return sb.rpc('admin_speaking_invite', { p_slot: s.id }); }, 'Invitation sent.', after); }));
        if (s.status === 'invited') { c2('Cancel invitation', 'cancel'); }
        if (s.status === 'speaking') { c2('+1 min', 'extend', 60); c2('Pause', 'pause'); c2('Skip', 'skip'); c2('End', 'end'); }
        if (s.status === 'paused') { c2('Resume', 'resume'); c2('Skip', 'skip'); c2('End', 'end'); }
        spc.appendChild(x);
      });
      var inv = btn('Invite next speaker', 'btn btn-gold btn-sm', function () { act(spc, function () { return sb.rpc('admin_speaking_invite_next', { p_event: cur }); }, 'Invitation sent.', after); }); inv.disabled = !on; spc.appendChild(inv);
    }
    if (stage) stage.stop(); stage = NP.eventStageView(stBox, { sb: sb, eventId: cur, admin: true, onState: function (s) { var k = s.stage.version + '|' + JSON.stringify(s.speaking.current && [s.speaking.current.id, s.speaking.current.status, s.speaking.current.duration_seconds]) + (s.speaking.next ? s.speaking.next.id : '') + s.speaking.messages.length; if (k !== listsKey) { listsKey = k; lists(); } } });
    liveBox = box; await lists(); stage.start();
  }
  function stopLive() { if (stage) { stage.stop(); stage = null; } liveBox = null; listsKey = ''; }

  /* ---------- Awards / Certificates ---------- */
  async function awards(box) {
    box.textContent = ''; if (!cur) { box.appendChild(ec.empty('trophy', 'No event selected', 'Create an event first.')); return; }
    var c = card('Awards'); c.appendChild(el('p', 'Create and publish awards (including book and learning-material awards) in the event room. Here you can add prepared awards to the presentation queue.', 'hint'));
    var a = el('a', 'Open event room tools', 'btn btn-navy btn-sm'); a.href = 'admin-event-room.html?id=' + encodeURIComponent(cur); c.appendChild(a); box.appendChild(c);
    var r = await sb.rpc('admin_event_awards', { p_event: cur }), list = (r.data && r.data.awards) || r.data || []; if (!Array.isArray(list)) list = [];
    var lc = card('Prepared awards'); if (!list.length) lc.appendChild(el('p', 'No awards yet.', 'hint'));
    list.forEach(function (w) { var x = row(w.title, (w.student_name || '') + (w.kind ? ' \u2022 ' + w.kind : ''), w.status, w.status);
      if (w.status !== 'revoked') x.appendChild(btn('Add to queue', 'btn btn-outline btn-sm', function () { act(lc, function () { return sb.rpc('admin_stage_add_item', { p_event: cur, p: { kind: 'award', award_id: w.id } }); }, 'Added to the presentation queue.'); })); lc.appendChild(x); });
    box.appendChild(lc);
  }
  async function certs(box) {
    box.textContent = ''; if (!cur) { box.appendChild(ec.empty('award', 'No event selected', 'Create an event first.')); return; }
    var c = card('Certificates'); c.appendChild(el('p', 'Drafts are approved and sent to the student when published on stage (or approved in the event room). Only the owner can download or print the official certificate.', 'hint'));
    var a = el('a', 'Open event room tools', 'btn btn-navy btn-sm'); a.href = 'admin-event-room.html?id=' + encodeURIComponent(cur); c.appendChild(a); box.appendChild(c);
    var r = await sb.rpc('admin_event_certificates', { p_event: cur }), list = r.data || [], lc = card('Event certificates'); if (!list.length) lc.appendChild(el('p', 'No certificates yet. Prepare them in Event Preparation.', 'hint'));
    list.forEach(function (w) { var x = row(w.student_name, w.achievement + ' \u2022 ' + w.certificate_no, w.status, w.status);
      if (w.status !== 'revoked') x.appendChild(btn('Add to queue', 'btn btn-outline btn-sm', function () { act(lc, function () { return sb.rpc('admin_stage_add_item', { p_event: cur, p: { kind: 'certificate', certificate_id: w.id } }); }, 'Added to the presentation queue.'); })); lc.appendChild(x); });
    box.appendChild(lc);
  }

  /* ---------- Audience / Communications / Reports ---------- */
  async function audience(box) {
    box.textContent = ''; if (!cur) { box.appendChild(ec.empty('users', 'No event selected', 'Create an event first.')); return; }
    var s = await sb.rpc('admin_event_stats', { p_event: cur }); var c = card('Attendance'); if (s.data) c.appendChild(kv(s.data)); box.appendChild(c);
    var lc = card('Participants'), f = el('form', null, 'eu-form'), em = inp('email', 160, 'student@email.com'); f.appendChild(field('Add a student by email', em, 'au-email'));
    var ab = el('button', 'Add student', 'btn btn-gold btn-sm'); ab.type = 'submit'; f.appendChild(ab);
    f.addEventListener('submit', function (e) { e.preventDefault(); if (!em.value.trim()) return; act(lc, function () { return sb.rpc('admin_event_add_participant', { p_event: cur, p_email: em.value.trim() }); }, 'Student added.', function () { em.value = ''; return audience(box); }); });
    lc.appendChild(f); var r = await sb.rpc('admin_event_participants', { p_event: cur }), list = r.data || []; if (!list.length) lc.appendChild(el('p', 'Nobody has registered yet.', 'hint'));
    list.forEach(function (p) { lc.appendChild(row(p.full_name, p.email + ' \u2022 ' + p.minutes + ' min' + (p.online ? ' \u2022 online' : ''), p.status === 'removed' ? 'removed' : (p.sessions ? 'attended' : 'registered'), p.status === 'removed' ? 'cancelled' : (p.sessions ? 'completed' : 'planned'))); }); box.appendChild(lc);
  }
  async function comms(box) {
    box.textContent = ''; if (!cur) { box.appendChild(ec.empty('chat', 'No event selected', 'Create an event first.')); return; }
    var c = card('Announcements'); c.appendChild(el('p', 'Announcements appear to registered students in the event room (they are in-app only; no email is sent). Add one to the queue to show it on the big screen too.', 'hint'));
    var f = el('form', null, 'eu-form'), t = el('textarea'); t.maxLength = 1000; f.appendChild(field('Message', t, 'cm-body'));
    var ab = el('button', 'Post announcement', 'btn btn-gold btn-sm'); ab.type = 'submit'; var qb = btn('Add to presentation queue', 'btn btn-outline btn-sm', function () { if (!t.value.trim()) { say(c, 'Write the announcement first.'); return; } act(c, function () { return sb.rpc('admin_stage_add_item', { p_event: cur, p: { kind: 'announcement', title: t.value.trim().slice(0, 80), body: t.value.trim() } }); }, 'Added to the presentation queue.'); });
    f.appendChild(ab); f.appendChild(qb); f.addEventListener('submit', function (e) { e.preventDefault(); if (!t.value.trim()) { say(c, 'Write the announcement first.'); return; } act(c, function () { return sb.rpc('admin_event_post_message', { p_event: cur, p_body: t.value.trim(), p_kind: 'announcement' }); }, 'Announcement posted.', function () { t.value = ''; }); });
    c.appendChild(f); box.appendChild(c);
    var m = card('Moderation'); m.appendChild(el('p', 'Chat moderation, muting and transcripts are in the event room.', 'hint')); var a = el('a', 'Open event room tools', 'btn btn-navy btn-sm'); a.href = 'admin-event-room.html?id=' + encodeURIComponent(cur); m.appendChild(a); box.appendChild(m);
  }
  async function reports(box) {
    box.textContent = ''; if (!cur) { box.appendChild(ec.empty('star', 'No event selected', 'Create an event first.')); return; }
    var s = await sb.rpc('admin_event_stats', { p_event: cur }), c = card('Participation'); if (s.data) c.appendChild(kv(s.data)); box.appendChild(c);
    var f = await sb.rpc('admin_event_feedback_summary', { p_event: cur }), fc = card('Feedback'); if (f.error || !f.data) fc.appendChild(el('p', 'Feedback appears here after the event.', 'hint')); else fc.appendChild(kv(f.data)); box.appendChild(fc);
  }

  /* ---------- navigation ---------- */
  var RENDER = { prepare: prepare, live: live, awards: awards, certs: certs, audience: audience, comms: comms, reports: reports };
  async function show() {
    $('#eu-title').textContent = TITLE[sec] || ''; $('#eu-evbar').hidden = !EVSEC[sec]; $('#eu-kpis').hidden = sec !== 'overview';
    if (sec !== 'live') stopLive(); clearInterval(sumT);
    if (sec === 'overview') { await summary(); sumT = setInterval(function () { if (!document.hidden) summary(); }, 15000); return; }
    if (RENDER[sec]) { var b = $('#ws-' + sec); b.textContent = ''; try { await RENDER[sec](b); } catch (e) { b.appendChild(el('p', 'Something went wrong while loading this section. Please refresh.', 'eu-note err')); } }
  }
  window.addEventListener('ws:tab', function (e) { sec = e.detail; if (sb) show(); });
  window.addEventListener('ws:ready', async function () {
    sb = NP.adminSb; var nm = $('#ec-welcome').textContent.replace('Welcome, ', ''); $('#eu-avatar').textContent = ec.initials(nm);
    await loadEvents(); $('#ws-event').addEventListener('change', function () { cur = this.value; show(); });
    $('#eu-bell').addEventListener('click', openBell); loadBell(); setInterval(function () { if (!document.hidden) loadBell(); }, 20000);
    show();
  });
})();
