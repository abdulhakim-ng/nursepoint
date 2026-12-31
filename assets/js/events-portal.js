/* NursePoint Academy - Event Center redesign: student event portal sections (invitations, registrations, announcements, awards, certificates, speaking
   invitations, attendance history) and the in-app notification bell. Everything shown comes from database functions that already filter by the student's rights. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, ec = NP.ec, sb = null, KEYS = ['up', 'ann', 'inv', 'reg', 'live', 'awd', 'cert', 'spk', 'att'], cur = 'up', bellT = null;
  function box(k) { var b = $('#pt-' + k); b.textContent = ''; return b; }
  function empty(b, icon, t, x) { b.appendChild(ec.empty(icon, t, x)); }
  function item(title, lines, href, label) {
    var c = el('article', null, 'eu-item-card'); c.appendChild(el('h3', title)); lines.forEach(function (l) { if (l) c.appendChild(el('p', l, 'hint')); });
    if (href) { var a = el('a', label || 'Open', 'btn btn-navy btn-sm'); a.href = href; c.appendChild(a); } return c;
  }
  function when(x) { return ec.fmtDate(x.starts_at) + ' at ' + ec.fmtTime(x.starts_at); }
  function cards(b, list, icon, t, x) { if (!list.length) { empty(b, icon, t, x); return; } list.forEach(function (e) { b.appendChild(ec.card(e, { href: 'event-details.html?id=' + encodeURIComponent(e.id) })); }); }

  var LOAD = {
    async ann(b) {
      var r = await sb.rpc('my_event_registrations'), list = (r.data || []).slice(0, 6), n = 0;
      for (var i = 0; i < list.length; i++) {
        var a = await sb.rpc('event_announcements', { p_event: list[i].id });
        (a.data || []).forEach(function (m) { n++; var c = item(list[i].title, [m.body, ec.fmtTime(m.created_at)], 'event-details.html?id=' + encodeURIComponent(list[i].id), 'Open event'); b.appendChild(c); });
      }
      if (!n) empty(b, 'flag', 'No announcements yet', 'Announcements for events you registered for appear here.');
    },
    async inv(b) {
      var m = await sb.rpc('my_events'), g = await sb.rpc('my_event_registrations'), mine = {}; (g.data || []).forEach(function (x) { mine[x.id] = 1; });
      var list = ((m.data && m.data.upcoming) || []).filter(function (x) { return !mine[x.id]; });
      cards(b, list, 'calendar', 'No new invitations', 'Events you are eligible for and have not registered for appear here.');
    },
    async reg(b) { var r = await sb.rpc('my_event_registrations'); cards(b, r.data || [], 'users', 'No registered events', 'Register for an upcoming event to see it here.'); },
    async live(b) { var m = await sb.rpc('my_events'); cards(b, (m.data && m.data.live) || [], 'live', 'No live event right now', 'When an event goes live it appears here.'); },
    async awd(b) {
      var r = await sb.rpc('my_event_awards'), list = r.data || []; if (!list.length) { empty(b, 'trophy', 'No awards yet', 'Awards you receive at events appear here.'); return; }
      list.forEach(function (a) { b.appendChild(item(a.title, [a.event_title, a.reason, a.percentage != null ? 'Score: ' + a.percentage + '%' : '', a.book_title ? 'Added to your library: ' + a.book_title : ''], 'event-details.html?id=' + encodeURIComponent(a.event_id), 'Open event')); });
    },
    async cert(b) {
      var r = await sb.rpc('my_event_certificates'), list = r.data || []; if (!list.length) { empty(b, 'award', 'No event certificates yet', 'Certificates you are awarded at events appear here.'); return; }
      list.forEach(function (c) { b.appendChild(item(c.achievement || 'Event certificate', [c.event_title, c.certificate_no], 'my-event-certificates.html', 'VIEW MY CERTIFICATE')); });
    },
    async spk(b) {
      var r = await sb.rpc('my_speaking_invitations'), list = r.data || []; if (!list.length) { empty(b, 'chat', 'No speaking invitations', 'When an administrator invites you to speak you will see it here and in your notifications.'); return; }
      list.forEach(function (s) { b.appendChild(item(s.event_title, ['Speaker ' + s.position + ' \u2022 ' + Math.round(s.duration_seconds / 6) / 10 + ' min \u2022 ' + s.status], s.event_status === 'live' ? 'event-details.html?id=' + encodeURIComponent(s.event_id) : null, 'Open event room')); });
    },
    async att(b) {
      var r = await sb.rpc('my_event_attendance'), list = r.data || []; if (!list.length) { empty(b, 'history', 'No attendance yet', 'Events you attend are listed here.'); return; }
      list.forEach(function (a) { b.appendChild(item(a.title, [ec.fmtDate(a.event_date), Math.round(a.minutes || 0) + ' minutes attended'], 'event-details.html?id=' + encodeURIComponent(a.event_id || a.id), 'Open event')); });
    }
  };
  async function show(k) {
    cur = k; KEYS.forEach(function (x) { var t = $('#pt-tab-' + x), p = $('#pt-' + x); t.setAttribute('aria-selected', String(x === k)); p.hidden = x !== k; });
    if (!LOAD[k]) return; var b = box(k); b.appendChild(ec.skeleton(1)); b.textContent = '';
    try { await LOAD[k](b); } catch (e) { b.appendChild(el('p', 'Something went wrong. Please refresh.', 'eu-note err')); }
  }
  async function bell() {
    var r = await sb.rpc('my_event_notifications', { p_limit: 30 }); if (r.error) return; var n = $('#eu-bell-n'); n.textContent = r.data.unread; n.hidden = !r.data.unread; $('#eu-bell').dataset.items = JSON.stringify(r.data.items || []);
  }
  function openBell() {
    var bx = $('#eu-bellbox'), b = $('#eu-bell'), open = bx.hidden; bx.hidden = !open; b.setAttribute('aria-expanded', String(open)); if (!open) return;
    bx.textContent = ''; var items = JSON.parse(b.dataset.items || '[]'); if (!items.length) bx.appendChild(el('p', 'No notifications yet.', 'hint'));
    items.forEach(function (x) { var d = el('div', null, 'eu-notif' + (x.read ? '' : ' unread')); d.appendChild(el('b', x.title)); if (x.body) d.appendChild(el('span', x.body));
      if (x.action_url) { var a = el('a', x.action_label || 'Open', 'btn btn-navy btn-sm'); a.href = x.action_url; d.appendChild(a); } bx.appendChild(d); });
    sb.rpc('event_notifications_mark_read', { p_ids: null }).then(bell);
  }
  window.addEventListener('ws:ready', function () {
    sb = NP.studentSb; KEYS.forEach(function (k) { $('#pt-tab-' + k).addEventListener('click', function () { show(k); }); });
    $('#eu-bell').addEventListener('click', openBell); bell(); bellT = setInterval(function () { if (!document.hidden) bell(); }, 15000);
  });
})();
