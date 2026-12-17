/* NursePoint Academy - Payments phase: admin Payment Management.
   Convenience UI only. There is NO button to mark a payment successful: only the Paystack Edge Functions can do that,
   after verifying with Paystack. Refunds are made by hand in the Paystack Dashboard and recorded here (audited). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, page = 0, PAGE = 15, total = 0, timer = null, openId = null;
  function msg(id, text, kind) { var s = $('#' + id); s.textContent = text; s.className = 'form-status show' + (kind === 'ok' ? ' ok' : ' err'); }
  function err(e) {
    var m = (e && e.message) || '';
    if (m.indexOf('not_authorized') > -1) return 'You are not authorised to do this.';
    if (m.indexOf('refund_exceeds_payment') > -1) return 'The total of refunds cannot be more than the amount paid.';
    if (m.indexOf('not_refundable') > -1) return 'Only a successful, verified payment can be refunded.';
    if (m.indexOf('gateway_reference_required') > -1) return 'Enter the refund reference shown in the Paystack Dashboard before marking a refund as completed.';
    if (m.indexOf('refund_closed') > -1) return 'This refund is already closed.';
    if (m.indexOf('invalid_amount') > -1) return 'Enter an amount greater than zero.';
    if (e && e.code === '23514') return 'One of the values is outside the allowed range.';
    return 'The action could not be completed. Please try again.';
  }
  function fmt(n) { return NP.naira(n || 0); }

  async function loadStats() {
    var r = await sb.rpc('admin_payment_stats'), s = r.error ? null : r.data;
    $('#pm-note').hidden = !!s;
    [['successful', 'ps-successful'], ['pending', 'ps-pending'], ['failed', 'ps-failed'], ['abandoned', 'ps-abandoned'], ['refunded', 'ps-refunded'], ['mismatch', 'ps-mismatch'], ['refund_requests_open', 'ps-open']].forEach(function (k) { $('#' + k[1]).textContent = s ? s[k[0]] : '?'; });
    [['collected_total', 'ps-collected'], ['book_revenue', 'ps-revenue'], ['fees_charged_to_students', 'ps-fees'], ['paystack_fees_reported', 'ps-pfees'], ['refunded_total', 'ps-refunded-total']].forEach(function (k) { $('#' + k[1]).textContent = s ? fmt(s[k[0]]) : '?'; });
  }
  async function loadSettings() {
    var r = await sb.from('payment_settings').select('*').maybeSingle();
    if (r.error || !r.data) { msg('set-msg', 'Payment settings are not available yet. Apply migration 0012 in Supabase (see docs).', 'err'); return; }
    var s = r.data; $('#st-mode').value = s.fee_mode; $('#st-pct').value = (Number(s.fee_percent) * 100).toFixed(2).replace(/\.?0+$/, ''); $('#st-flat').value = s.fee_flat;
    $('#st-waive').value = s.fee_flat_waived_below; $('#st-cap').value = s.fee_cap; $('#st-enabled').checked = !!s.payments_enabled; $('#st-live').checked = !!s.live_mode_approved;
  }
  async function saveSettings(ev) {
    ev.preventDefault(); var pct = Number($('#st-pct').value) / 100, flat = Number($('#st-flat').value), waive = Number($('#st-waive').value), cap = Number($('#st-cap').value);
    if (![pct, flat, waive, cap].every(isFinite) || pct < 0 || pct >= 0.2 || flat < 0 || waive < 0 || cap <= 0) { msg('set-msg', 'Check the fee values: the percentage must be between 0 and 20, the others must be zero or more (the cap above zero).', 'err'); return; }
    if ($('#st-live').checked && !window.confirm('Live mode means REAL money from students. Tick this only after Paystack has activated your live account and you have finished testing. Continue?')) return;
    var b = $('#st-save'); b.disabled = true;
    var r = await sb.rpc('admin_update_payment_settings', { p_fee_mode: $('#st-mode').value, p_fee_percent: pct, p_fee_flat: flat, p_waived_below: waive, p_fee_cap: cap, p_payments_enabled: $('#st-enabled').checked, p_live_mode_approved: $('#st-live').checked });
    b.disabled = false; if (r.error) { msg('set-msg', err(r.error), 'err'); return; }
    msg('set-msg', 'Payment settings saved.', 'ok'); loadSettings();
  }
  async function loadList() {
    var args = { p_search: $('#p-search').value.replace(/[,()*"'`]/g, '').trim() || null, p_status: $('#p-status').value || null, p_from: $('#p-from').value || null, p_to: $('#p-to').value || null, p_limit: PAGE, p_offset: page * PAGE };
    var r = await sb.rpc('admin_payments_search', args), body = $('#p-body'); body.textContent = '';
    if (r.error) { $('#p-count').textContent = 'Could not load payments.'; return; }
    var rows = r.data.rows || []; total = r.data.total || 0; $('#p-count').textContent = total + (total === 1 ? ' payment' : ' payments'); $('#p-empty').hidden = rows.length > 0; $('#p-table').hidden = rows.length === 0;
    rows.forEach(function (p) {
      var tr = el('tr');
      function cell(label, c) { var td = el('td'); td.setAttribute('data-label', label); if (typeof c === 'string') td.textContent = c; else td.appendChild(c); tr.appendChild(td); return td; }
      cell('Date', NP.fmtDateTime(p.created_at)); var st = el('div'); st.appendChild(el('strong', p.student_name)); st.appendChild(el('div', p.student_email, 'hint')); cell('Student', st);
      cell('Book', p.title); cell('Type', NP.ACCESS_TYPE[p.purchase_type]); cell('Price', fmt(p.price)); cell('Fee', fmt(p.fee)); cell('Total', fmt(p.amount));
      var pay = el('div'); pay.appendChild(NP.payPill(p.payment_status)); if (p.verification_status !== 'unverified') { pay.appendChild(document.createTextNode(' ')); pay.appendChild(NP.pill(p.verification_status === 'verified' ? 'Verified' : 'Mismatch', p.verification_status === 'verified' ? 'successful' : 'mismatch')); } cell('Status', pay);
      cell('Reference', p.reference);
      var ta = cell('', ''); var b = el('button', 'Details', 'btn btn-outline btn-sm'); b.type = 'button'; b.setAttribute('aria-label', 'Details of payment ' + p.reference); b.addEventListener('click', function () { openDetail(p); }); ta.appendChild(b);
      body.appendChild(tr);
    });
    var pages = Math.max(1, Math.ceil(total / PAGE)); $('#pg-info').textContent = 'Page ' + (page + 1) + ' of ' + pages; $('#pg-prev').disabled = page === 0; $('#pg-next').disabled = page + 1 >= pages;
  }
  async function openDetail(p) {
    openId = p.id; var box = $('#pay-detail'); box.hidden = false; box.scrollIntoView({ block: 'nearest' });
    var kv = $('#pd-kv'); kv.textContent = '';
    [['Student', p.student_name + ' (' + p.student_email + ')'], ['Book', p.title], ['Purchase type', NP.ACCESS_TYPE[p.purchase_type]], ['Book price', fmt(p.price)], ['Fee charged to student', fmt(p.fee) + (p.fee_mode === 'owner' ? ' (owner-pays mode)' : '')],
      ['Total charged', fmt(p.amount) + ' ' + p.currency], ['Paystack fee reported', p.gateway_fee_actual == null ? 'Not reported' : fmt(p.gateway_fee_actual)], ['Channel', p.channel || '—'], ['Payment status', NP.PAY_STATUS[p.payment_status]],
      ['Verification', p.verification_status], ['Access', p.access_status], ['Created', NP.fmtDateTime(p.created_at)], ['Paid', p.paid_at ? NP.fmtDateTime(p.paid_at) : '—'], ['Refunded so far', fmt(p.refunded_amount)], ['Reference', p.reference]]
      .forEach(function (x) { kv.appendChild(el('dt', x[0])); kv.appendChild(el('dd', x[1])); });
    var d = await sb.rpc('admin_payment_detail', { p_purchase_id: p.id });
    var au = $('#pd-audit'), ev = $('#pd-events'), rf = $('#pd-refunds'); au.textContent = ''; ev.textContent = ''; rf.textContent = '';
    if (d.error) { au.appendChild(el('li', 'History could not be loaded.')); return; }
    (d.data.audit || []).forEach(function (a) { au.appendChild(el('li', NP.fmtDateTime(a.at) + ' – ' + a.action.replace(/_/g, ' ') + ' (' + a.role + ')')); }); if (!(d.data.audit || []).length) au.appendChild(el('li', 'No history yet.'));
    (d.data.events || []).forEach(function (a) { ev.appendChild(el('li', NP.fmtDateTime(a.at) + ' – ' + a.type + ': ' + a.result + (a.attempts > 1 ? ' (' + a.attempts + ' attempts)' : ''))); }); if (!(d.data.events || []).length) ev.appendChild(el('li', 'No webhook events recorded.'));
    (d.data.refunds || []).forEach(function (r) {
      var li = el('li'); li.appendChild(el('span', fmt(r.amount) + ' – ' + NP.REFUND_STATUS[r.status] + (r.gateway_refund_ref ? ' – ref ' + r.gateway_refund_ref : '') + (r.reason ? ' – ' + r.reason : '') + ' '));
      if (r.status === 'requested' || r.status === 'processing') {
        var refIn = el('input'); refIn.type = 'text'; refIn.placeholder = 'Paystack refund reference'; refIn.setAttribute('aria-label', 'Paystack refund reference'); refIn.maxLength = 80; refIn.style.cssText = 'min-height:36px;margin:4px 6px 4px 0;max-width:100%';
        li.appendChild(el('br')); li.appendChild(refIn);
        [['Processing', 'processing', 'btn-outline'], ['Completed', 'completed', 'btn-green'], ['Failed', 'failed', 'btn-outline'], ['Reject', 'rejected', 'btn-outline']].forEach(function (a) {
          if (a[1] === 'processing' && r.status === 'processing') return;
          var b = el('button', a[0], 'btn btn-sm ' + a[2]); b.type = 'button'; b.style.margin = '2px 4px 2px 0';
          b.addEventListener('click', async function () {
            if (a[1] === 'completed' && !window.confirm('Only mark this refund as completed AFTER you have refunded the student in the Paystack Dashboard. Continue?')) return;
            b.disabled = true; var x = await sb.rpc('admin_update_refund', { p_refund_id: r.id, p_status: a[1], p_note: null, p_gateway_refund_ref: refIn.value.trim() || null }); b.disabled = false;
            if (x.error) { msg('pd-msg', err(x.error), 'err'); return; } msg('pd-msg', 'Refund updated.', 'ok'); await refresh(p.id);
          }); li.appendChild(b);
        });
      }
      rf.appendChild(li);
    }); if (!(d.data.refunds || []).length) rf.appendChild(el('li', 'No refunds recorded.'));
    var can = p.payment_status === 'successful' && p.verification_status === 'verified'; $('#rf-form').hidden = !can; $('#rf-amount').value = ''; $('#rf-reason').value = '';
    $('#rf-form').onsubmit = async function (e) {
      e.preventDefault(); var amt = Number($('#rf-amount').value); if (!isFinite(amt) || amt <= 0) { msg('pd-msg', 'Enter a refund amount greater than zero.', 'err'); return; }
      var b = $('#rf-submit'); b.disabled = true; var x = await sb.rpc('admin_request_refund', { p_purchase_id: p.id, p_amount: amt, p_reason: $('#rf-reason').value.trim() || null }); b.disabled = false;
      if (x.error) { msg('pd-msg', err(x.error), 'err'); return; } msg('pd-msg', 'Refund request recorded. Now refund the student in the Paystack Dashboard, then mark it completed here.', 'ok'); await refresh(p.id);
    };
  }
  async function refresh(id) { await loadStats(); await loadList(); var r = await sb.rpc('admin_payments_search', { p_search: null, p_status: null, p_from: null, p_to: null, p_limit: 100, p_offset: 0 }); var p = ((r.data && r.data.rows) || []).filter(function (x) { return x.id === id; })[0]; if (p) openDetail(p); }

  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg');
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb; m.hidden = true; $('#admin-pay').hidden = false; $('#ad-welcome').textContent = 'Payment management';
      await loadStats(); await loadSettings(); await loadList();
      $('#p-search').addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(function () { page = 0; loadList(); }, 300); });
      ['p-status', 'p-from', 'p-to'].forEach(function (id) { $('#' + id).addEventListener('change', function () { page = 0; loadList(); }); });
      $('#pg-prev').addEventListener('click', function () { if (page > 0) { page--; loadList(); } }); $('#pg-next').addEventListener('click', function () { page++; loadList(); });
      $('#pd-close').addEventListener('click', function () { $('#pay-detail').hidden = true; openId = null; });
      $('#set-form').addEventListener('submit', saveSettings);
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
