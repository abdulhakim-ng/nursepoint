/* NursePoint Academy - Stage 3: PUBLIC certificate verification. Read-only: the status is asked from the database (verify_certificate); nothing is trusted from the QR code itself. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el;
  function show(res) {
    var box = $('#vc-result'); box.textContent = ''; box.hidden = false;
    var s = res && res.status, cls = s === 'valid' ? 'vc-valid' : s === 'revoked' ? 'vc-revoked' : 'vc-invalid';
    var card = el('section', null, 'card vc-card ' + cls); card.setAttribute('role', 'status');
    card.appendChild(el('p', 'NURSEPOINT ACADEMY', 'vc-brand'));
    card.appendChild(el('h2', s === 'valid' ? 'VALID' : s === 'revoked' ? 'REVOKED' : 'INVALID', 'vc-status'));
    if (s === 'valid') {
      card.appendChild(el('p', 'Certificate verification status: VALID. This certificate was issued by NURSEPOINT ACADEMY and has not been revoked.', 'vc-note'));
      var dl = el('dl', null, 'vc-dl');
      [['Student name', res.student_name], ['Certificate number', res.certificate_no], ['Examination', res.exam_title], ['Programme', res.programme_name || 'Not stated'], ['Issue date', NP.fmtDay(res.issued_at)]].forEach(function (p) { dl.appendChild(el('dt', p[0])); dl.appendChild(el('dd', p[1])); });
      card.appendChild(dl);
    } else if (s === 'revoked') {
      card.appendChild(el('p', 'This certificate' + (res.certificate_no ? ' (' + res.certificate_no + ')' : '') + ' has been revoked by NURSEPOINT ACADEMY and cannot currently be verified as valid.', 'vc-note'));
    } else {
      card.appendChild(el('p', 'This code does not match any certificate issued by NURSEPOINT ACADEMY, so it cannot be verified as valid. Check that the whole link or code was copied correctly.', 'vc-note'));
    }
    box.appendChild(card); box.scrollIntoView({ behavior: 'smooth' });
  }
  async function check(raw) {
    var m = String(raw || '').match(/[0-9a-fA-F]{64}/), sb = NP.client(), busy = $('#vc-busy');
    if (!m) { show({ status: 'invalid' }); return; }
    if (NP.configProblem() || !sb) { var e = $('#vc-error'); e.textContent = NP.configProblem() || 'Verification is unavailable right now.'; e.hidden = false; return; }
    busy.hidden = false; var r = await sb.rpc('verify_certificate', { p_token: m[0].toLowerCase() }); busy.hidden = true;
    if (r.error) { var e2 = $('#vc-error'); e2.textContent = 'The verification service could not be reached. Please try again.'; e2.hidden = false; return; }
    $('#vc-error').hidden = true; show(r.data);
  }
  document.addEventListener('DOMContentLoaded', function () {
    if (!$('#vc-form')) return;
    var q = new URLSearchParams(location.search).get('c'); if (q) { $('#vc-code').value = q; check(q); }
    $('#vc-form').addEventListener('submit', function (ev) { ev.preventDefault(); check($('#vc-code').value); });
  });
})();
