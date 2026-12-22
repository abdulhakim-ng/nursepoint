/* NursePoint Academy - Stage 3: draws a certificate on a canvas (A4 landscape), turns it into a PDF / print page, and builds the verification link.
   Pure display code: the certificate data and its validity come from the database (get_my_certificate / admin_get_certificate / verify_certificate).
   No accreditation, government recognition or licensing claim is printed: the text only states what the academy itself issues. */
(function () {
  'use strict';
  var NP = window.NP = window.NP || {};
  var W = 2339, H = 1654;                       // A4 landscape at 200 dpi
  var NAVY = '#0a2a5e', GREEN = '#0f7a3d', GOLD = '#c9a227', INK = '#1a2433', SERIF = 'Georgia, "Times New Roman", serif', SANS = '"Poppins", Arial, Helvetica, sans-serif';

  NP.verifyUrl = function (token) { return new URL('verify-certificate.html?c=' + encodeURIComponent(token), location.href).href; };
  NP.certFileName = function (c) { return 'NURSEPOINT-Certificate-' + String(c.certificate_no || 'document').replace(/[^A-Za-z0-9-]/g, '') + '.pdf'; };

  function fmt(s) { try { return new Date(s).toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' }); } catch (e) { return String(s || ''); } }
  function fit(ctx, text, maxW, size, weight, family, min) { var s = size; do { ctx.font = weight + ' ' + s + 'px ' + family; if (ctx.measureText(text).width <= maxW) break; s -= 2; } while (s > (min || 28)); return s; }
  function wrap(ctx, text, maxW) { var words = String(text).split(/\s+/), lines = [], cur = ''; words.forEach(function (w) { var t = cur ? cur + ' ' + w : w; if (ctx.measureText(t).width > maxW && cur) { lines.push(cur); cur = w; } else cur = t; }); if (cur) lines.push(cur); return lines; }
  function loadLogo() { return new Promise(function (res) { var i = new Image(); i.onload = function () { res(i); }; i.onerror = function () { res(null); }; i.src = new URL('assets/img/logo.svg', location.href).href; }); }

  NP.certCanvas = async function (c) {
    var cv = document.createElement('canvas'); cv.width = W; cv.height = H; var ctx = cv.getContext('2d'); ctx.textAlign = 'center'; ctx.textBaseline = 'alphabetic';
    ctx.fillStyle = '#fff'; ctx.fillRect(0, 0, W, H);
    // borders: navy frame, thin gold line, green corner blocks
    ctx.strokeStyle = NAVY; ctx.lineWidth = 16; ctx.strokeRect(60, 60, W - 120, H - 120);
    ctx.strokeStyle = GOLD; ctx.lineWidth = 5; ctx.strokeRect(92, 92, W - 184, H - 184);
    ctx.fillStyle = GREEN; [[60, 60], [W - 60, 60], [60, H - 60], [W - 60, H - 60]].forEach(function (p) { ctx.beginPath(); ctx.arc(p[0], p[1], 26, 0, 7); ctx.fill(); ctx.fillStyle = GOLD; ctx.beginPath(); ctx.arc(p[0], p[1], 11, 0, 7); ctx.fill(); ctx.fillStyle = GREEN; });
    var logo = await loadLogo(); if (logo) ctx.drawImage(logo, W / 2 - 95, 130, 190, 174);
    ctx.fillStyle = NAVY; ctx.font = '800 66px ' + SERIF; ctx.fillText('NURSEPOINT ACADEMY', W / 2, 372);
    ctx.fillStyle = GREEN; ctx.font = '600 30px ' + SANS; ctx.fillText('KNOWLEDGE  •  SKILLS  •  EXCELLENCE', W / 2, 418);
    ctx.fillStyle = GOLD; ctx.fillRect(W / 2 - 160, 446, 320, 5);
    ctx.fillStyle = NAVY; ctx.font = '700 92px ' + SERIF; ctx.fillText('CERTIFICATE OF ACHIEVEMENT', W / 2, 570);
    ctx.fillStyle = INK; ctx.font = 'italic 38px ' + SERIF; ctx.fillText('This is to certify that', W / 2, 650);
    var ns = fit(ctx, c.student_name, W - 500, 120, 'italic 700', SERIF, 56); ctx.fillStyle = GREEN; ctx.font = 'italic 700 ' + ns + 'px ' + SERIF; ctx.fillText(c.student_name, W / 2, 780);
    ctx.strokeStyle = GOLD; ctx.lineWidth = 3; ctx.beginPath(); ctx.moveTo(W / 2 - 560, 806); ctx.lineTo(W / 2 + 560, 806); ctx.stroke();
    ctx.fillStyle = INK; ctx.font = '38px ' + SERIF; ctx.fillText('has successfully completed the examination and achieved a passing result in', W / 2, 876);
    ctx.font = '700 56px ' + SERIF; ctx.fillStyle = NAVY; var ty = 958; wrap(ctx, c.exam_title, W - 520).slice(0, 2).forEach(function (l) { ctx.fillText(l, W / 2, ty); ty += 66; });
    ctx.fillStyle = INK; ctx.font = '34px ' + SERIF; var info = []; if (c.programme_name) info.push('Programme: ' + c.programme_name); if (c.department_name) info.push('Department: ' + c.department_name);
    ctx.fillText(info.join('   •   '), W / 2, ty + 18);
    var pct = Number(c.percentage), tm = Number(c.total_marks), sc = Number(c.score);
    ctx.font = '700 38px ' + SERIF; ctx.fillStyle = GREEN; ctx.fillText('Result: ' + (c.result_label || 'PASSED') + ' - ' + sc + ' / ' + tm + ' marks (' + pct + '%)', W / 2, ty + 82);
    ctx.fillStyle = INK; ctx.font = '30px ' + SERIF; ctx.fillText('Date of examination: ' + fmt(c.exam_date) + '        Date of issue: ' + fmt(c.issued_at), W / 2, ty + 138);
    // bottom row: signatory (left) - number + QR (right)
    var by = 1380;
    ctx.strokeStyle = INK; ctx.lineWidth = 2; ctx.beginPath(); ctx.moveTo(220, by); ctx.lineTo(760, by); ctx.stroke();
    ctx.fillStyle = INK; ctx.font = '700 30px ' + SERIF; ctx.fillText('Authorized Signatory', 490, by + 44); ctx.font = '26px ' + SERIF; ctx.fillText('Administrator, NURSEPOINT ACADEMY', 490, by + 82);
    ctx.fillStyle = NAVY; ctx.font = '700 34px ' + SANS; ctx.fillText('Certificate No. ' + c.certificate_no, W / 2, by + 20);
    ctx.fillStyle = INK; ctx.font = '22px ' + SANS;
    var tail = c.verification_token ? 'Verify at: ' + NP.verifyUrl(c.verification_token).replace(/\?.*$/, '') : '';
    ctx.fillText('Scan the QR code to verify this certificate online.', W / 2, by + 62); if (tail) ctx.fillText(tail, W / 2, by + 94);
    if (c.verification_token) { NP.drawQR(ctx, NP.verifyUrl(c.verification_token), W - 250 - 300, by - 235, 330); ctx.textAlign = 'center'; ctx.fillStyle = INK; ctx.font = '600 22px ' + SANS; ctx.fillText('SCAN TO VERIFY', W - 250 - 135, by + 130); }
    ctx.fillStyle = '#5b6678'; ctx.font = '20px ' + SANS; ctx.fillText('Issued by NURSEPOINT ACADEMY for the examination named above. Authenticity is confirmed only by the online verification page.', W / 2, H - 128);
    if (c.status && c.status !== 'valid') { ctx.save(); ctx.translate(W / 2, H / 2); ctx.rotate(-0.4); ctx.fillStyle = 'rgba(190,30,45,.18)'; ctx.font = '800 300px ' + SANS; ctx.fillText('REVOKED', 0, 100); ctx.restore(); }
    return cv;
  };

  /* minimal one-page A4-landscape PDF holding the certificate as a high-quality JPEG */
  NP.certPdf = async function (canvas, title) {
    var blob = await new Promise(function (r) { canvas.toBlob(r, 'image/jpeg', 0.93); }), jpg = new Uint8Array(await blob.arrayBuffer()), enc = new TextEncoder(), chunks = [], off = 0, xref = [];
    function add(x) { var b = typeof x === 'string' ? enc.encode(x) : x; chunks.push(b); off += b.length; }
    function obj(n, body) { xref[n] = off; add(n + ' 0 obj\n' + body + '\nendobj\n'); }
    var safeTitle = String(title || 'Certificate').replace(/[^A-Za-z0-9 ._-]/g, '');
    add('%PDF-1.4\n');
    obj(1, '<< /Type /Catalog /Pages 2 0 R >>'); obj(2, '<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    obj(3, '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 842 595] /Resources << /XObject << /Im0 5 0 R >> >> /Contents 4 0 R >>');
    var content = 'q 842 0 0 595 0 0 cm /Im0 Do Q'; obj(4, '<< /Length ' + content.length + ' >>\nstream\n' + content + '\nendstream');
    xref[5] = off; add('5 0 obj\n<< /Type /XObject /Subtype /Image /Width ' + canvas.width + ' /Height ' + canvas.height + ' /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ' + jpg.length + ' >>\nstream\n'); add(jpg); add('\nendstream\nendobj\n');
    obj(6, '<< /Title (' + safeTitle + ') /Producer (NURSEPOINT ACADEMY) >>');
    var xo = off, x = 'xref\n0 7\n0000000000 65535 f \n'; for (var i = 1; i <= 6; i++) x += ('0000000000' + xref[i]).slice(-10) + ' 00000 n \n';
    add(x + 'trailer\n<< /Size 7 /Root 1 0 R /Info 6 0 R >>\nstartxref\n' + xo + '\n%%EOF\n');
    return new Blob(chunks, { type: 'application/pdf' });
  };

  NP.downloadBlob = function (blob, name) { var a = document.createElement('a'), u = URL.createObjectURL(blob); a.href = u; a.download = name; document.body.appendChild(a); a.click(); setTimeout(function () { URL.revokeObjectURL(u); a.remove(); }, 1500); };

  /* print only the certificate image (A4 landscape) */
  NP.printCert = function (canvas) {
    var old = document.getElementById('print-root'); if (old) old.remove();
    var root = document.createElement('div'); root.id = 'print-root'; var img = new Image(); img.alt = 'Certificate'; img.src = canvas.toDataURL('image/jpeg', 0.92); root.appendChild(img); document.body.appendChild(root);
    document.body.classList.add('printing-cert');
    var done = function () { document.body.classList.remove('printing-cert'); root.remove(); window.removeEventListener('afterprint', done); };
    window.addEventListener('afterprint', done);
    var fired = false, go = function () { if (fired) return; fired = true; try { window.print(); } catch (e) { done(); } };
    img.onload = go; if (img.complete) go();
  };
})();
