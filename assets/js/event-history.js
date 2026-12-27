/* NursePoint Academy - Event Center (Stage E1): student Event History. Only events the administrators have published, with the approved record. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, ec = NP.ec;
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#student-eh')) return;
    try {
      var g = await NP.studentGuard(m, 'event-history.html'); if (!g) return; m.hidden = true; $('#student-eh').hidden = false;
      var box = $('#eh-list'); box.appendChild(ec.skeleton(2));
      var r = await g.sb.rpc('event_history'); box.textContent = '';
      if (r.error) { box.appendChild(el('p', NP.eventError(r.error), 'ec-note err')); return; }
      if (!r.data.length) { box.appendChild(ec.empty('flag', 'No past events to show yet', 'Approved records of past events will appear here.')); return; }
      r.data.forEach(function (x) {
        var c = ec.card(x, { href: 'event-details.html?id=' + encodeURIComponent(x.id) });
        if (x.history_note) { var n = el('p', x.history_note, 'ec-note'); n.style.margin = '0'; c.querySelector('.ec-event-body').insertBefore(n, c.querySelector('.ec-meta')); }
        box.appendChild(c);
      });
    } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the history. Please refresh the page.'; }
  });
})();
