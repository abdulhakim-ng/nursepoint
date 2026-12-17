/* NursePoint Academy - Payments phase: helpers shared by the payment pages.
   Display and navigation only. Prices, fees, payment status and access are decided by the database and by the
   Paystack Edge Functions (server side). Nothing in this file can mark a payment successful. */
(function () {
  'use strict';
  var NP = window.NP, el = NP.el;
  NP.PAY_STATUS = { pending: 'Pending', successful: 'Successful', failed: 'Failed', abandoned: 'Abandoned', refunded: 'Refunded' };
  NP.REFUND_STATUS = { requested: 'Requested', processing: 'Processing', completed: 'Completed', failed: 'Failed', rejected: 'Rejected' };
  NP.REFERENCE_RE = /^NPA-[A-Z0-9]{32}$/;
  NP.naira = function (n) { return '₦' + Number(n).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 }); };
  NP.fmtDateTime = function (d) { try { return new Date(d).toLocaleString(undefined, { year: 'numeric', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' }); } catch (e) { return ''; } };
  NP.payPill = function (status) { return NP.pill(NP.PAY_STATUS[status] || status, status); };
  /* Calls a Paystack Edge Function with the signed-in student's session. Returns { status, json } and never throws. */
  NP.callFn = async function (sb, name, body) {
    try {
      var r = await sb.functions.invoke(name, { body: body });
      if (!r.error) return { status: 200, json: r.data || {} };
      var ctx = r.error.context, j = null, st = 0;
      if (ctx && typeof ctx.json === 'function') { st = ctx.status || 0; try { j = await ctx.json(); } catch (e) { j = null; } }
      return { status: st || 500, json: j || { ok: false, message: 'The payment service could not be reached. Please try again.' } };
    } catch (e) { return { status: 0, json: { ok: false, message: 'Network problem. Check your internet connection and try again.' } }; }
  };
  NP.payError = function (err) {
    var m = ((err && err.message) || '').toLowerCase();
    if (m.indexOf('already_owned') > -1) return 'You already have this access.';
    if (m.indexOf('not_available') > -1) return 'This book is not available to you.';
    if (m.indexOf('product_not_offered') > -1) return 'This option is not offered for this book.';
    if (m.indexOf('free_product') > -1) return 'This option is free. No payment is needed.';
    if (m.indexOf('student_not_active') > -1) return 'Your account is not active.';
    if (m.indexOf('failed to fetch') > -1 || m.indexOf('network') > -1) return 'Network problem. Check your internet connection and try again.';
    return 'The payment details could not be loaded. Please try again.';
  };
  /* Student payment table (My Payments page and dashboard). rows come from rpc('my_payments'). */
  NP.renderPayments = function (body, rows, withRef) {
    body.textContent = '';
    rows.forEach(function (p) {
      var tr = el('tr');
      function cell(label, content) { var td = el('td'); td.setAttribute('data-label', label); if (typeof content === 'string') td.textContent = content; else td.appendChild(content); tr.appendChild(td); }
      cell('Date', NP.fmtDate(p.paid_at || p.created_at)); cell('Book', p.title); cell('Type', NP.ACCESS_TYPE[p.purchase_type] || p.purchase_type);
      cell('Amount paid', NP.naira(p.amount) + (Number(p.fee) > 0 ? ' (incl. ' + NP.naira(p.fee) + ' fee)' : ''));
      cell('Payment', NP.payPill(p.payment_status));
      cell('Access', p.access_status === 'granted' ? 'Granted' : (p.access_status === 'revoked' ? 'Revoked' : 'Not granted'));
      if (withRef) cell('Reference', p.reference || '—');
      body.appendChild(tr);
    });
  };
})();
