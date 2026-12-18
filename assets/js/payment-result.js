/* NursePoint Academy - Payments phase: page Paystack sends the student back to (payment-result.html?reference=...).
   This page NEVER decides that a payment succeeded. It asks the server (paystack-verify), which asks Paystack. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el;
  function show(kind, title, text, pay) {
    var box = $('#pr-box'); box.className = 'pay-result ' + kind; $('#pr-icon').textContent = kind === 'ok' ? '✓' : (kind === 'wait' ? '…' : '!');
    $('#pr-title').textContent = title; $('#pr-text').textContent = text;
    var ul = $('#pr-lines'); ul.textContent = '';
    function line(k, v) { var li = el('li'); li.appendChild(el('span', k)); li.appendChild(el('strong', v)); ul.appendChild(li); }
    if (pay) { line('Book', pay.title); line('Type', NP.ACCESS_TYPE[pay.purchase_type] || ''); line('Amount', NP.naira(pay.amount) + ' ' + (pay.currency || '')); line('Reference', pay.reference); }
    ul.hidden = !pay;
  }
  function actions(list) { var box = $('#pr-actions'); box.textContent = ''; list.forEach(function (a) { var x = el(a.btn ? 'button' : 'a', a.text, 'btn btn-sm ' + (a.cls || 'btn-outline')); if (a.btn) { x.type = 'button'; x.addEventListener('click', a.btn); } else x.href = a.href; box.appendChild(x); }); }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'), p = new URLSearchParams(location.search), ref = p.get('reference') || p.get('trxref');
    try {
      if (!ref || !NP.REFERENCE_RE.test(ref)) { m.textContent = 'This payment link is not valid.'; return; }
      var prob = NP.configProblem(), sb = NP.client(); if (prob || !sb) { m.textContent = prob || 'Account services are unavailable.'; return; }
      var u = await NP.currentUser();
      if (!u) { m.textContent = 'Please log in to see the result of your payment. If you have paid, your access will appear in My Books after you log in.'; var l = el('a', ' Log in', 'btn btn-green btn-sm'); l.href = 'login.html?next=dashboard.html'; m.appendChild(l); return; }
      m.hidden = true; $('#pr-wrap').hidden = false; show('wait', 'Checking your payment…', 'Please wait while we confirm your payment with Paystack. Do not close this page.', null); actions([]);
      var tries = 0;
      async function check() {
        tries++; var r = await NP.callFn(sb, 'paystack-verify', { reference: ref }), j = r.json || {};
        if (r.status === 404) { show('bad', 'Payment not found', 'We could not find this payment on your account.', null); actions([{ text: 'My Payments', href: 'my-payments.html', cls: 'btn-green' }]); return; }
        if (r.status !== 200 || !j.ok) {
          show('wait', 'We could not check your payment yet', (j.message || 'The payment service could not be reached.') + ' If you were charged, your access will be activated automatically once Paystack confirms it.', null);
          actions([{ text: 'Check again', btn: function () { check(); }, cls: 'btn-green' }, { text: 'My Payments', href: 'my-payments.html' }]); return;
        }
        var pay = j.payment, res = j.result, st = pay && pay.payment_status;
        if (st === 'successful' || st === 'refunded' || res === 'granted') {
          var read = pay.purchase_type === 'read_online';
          show('ok', st === 'refunded' ? 'This payment was refunded' : 'Payment successful', st === 'refunded' ? 'This payment has been refunded and the access was removed.' : (read ? 'You now have Read Online access to this book.' : 'You can now download this book.'), pay);
          var acts = []; if (st !== 'refunded') acts.push(read ? { text: 'Read now', href: 'reader.html?id=' + encodeURIComponent(pay.book_id), cls: 'btn-green' } : { text: 'Go to the book to download', href: 'book.html?id=' + encodeURIComponent(pay.book_id), cls: 'btn-green' });
          acts.push({ text: 'My Payments', href: 'my-payments.html' }); actions(acts); return;
        }
        if (res === 'mismatch') { show('bad', 'We need to check this payment', 'The payment we received does not match this order, so access was NOT activated. Please contact the academy and quote your reference.', pay); actions([{ text: 'Contact us', href: 'contact.html', cls: 'btn-green' }, { text: 'My Payments', href: 'my-payments.html' }]); return; }
        if (st === 'failed') { show('bad', 'Payment failed', 'Your payment did not go through and you have not been given access. You can try again.', pay); actions([{ text: 'Back to the book', href: 'book.html?id=' + encodeURIComponent(pay.book_id), cls: 'btn-green' }]); return; }
        if (st === 'abandoned') { show('bad', 'Payment not completed', 'The payment was not completed, so nothing was charged and no access was given. You can try again.', pay); actions([{ text: 'Try again', href: 'book.html?id=' + encodeURIComponent(pay.book_id), cls: 'btn-green' }]); return; }
        if (tries < 4) { setTimeout(check, 3500); return; }
        show('wait', 'Payment still pending', 'Paystack has not confirmed this payment yet. If you were charged, your access will be activated automatically as soon as it is confirmed. You can check again in a few minutes.', pay);
        actions([{ text: 'Check again', btn: function () { tries = 0; check(); }, cls: 'btn-green' }, { text: 'My Payments', href: 'my-payments.html' }]);
      }
      check();
    } catch (e) { m.textContent = 'Something went wrong while checking your payment. Please open My Payments.'; }
  });
})();
