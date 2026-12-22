/* NursePoint Academy - Stage 3: student "My Certificates". The server returns only the signed-in student's own certificates. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, current = null, canvas = null;
  function msg(t, ok) { var s = $('#mc-msg'); s.textContent = t; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !t; }
  async function view(id) {
    msg('Preparing your certificate…', true);
    var r = await sb.rpc('get_my_certificate', { p_id: id }); if (r.error) { msg(NP.certError(r.error), false); return; }
    current = r.data; canvas = await NP.certCanvas(current); msg('', true);
    var box = $('#mc-preview'); box.textContent = ''; var img = new Image(); img.alt = 'Certificate of achievement for ' + current.student_name; img.src = canvas.toDataURL('image/jpeg', 0.85); box.appendChild(img);
    var valid = current.status === 'valid'; $('#mc-actions').hidden = !valid; $('#mc-revoked').hidden = valid; $('#mc-view').hidden = false;
    $('#mc-view').scrollIntoView({ behavior: 'smooth' });
  }
  function card(c) {
    var x = el('article', null, 'card cert-card'); x.appendChild(el('h3', c.exam_title));
    x.appendChild(el('p', 'Certificate No. ' + c.certificate_no + ' · Issued ' + NP.fmtDay(c.issued_at), 'book-meta'));
    var st = c.status === 'valid' ? NP.chip('Valid', 'chip-ok') : NP.chip('Revoked', 'chip-bad'); x.appendChild(st);
    if (c.status !== 'valid') x.appendChild(el('p', 'This certificate has been revoked and can no longer be verified as valid. Please contact the academy.', 'hint'));
    var row = el('div', null, 'row-actions'), b = el('button', c.status === 'valid' ? 'View certificate' : 'View', 'btn btn-green btn-sm'); b.type = 'button'; b.addEventListener('click', function () { view(c.id); }); row.appendChild(b); x.appendChild(row); return x;
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#mycerts')) return;
    try {
      var g = await NP.studentGuard(m, 'my-certificates.html'); if (!g) return; sb = g.sb; m.hidden = true; $('#mycerts').hidden = false;
      var r = await sb.rpc('my_certificates'); if (r.error) { msg('Your certificates could not be loaded. Please refresh.', false); return; }
      var box = $('#mc-list'); (r.data || []).forEach(function (c) { box.appendChild(card(c)); }); $('#mc-empty').hidden = (r.data || []).length > 0;
      $('#mc-pdf').addEventListener('click', async function () { if (!canvas) return; var b = await NP.certPdf(canvas, 'Certificate ' + current.certificate_no); NP.downloadBlob(b, NP.certFileName(current)); });
      $('#mc-print').addEventListener('click', function () { if (canvas) NP.printCert(canvas); });
    } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
