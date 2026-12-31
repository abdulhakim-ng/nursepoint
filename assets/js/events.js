/* NursePoint Academy - Event Center (Stage E1): student Events page. Shows only the events the student may take part in (the database decides). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, ec = NP.ec, sb = null, timer = null;
  function fill(id, list, icon, title, text, secId) {
    var box = $(id); box.textContent = '';
    if (secId) $(secId).hidden = !list.length;
    if (!list.length) { if (!secId) box.appendChild(ec.empty(icon, title, text)); return; }
    list.forEach(function (x) { box.appendChild(ec.card(x, { href: 'event-details.html?id=' + encodeURIComponent(x.id) })); });
  }
  async function load(first) {
    var r = await sb.rpc('my_events');
    if (r.error) { if (first) { $('#sv-up').textContent = ''; $('#sv-up').appendChild(el('p', r.error.code === '42501' ? 'Events are available to active student accounts.' : NP.eventError(r.error), 'ec-note err')); } return; }
    var d = r.data; fill('#sv-live', d.live, '', '', '', '#sec-live'); fill('#sv-up', d.upcoming, 'calendar', 'No upcoming events', 'When NURSEPOINT ACADEMY announces an event for you, it will appear here.');
    fill('#sv-canc', d.cancelled, '', '', '', '#sec-canc');
    $('#ss-live').textContent = d.live.length; $('#ss-up').textContent = d.upcoming.length;
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#student-ev')) return;
    try {
      var g = await NP.studentGuard(m, 'events.html'); if (!g) return; sb = g.sb; NP.studentSb = sb; m.hidden = true; $('#student-ev').hidden = false;
      $('#sv-up').appendChild(ec.skeleton(2)); await load(true);
      var h = await sb.rpc('event_history'); $('#ss-past').textContent = h.error ? '–' : (h.data || []).length;
      timer = setInterval(function () { if (!document.hidden) load(false); }, 30000); window.dispatchEvent(new Event('ws:ready'));   /* simple refresh (no Realtime in this stage) */
    } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading events. Please refresh the page.'; }
  });
})();
