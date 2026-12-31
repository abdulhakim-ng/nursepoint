/* NursePoint Academy - Event Center: administrator-only management of the official certificate signature. The database refuses everyone else (admin_set_event_signature). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$;
  var MAX = 190 * 1024;
  function msg(t, ok) { var s = $('#sig-msg'); s.textContent = t; s.className = 'ec-form-status show ' + (ok ? 'ok' : 'err'); }
  function toB64(buf) { var b = new Uint8Array(buf), s = '', i; for (i = 0; i < b.length; i += 0x8000) s += String.fromCharCode.apply(null, b.subarray(i, i + 0x8000)); return btoa(s); }
  function show(png) { var b = $('#sig-preview'); b.textContent = ''; if (!png) { b.hidden = true; return; } var i = new Image(); i.alt = 'Current official signature'; i.src = 'data:image/png;base64,' + png; b.appendChild(i); b.hidden = false; }
  NP.initEventSignature = async function (sb) {
    if (!$('#sig-card')) return;
    var r = await sb.rpc('admin_event_signature'); if (!r.error && r.data && r.data.configured) { show(r.data.png); $('#sig-name').value = r.data.signer_name; $('#sig-title').value = r.data.signer_title; }
    var png = null;
    $('#sig-file').addEventListener('change', async function () {
      png = null; var f = this.files[0]; if (!f) return;
      if (f.type !== 'image/png' || f.size > MAX) { msg('Choose a PNG image of 190 KB or less.', false); this.value = ''; return; }
      var buf = await f.arrayBuffer(), u = new Uint8Array(buf); if (u[0] !== 0x89 || u[1] !== 0x50 || u[2] !== 0x4E || u[3] !== 0x47) { msg('That file is not a PNG image.', false); return; }
      png = toB64(buf); show(png); msg('Preview ready. Press Save to use it.', true);
    });
    $('#sig-save').addEventListener('click', async function () {
      var cur = (await sb.rpc('admin_event_signature')).data || {}; var p = png || (cur.configured ? cur.png : null);
      if (!p) { msg('Choose the signature image first.', false); return; }
      var s = await sb.rpc('admin_set_event_signature', { p_png: p, p_name: $('#sig-name').value, p_title: $('#sig-title').value });
      if (s.error) { msg(/invalid_signature_image/.test(s.error.message || '') ? 'The image is not an accepted PNG.' : 'The signature could not be saved. Check the name and title.', false); return; }
      NP.resetEventSignature && NP.resetEventSignature(); png = null; msg('Signature saved.', true);
    });
  };
})();
