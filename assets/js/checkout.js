/* NursePoint Academy - Payments phase: checkout (checkout.html?id=<book>&type=read_online|download).
   Shows the breakdown the DATABASE calculated (rpc quote_book_payment) and starts the payment on the server
   (Edge Function paystack-initialize). The browser sends only the book id and the purchase type. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  function line(ul, k, v, cls) { var li = el('li', null, cls || ''); li.appendChild(el('span', k)); li.appendChild(el('strong', v)); ul.appendChild(li); }
  function status(text, kind) { var s = $('#co-status'); s.textContent = text; s.className = 'form-status show' + (kind === 'ok' ? ' ok' : ' err'); }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'), p = new URLSearchParams(location.search), id = p.get('id'), type = p.get('type');
    try {
      if (!id || !UUID.test(id) || (type !== 'read_online' && type !== 'download')) { m.textContent = 'This checkout link is not valid.'; return; }
      var g = await NP.readerGuard(m, 'books.html'); if (!g) return; var sb = g.sb;
      var q = await sb.rpc('quote_book_payment', { p_book_id: id, p_type: type });
      if (q.error) {
        var msg = NP.payError(q.error); m.textContent = msg;
        if ((q.error.message || '').indexOf('already_owned') > -1) { var a = el('a', ' Open My Books', 'btn btn-green btn-sm'); a.href = 'my-books.html'; m.appendChild(a); }
        return;
      }
      var d = q.data; m.hidden = true; $('#checkout').hidden = false;
      var back = $('#co-back'); back.href = 'book.html?id=' + encodeURIComponent(id);
      var ul = $('#co-lines'); ul.textContent = '';
      line(ul, 'Product', d.title); line(ul, 'Purchase type', NP.ACCESS_TYPE[d.purchase_type]);
      line(ul, 'Book price', NP.naira(d.price));
      if (d.fee_mode === 'customer') line(ul, 'Paystack transaction fee', NP.naira(d.fee)); else line(ul, 'Transaction fee', 'None (paid by the academy)');
      line(ul, 'Total payable (' + d.currency + ')', NP.naira(d.total), 'total');
      var who = $('#co-who'); who.textContent = ''; who.appendChild(el('dt', 'Name')); who.appendChild(el('dd', d.student_name)); who.appendChild(el('dt', 'Email')); who.appendChild(el('dd', d.student_email));
      $('#co-feenote').textContent = d.fee_mode === 'customer'
        ? 'The transaction fee is charged by Paystack and shown here for local card, transfer and USSD payments. The academy receives the full book price.'
        : 'You pay the book price only.';
      $('#co-what').textContent = d.purchase_type === 'read_online'
        ? 'This gives you Read Online access to this book. It does not include the PDF download.'
        : 'This gives you permission to download the PDF of this book. It does not include Read Online access.';
      var btn = $('#co-pay'), lock = false;
      if (!d.payments_enabled) { btn.disabled = true; $('#co-closed').hidden = false; return; }
      btn.addEventListener('click', async function () {
        if (lock) return; lock = true; btn.disabled = true; btn.textContent = 'Starting secure payment…'; status('Please wait. You will be taken to Paystack.', 'ok');
        var r = await NP.callFn(sb, 'paystack-initialize', { book_id: id, purchase_type: type });
        var url = r.json && r.json.authorization_url;
        if (r.status === 200 && r.json.ok && typeof url === 'string' && /^https:\/\/checkout\.paystack\.com\//.test(url)) { location.href = url; return; }
        lock = false; btn.disabled = false; btn.textContent = 'Pay now'; status((r.json && r.json.message) || 'The payment could not be started. Please try again.', 'err');
        if (r.status === 409 && r.json && /already have/i.test(r.json.message || '')) { var a2 = el('a', ' Open My Books', 'btn btn-green btn-sm'); a2.href = 'my-books.html'; $('#co-status').appendChild(a2); }
      });
    } catch (e) { m.textContent = 'Something went wrong while loading the checkout. Please refresh.'; }
  });
})();
