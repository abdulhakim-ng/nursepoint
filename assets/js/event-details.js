/* NursePoint Academy - Event Center (Stage E1): student event details and live-event layout. The database decides whether the student may see the event. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, ec = NP.ec, sb = null, id = null, ev = null, offset = 0, tick = null, poll = null;
  function now() { return Date.now() + offset; }
  function section(title) { var c = el('section', null, 'ec-card'); c.appendChild(el('h3', title)); return c; }
  function info(rows) {
    var ul = el('ul', null, 'ec-meta');
    rows.forEach(function (r) { var li = el('li'); li.appendChild(ec.icon(r[0])); var d = el('div'); d.appendChild(document.createTextNode(r[1])); if (r[2]) d.appendChild(el('small', r[2])); li.appendChild(d); ul.appendChild(li); });
    return ul;
  }
  function hostBlock(x) {
    var h = el('div', null, 'ec-host'); h.appendChild(el('span', ec.initials(x.host_name), 'ec-avatar')); var d = el('div'); d.appendChild(el('small', 'Event host')); d.appendChild(el('strong', x.host_name || 'To be announced')); h.appendChild(d); return h;
  }
  function countdown(x) {
    var wrap = el('div', null, 'ec-countdown'); wrap.setAttribute('role', 'timer'); wrap.setAttribute('aria-label', 'Time until the event');
    function paint() { var p = ec.countdownParts(new Date(x.starts_at).getTime() - now()); wrap.textContent = ''; p.forEach(function (q) { var d = el('div'); d.appendChild(el('b', String(q[0]))); d.appendChild(el('i', q[1])); wrap.appendChild(d); }); }
    paint(); if (tick) clearInterval(tick); tick = setInterval(paint, 1000); return wrap;
  }
  function render() {
    var root = $('#ed-root'); root.textContent = ''; var x = ev;
    var hero = $('#ed-hero'); hero.textContent = ''; hero.appendChild(ec.banner(x, true));
    if (x.status === 'scheduled') { var cd = el('div'); cd.style.marginTop = '14px'; cd.appendChild(countdown(x)); hero.querySelector('.ec-banner').appendChild(cd); }
    var live = x.status === 'live';
    if (live) {
      var grid = el('div', null, 'ec-live'), left = section('You are in the live event');
      left.appendChild(el('p', 'This event is live now. Chat, award announcements and your certificate will appear in this room as each part of the programme opens.'));
      left.appendChild(el('div', 'Announcements from the host will appear here.', 'ec-note'));
      var right = section('Event host'); right.appendChild(hostBlock(x)); right.appendChild(el('p', ec.audience(x), 'ec-modal-note')).style.marginTop = '12px';
      grid.appendChild(left); grid.appendChild(right); root.appendChild(grid);
    }
    var d = section('About this event'); d.appendChild(el('p', x.description || 'More details will be shared by the host.'));
    d.appendChild(info([['calendar', ec.fmtDate(x.starts_at), ec.fmtTime(x.starts_at) + (x.expected_end_at ? ' to ' + ec.fmtTime(x.expected_end_at) : '')], ['host', 'Host: ' + (x.host_name || 'To be announced')]]));
    root.appendChild(d);
    var p = section('Participation'); p.appendChild(info([['users', ec.audience(x), x.department_id ? 'You meet the requirements for this event.' : 'No registration is needed.'], ['check', x.status === 'cancelled' ? 'This event has been cancelled.' : x.status === 'ended' ? 'This event has ended.' : x.status === 'live' ? 'You can take part now.' : 'You will be able to take part when the host starts the event.']]));
    if (x.status === 'ended' && x.history_note) { var n = el('div', x.history_note, 'ec-note'); n.style.marginTop = '10px'; p.appendChild(n); }
    root.appendChild(p);
  }
  async function load(first) {
    var r = await sb.rpc('my_event', { p_event: id });
    if (r.error) { var m = $('#ed-msg'); m.hidden = false; m.textContent = NP.eventError(r.error); $('#ed-hero').textContent = ''; $('#ed-root').textContent = ''; var a = el('a', 'Back to events', 'btn btn-navy'); a.href = 'events.html'; $('#ed-root').appendChild(a); if (poll) clearInterval(poll); return; }
    offset = new Date(r.data.server_time).getTime() - Date.now(); var changed = !ev || ev.status !== r.data.status; ev = r.data; if (first || changed) render();
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#student-ed')) return;
    id = new URLSearchParams(location.search).get('id');
    try {
      var g = await NP.studentGuard(m, 'event-details.html' + location.search); if (!g) return; sb = g.sb; m.hidden = true; $('#student-ed').hidden = false;
      if (!id) { $('#ed-msg').hidden = false; $('#ed-msg').textContent = 'No event was chosen.'; return; }
      $('#ed-hero').appendChild(ec.skeleton(1)); await load(true); poll = setInterval(function () { if (!document.hidden) load(false); }, 30000);
    } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the event. Please refresh the page.'; }
  });
})();
