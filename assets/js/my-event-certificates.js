/* NursePoint Academy - Event Center (Stages E3/E5): "My event awards and certificates". The database returns only the signed-in student's own published awards and approved certificates. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, ec = NP.ec, sb = null, current = null, canvas = null;
  /* The official PDF / print data comes ONLY from event_certificate_official, which the database answers for the certificate's owner alone. */
  async function official() {
    var r = await sb.rpc('event_certificate_official', { p_cert: current.id }); if (r.error || !r.data) { msg('This certificate could not be prepared for download. Please refresh and try again.', false); return null; }
    return NP.eventCertCanvas(r.data, await NP.getEventSignature(sb));
  }
  function msg(t, ok) { var s = $('#me-msg'); s.textContent = t; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !t; }
  async function view(c) {
    msg('Preparing your certificate…', true); current = c; canvas = await NP.eventCertCanvas(c, await NP.getEventSignature(sb)); msg('', true);
    var box = $('#me-preview'); box.textContent = ''; var img = new Image(); img.alt = 'Event certificate for ' + c.student_name; img.src = canvas.toDataURL('image/jpeg', 0.85); box.appendChild(img);
    $('#me-view').hidden = false; $('#me-view').scrollIntoView({ behavior: 'smooth' });
  }
  function certCard(c) {
    var x = el('article', null, 'card cert-card'); x.appendChild(el('h3', c.achievement)); x.appendChild(el('p', c.event_title + ' · ' + ec.fmtDate(c.event_date), 'book-meta'));
    x.appendChild(el('p', 'Certificate No. ' + c.certificate_no, 'hint')); var row = el('div', null, 'row-actions'), b = el('button', 'View certificate', 'btn btn-green btn-sm'); b.type = 'button'; b.addEventListener('click', function () { view(c); }); row.appendChild(b); x.appendChild(row); return x;
  }
  function awardCard(a) {
    var x = el('article', null, 'card cert-card'); x.appendChild(el('h3', a.title)); x.appendChild(el('p', a.event_title + ' · ' + ec.fmtDate(a.event_date), 'book-meta'));
    if (a.reason) x.appendChild(el('p', a.reason, 'hint')); if (a.book_title) x.appendChild(el('p', 'Added to your library: ' + a.book_title, 'hint')); if (a.percentage != null) x.appendChild(el('p', 'Score: ' + a.percentage + '%', 'hint')); return x;
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#myevents')) return;
    try {
      var g = await NP.studentGuard(m, 'my-event-certificates.html'); if (!g) return; sb = g.sb; m.hidden = true; $('#myevents').hidden = false;
      var a = await sb.rpc('my_event_awards'), c = await sb.rpc('my_event_certificates');
      if (a.error || c.error) { msg('Your awards and certificates could not be loaded. Please refresh.', false); return; }
      (c.data || []).forEach(function (x) { $('#me-certs').appendChild(certCard(x)); }); (a.data || []).filter(function (x) { return x.kind !== 'certificate'; }).forEach(function (x) { $('#me-awards').appendChild(awardCard(x)); });
      $('#me-certs-empty').hidden = (c.data || []).length > 0; $('#me-awards-empty').hidden = (a.data || []).filter(function (x) { return x.kind !== 'certificate'; }).length > 0;
      $('#me-pdf').addEventListener('click', async function () { if (!current) return; var cv = await official(); if (!cv) return; var b = await NP.certPdf(cv, 'Event certificate ' + current.certificate_no); NP.downloadBlob(b, NP.eventCertFileName(current)); });
      $('#me-print').addEventListener('click', async function () { if (!current) return; var cv = await official(); if (cv) NP.printCert(cv); });
    } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
