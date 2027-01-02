/* NursePoint Academy - Academic Discussion (Stage 1): shared helpers. All student text is inserted with textContent, never innerHTML. */
(function () {
  'use strict';
  var NP = window.NP = window.NP || {};
  var MSG = {
    rate_limited: 'You are posting too fast. Please wait a few minutes and try again.',
    duplicate_submission: 'You already posted a discussion with this title in this category today.',
    discussion_closed: 'This discussion is closed and cannot receive new replies.',
    discussion_not_found: 'This discussion is no longer available.',
    category_not_found: 'That category is not available.',
    reply_not_found: 'That reply is no longer available.',
    not_editable: 'This discussion can no longer be edited because it already has replies.',
    not_deletable: 'This discussion cannot be deleted because it already has replies.',
    delete_window_passed: 'A reply can only be deleted within 15 minutes of posting.',
    invalid_input: 'Please check the title and text lengths and try again.',
    admin_cannot_participate: 'Administrators cannot participate in student discussions.',
    cannot_react_own: 'You cannot do that on your own post.', cannot_report_own: 'You cannot report your own post.', save_limit: 'You can save up to 200 discussions.',
    attachment_limit: 'You can attach up to 3 images to one post.', invalid_file: 'Only JPG, PNG or WebP images up to 2 MB can be attached.', attachment_not_found: 'That image is no longer available.',
    pin_limit: 'At most 5 discussions can be pinned.', category_limit: 'The limit of 30 categories has been reached.', report_not_found: 'That report no longer exists.', not_editable: 'This action is not possible in the current state.'
  };
  NP.dcError = function (err) {
    if (!err) return '';
    var m = String(err.message || '');
    for (var k in MSG) if (m.indexOf(k) > -1) return MSG[k];
    if (err.code === '42501') return 'You are not allowed to do that.';
    if (err.code === '22023') return MSG.invalid_input;
    return 'Something went wrong. Please try again.';
  };
  NP.dcEl = function (tag, text, cls) { var e = document.createElement(tag); if (text != null) e.textContent = text; if (cls) e.className = cls; return e; };
  NP.dcAgo = function (iso) {
    var s = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000);
    if (s < 60) return 'just now'; if (s < 3600) return Math.floor(s / 60) + ' min ago'; if (s < 86400) return Math.floor(s / 3600) + ' h ago';
    if (s < 604800) return Math.floor(s / 86400) + ' d ago';
    return new Date(iso).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' });
  };
  /* ---- private image attachments (bucket discussion-attachments): type/size are checked here AND by Storage AND by the database ---- */
  var EXT = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' };
  NP.dcCheckFile = function (f) { if (!EXT[f.type]) return 'Only JPG, PNG or WebP images can be attached.'; if (f.size > 2097152) return 'Each image must be 2 MB or smaller.'; if (f.size < 1) return 'That file is empty.'; return ''; };
  function uuid() { if (window.crypto && crypto.randomUUID) return crypto.randomUUID(); var a = new Uint8Array(16); crypto.getRandomValues(a); a[6] = (a[6] & 15) | 64; a[8] = (a[8] & 63) | 128; var h = Array.prototype.map.call(a, function (b) { return ('0' + b.toString(16)).slice(-2); }).join(''); return h.slice(0, 8) + '-' + h.slice(8, 12) + '-' + h.slice(12, 16) + '-' + h.slice(16, 20) + '-' + h.slice(20); }
  NP.dcUploadAll = async function (sb, uid, files, discussionId, replyId) {
    var errs = [];
    for (var i = 0; i < files.length; i++) {
      var f = files[i], bad = NP.dcCheckFile(f); if (bad) { errs.push(f.name + ': ' + bad); continue; }
      var path = uid + '/' + uuid() + '.' + EXT[f.type];
      var up = await sb.storage.from('discussion-attachments').upload(path, f, { contentType: f.type, upsert: false });
      if (up.error) { errs.push(f.name + ': could not be uploaded.'); continue; }
      var r = await sb.rpc('discussion_attachment_add', { p_discussion: discussionId, p_reply: replyId || null, p_path: path });
      if (r.error) { errs.push(f.name + ': ' + NP.dcError(r.error)); await sb.storage.from('discussion-attachments').remove([path]); }
    }
    return errs;
  };
  NP.dcSigned = async function (sb, path) { var r = await sb.storage.from('discussion-attachments').createSignedUrl(path, 300); return r.error || !r.data ? null : r.data.signedUrl; };
  /* renders a row of safe image thumbnails (signed URL, 5 minutes). onRemove(att) adds a remove button. */
  NP.dcRenderAtts = function (sb, atts, onRemove) {
    var row = NP.dcEl('div', null, 'dc-atts');
    (atts || []).forEach(function (a) {
      var box = NP.dcEl('figure', null, 'dc-att'); var img = document.createElement('img'); img.alt = 'Attached image'; img.loading = 'lazy'; img.referrerPolicy = 'no-referrer'; img.decoding = 'async'; box.appendChild(img);
      NP.dcSigned(sb, a.path).then(function (u) { if (!u) { box.classList.add('missing'); box.appendChild(NP.dcEl('figcaption', 'Image unavailable')); return; }
        img.src = u; var l = document.createElement('a'); l.href = u; l.target = '_blank'; l.rel = 'noopener noreferrer'; l.className = 'dc-att-open'; l.textContent = 'Open'; box.appendChild(l); });
      if (onRemove && a.can_delete !== false) { var b = NP.dcEl('button', 'Remove', 'dc-att-rm'); b.type = 'button'; b.setAttribute('aria-label', 'Remove this image'); b.addEventListener('click', function () { onRemove(a); }); box.appendChild(b); }
      row.appendChild(box);
    });
    return row;
  };
  /* removes the record first (database authorises it), then the stored file */
  NP.dcRemoveAtt = async function (sb, id, rpcName) { var r = await sb.rpc(rpcName || 'discussion_attachment_delete', rpcName ? { p_attachment: id } : { p_attachment: id }); if (r.error) return r; if (r.data) await sb.storage.from('discussion-attachments').remove([r.data]); return r; };
})();
