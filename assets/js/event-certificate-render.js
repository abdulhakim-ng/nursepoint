/* NursePoint Academy - Event Center (Stage E5): draws an EVENT certificate on a canvas (A4 landscape). Separate from the CBT certificate renderer (which it only
   borrows the PDF / print / QR helpers from). Display only: the data and its validity come from the database (my_event_certificates / verify_event_certificate). */
(function () {
  'use strict';
  var NP = window.NP = window.NP || {};
  var W = 2339, H = 1654, NAVY = '#0a2a5e', GREEN = '#0f7a3d', GOLD = '#c9a227', INK = '#1a2433', SERIF = 'Georgia, "Times New Roman", serif', SANS = '"Poppins", Arial, Helvetica, sans-serif';
  NP.eventVerifyUrl = function (token) { return new URL('verify-event-certificate.html?c=' + encodeURIComponent(token), location.href).href; };
  NP.eventCertFileName = function (c) { return 'NURSEPOINT-Event-Certificate-' + String(c.certificate_no || 'document').replace(/[^A-Za-z0-9-]/g, '') + '.pdf'; };
  function fmt(s) { try { return new Date(s).toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' }); } catch (e) { return String(s || ''); } }
  function fit(ctx, text, maxW, size, weight, family, min) { var s = size; do { ctx.font = weight + ' ' + s + 'px ' + family; if (ctx.measureText(text).width <= maxW) break; s -= 2; } while (s > (min || 28)); return s; }
  NP.eventCertCanvas = async function (c) {
    var cv = document.createElement('canvas'); cv.width = W; cv.height = H; var ctx = cv.getContext('2d'); ctx.textAlign = 'center'; ctx.textBaseline = 'alphabetic';
    ctx.fillStyle = '#fffdf7'; ctx.fillRect(0, 0, W, H);
    ctx.strokeStyle = NAVY; ctx.lineWidth = 18; ctx.strokeRect(60, 60, W - 120, H - 120);
    ctx.strokeStyle = GOLD; ctx.lineWidth = 6; ctx.strokeRect(94, 94, W - 188, H - 188); ctx.lineWidth = 2; ctx.strokeRect(112, 112, W - 224, H - 224);
    ctx.fillStyle = NAVY; ctx.font = '800 64px ' + SANS; ctx.fillText('NURSEPOINT ACADEMY', W / 2, 270);
    ctx.fillStyle = GREEN; ctx.font = '600 30px ' + SANS; ctx.fillText('Knowledge  •  Skills  •  Excellence', W / 2, 330);
    ctx.fillStyle = GOLD; ctx.font = '700 46px ' + SANS; ctx.fillText('EVENT CERTIFICATE', W / 2, 470);
    ctx.fillStyle = INK; ctx.font = 'italic 36px ' + SERIF; ctx.fillText('This certificate is proudly presented to', W / 2, 580);
    fit(ctx, c.student_name, W - 460, 120, '700', SERIF, 52); ctx.fillStyle = NAVY; ctx.fillText(c.student_name, W / 2, 740);
    ctx.fillStyle = GOLD; ctx.fillRect(W / 2 - 360, 780, 720, 5);
    ctx.fillStyle = INK; ctx.font = 'italic 36px ' + SERIF; ctx.fillText('in recognition of', W / 2, 870);
    fit(ctx, c.achievement, W - 520, 64, '700', SANS, 34); ctx.fillStyle = GREEN; ctx.fillText(c.achievement, W / 2, 960);
    ctx.fillStyle = INK; ctx.font = '36px ' + SERIF; ctx.fillText('at', W / 2, 1040);
    fit(ctx, c.event_title, W - 520, 56, '700', SERIF, 32); ctx.fillStyle = NAVY; ctx.fillText(c.event_title, W / 2, 1115);
    ctx.fillStyle = INK; ctx.font = '30px ' + SERIF; ctx.fillText(fmt(c.event_date), W / 2, 1180);
    var by = 1390; ctx.strokeStyle = INK; ctx.lineWidth = 2; ctx.beginPath(); ctx.moveTo(240, by); ctx.lineTo(780, by); ctx.stroke();
    ctx.fillStyle = INK; ctx.font = '700 30px ' + SERIF; ctx.fillText('Authorized Signatory', 510, by + 44); ctx.font = '26px ' + SERIF; ctx.fillText('Administrator, NURSEPOINT ACADEMY', 510, by + 82);
    ctx.fillStyle = NAVY; ctx.font = '700 32px ' + SANS; ctx.fillText('Certificate No. ' + c.certificate_no, W / 2, by + 30);
    ctx.fillStyle = INK; ctx.font = '22px ' + SANS; ctx.fillText('Scan the QR code to verify this certificate online.', W / 2, by + 72);
    if (c.verification_token) { NP.drawQR(ctx, NP.eventVerifyUrl(c.verification_token), W - 250 - 300, by - 235, 330); ctx.fillStyle = INK; ctx.font = '600 22px ' + SANS; ctx.fillText('SCAN TO VERIFY', W - 250 - 135, by + 130); }
    ctx.fillStyle = '#5b6678'; ctx.font = '20px ' + SANS; ctx.fillText('Issued by NURSEPOINT ACADEMY for the event named above. Authenticity is confirmed only by the online verification page.', W / 2, H - 140);
    return cv;
  };
})();
