/* NursePoint Academy - Payments phase: My Payments. The database returns only the signed-in student's own payments. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$;
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg');
    try {
      var g = await NP.studentGuard(m, 'my-payments.html'); if (!g) return;
      var r = await g.sb.rpc('my_payments');
      if (r.error) { m.textContent = 'Your payments could not be loaded. Please refresh the page.'; return; }
      m.hidden = true; $('#mypay').hidden = false; var rows = r.data || [];
      $('#pay-empty').hidden = rows.length > 0; $('#pay-table').hidden = rows.length === 0;
      NP.renderPayments($('#pay-body'), rows, true);
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
