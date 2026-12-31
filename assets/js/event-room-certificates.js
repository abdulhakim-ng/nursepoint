/* NursePoint Academy - Event Center: the FULL event certificate in the Event Room (certificate enhancement). Everyone who may be in the room sees every approved
   certificate of the event as a picture. Only the certificate's OWNER gets "Download PDF" and "Print", and those call event_certificate_official, which the
   database answers for the owner alone. Hiding buttons is not the protection: the database is. */
(function () {
  'use strict';
  var NP = window.NP, el = NP.el;
  NP.eventRoomCertificates = function (sb, ev, box) {
    var json = '', busy = false;
    async function official(c, act, note) {
      if (!c.id) return; note.textContent = 'Preparing the official file…';
      var r = await sb.rpc('event_certificate_official', { p_cert: c.id });
      if (r.error || !r.data) { note.textContent = 'The official file could not be prepared. Please try again.'; return; }
      var cv = await NP.eventCertCanvas(r.data, await NP.getEventSignature(sb)); note.textContent = '';
      if (act === 'pdf') NP.downloadBlob(await NP.certPdf(cv, 'Event certificate ' + c.certificate_no), NP.eventCertFileName(c)); else NP.printCert(cv);
    }
    async function draw(list, sig) {
      box.textContent = '';
      if (!list.length) { box.appendChild(el('p', 'Certificates appear here once the academy has approved and published them.', 'hint')); return; }
      var g = el('div', null, 'ec-certs');
      for (var i = 0; i < list.length; i++) {
        var c = list[i], f = el('figure', null, 'ec-cert-fig' + (c.is_mine ? ' mine' : '')), img = new Image();
        img.alt = 'Event certificate: ' + c.student_name + ', ' + c.achievement; img.loading = 'lazy';
        img.src = NP.eventCertPreview(await NP.eventCertCanvas(c, sig)); f.appendChild(img);
        var cap = el('figcaption'); cap.appendChild(el('b', c.student_name + (c.is_mine ? ' (you)' : ''))); cap.appendChild(el('span', c.achievement + ' · No. ' + c.certificate_no)); f.appendChild(cap);
        if (c.is_mine && c.id) {
          var row = el('div', null, 'row-actions'), note = el('p', '', 'hint'), d = el('button', 'Download PDF', 'btn btn-green btn-sm'), p = el('button', 'Print', 'btn btn-outline btn-sm'); d.type = p.type = 'button';
          (function (cc, nn) { d.addEventListener('click', function () { official(cc, 'pdf', nn); }); p.addEventListener('click', function () { official(cc, 'print', nn); }); })(c, note);
          row.appendChild(d); row.appendChild(p); f.appendChild(row); f.appendChild(note);
        }
        g.appendChild(f);
      }
      box.appendChild(g);
    }
    return {
      refresh: async function () {
        if (busy) return; busy = true;
        try {
          var r = await sb.rpc('event_room_certificates', { p_event: ev.id }); if (r.error) return;
          var list = (r.data && r.data.certificates) || [], j = JSON.stringify(list.map(function (c) { return c.certificate_no + (c.is_mine ? 'm' : ''); })); if (j === json) return;
          await draw(list, await NP.getEventSignature(sb)); json = j;
        } finally { busy = false; }
      }
    };
  };
})();
