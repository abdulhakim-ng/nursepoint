/* NursePoint Academy - Phase 4: admin Book Management.
   Convenience UI only. The database (RLS policies, triggers, constraints from migrations 0009-0011) decides what is allowed. */
(function () {
  'use strict';
  var H = window.NP_AUTH_HANDLERS = window.NP_AUTH_HANDLERS || {};
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, bySlug = {}, page = 0, PAGE = 15, total = 0, timer = null;
  var KIND = 'book', NOUN = 'book', NOUNS = 'books', acctx = null, editing = null, coverFile = null, removeCover = false, pdfFile = null, MAXPDF = 25 * 1024 * 1024;
  function msg(id, text, kind) { var s = $('#' + id); s.textContent = text; s.className = 'form-status show' + (kind === 'ok' ? ' ok' : ' err'); }
  function isGuide() { return KIND === 'study_guide'; }
  function pill(b) { return NP.pill(NP.BOOK_STATUS[b.status], b.status); }
  function uuid() { return window.crypto && crypto.randomUUID ? crypto.randomUUID() : String(Date.now()) + Math.random().toString(16).slice(2); }

  async function loadBooks() {
    var term = $('#b-search').value.replace(/[%,()*\\"'`]/g, '').trim(), dept = $('#b-dept-f').value, st = $('#b-status-f').value;
    var q = sb.from('books').select(NP.BOOK_COLS, { count: 'exact' }).eq('kind', KIND).order('updated_at', { ascending: false }).range(page * PAGE, page * PAGE + PAGE - 1);
    if (dept === 'all') q = q.eq('applies_to_all', true); else if (dept) q = q.eq('department_id', dept);
    if (st) q = q.eq('status', st);
    if (term) q = q.or('title.ilike.%' + term + '%,author.ilike.%' + term + '%,topic.ilike.%' + term + '%');
    var r = await q, body = $('#b-body'); body.textContent = '';
    if (r.error) { $('#b-count').textContent = 'Could not load ' + NOUNS + '.'; return; }
    total = r.count || 0; $('#b-count').textContent = total + ' ' + (total === 1 ? NOUN : NOUNS); $('#b-empty').hidden = r.data.length > 0;
    r.data.forEach(function (b) {
      var tr = el('tr'), t = el('td'); t.setAttribute('data-label', 'Title'); t.appendChild(el('strong', b.title)); if (b.featured) t.appendChild(el('span', ' ★ Featured', 'hint')); tr.appendChild(t);
      [['Author', b.author], ['Department', NP.bookDept(b)], ['Read online', NP.productPrice(b, 'read_online')], ['Download', NP.productPrice(b, 'download')]].forEach(function (x) { var td = el('td', x[1]); td.setAttribute('data-label', x[0]); tr.appendChild(td); });
      var ts = el('td'); ts.setAttribute('data-label', 'Status'); ts.appendChild(pill(b)); tr.appendChild(ts);
      var ta = el('td'); ta.setAttribute('data-label', ''); var box = el('div', null, 'row-actions');
      var be = el('button', 'Edit', 'btn btn-outline btn-sm'); be.type = 'button'; be.setAttribute('aria-label', 'Edit ' + b.title); be.addEventListener('click', function () { showForm(b); }); box.appendChild(be);
      var next = b.status === 'published' ? 'draft' : 'published', bt = el('button', b.status === 'published' ? 'Unpublish' : 'Publish', 'btn btn-sm ' + (b.status === 'published' ? 'btn-navy' : 'btn-green'));
      bt.type = 'button'; bt.setAttribute('aria-label', bt.textContent + ' ' + b.title); bt.addEventListener('click', function () { setField(b, { status: next }, bt, next === 'published' ? 'published.' : 'unpublished.'); }); box.appendChild(bt);
      var bf = el('button', b.featured ? 'Unfeature' : 'Feature', 'btn btn-outline btn-sm'); bf.type = 'button'; bf.setAttribute('aria-label', bf.textContent + ' ' + b.title); bf.addEventListener('click', function () { setField(b, { featured: !b.featured }, bf, b.featured ? 'no longer featured.' : 'featured.'); }); box.appendChild(bf);
      ta.appendChild(box); tr.appendChild(ta); body.appendChild(tr);
    });
    var pages = Math.max(1, Math.ceil(total / PAGE)); $('#pg-info').textContent = 'Page ' + (page + 1) + ' of ' + pages; $('#pg-prev').disabled = page === 0; $('#pg-next').disabled = page + 1 >= pages;
  }
  async function setField(b, patch, btn, word) {
    btn.disabled = true; var r = await sb.from('books').update(patch).eq('id', b.id).select('id'); btn.disabled = false;
    if (r.error || !r.data || !r.data.length) {
      var why = r.error && r.error.code === '23514' ? 'A ' + NOUN + ' needs ' + (isGuide() ? 'its online content and ' : 'an uploaded PDF and ') + 'at least one of Read Online / Download turned on before it can be published.' : NP.bookError(r.error);
      msg('list-msg', 'The change could not be saved. ' + why, 'err'); return;
    }
    msg('list-msg', '"' + b.title + '" is now ' + word, 'ok'); loadBooks(); loadStats();
  }
  function showList() { $('#form-view').hidden = true; $('#list-view').hidden = false; editing = null; window.scrollTo(0, 0); }
  function setPreview(url) { var box = $('#cv-preview'); box.textContent = ''; if (url) { var i = document.createElement('img'); i.src = url; i.alt = 'Cover preview'; box.appendChild(i); } else box.textContent = 'No cover image'; }
  function syncPrices() {
    $('#b-read-price-wrap').hidden = !$('#b-read-on').checked; $('#b-dl-price-wrap').hidden = !$('#b-dl-on').checked;
  }
  function showForm(b) {
    editing = b || null; coverFile = null; removeCover = false; pdfFile = null;
    $('#form-view').hidden = false; $('#list-view').hidden = true; $('#form-title').textContent = b ? 'Edit ' + NOUN : 'Add a new ' + NOUN;
    $('#b-title').value = b ? b.title : ''; $('#b-author').value = b ? b.author : ''; $('#b-dept').value = b ? (b.applies_to_all ? 'all' : (b.departments ? b.departments.slug : '')) : '';
    $('#b-subject').value = b ? b.subject : ''; $('#b-year').value = b && b.publication_year ? b.publication_year : ''; $('#b-isbn').value = b && b.isbn ? b.isbn : '';
    $('#b-topic').value = b ? b.topic : ''; $('#b-course').value = b && b.course_id ? b.course_id : ''; setAcademic(b);
    if (isGuide()) loadGuide(b);
    $('#b-desc').value = b ? b.description : ''; $('#b-toc').value = b ? b.table_of_contents : '';
    $('#b-read-on').checked = b ? b.read_enabled : true; $('#b-read-price').value = b ? Number(b.read_price) : 0;
    $('#b-dl-on').checked = b ? b.download_enabled : true; $('#b-dl-price').value = b ? Number(b.download_price) : 0; syncPrices();
    $('#b-status').value = b ? b.status : 'draft'; $('#b-featured').checked = b ? b.featured : false;
    $('#b-cover').value = ''; $('#cv-remove-wrap').hidden = !(b && b.cover_image_path); $('#b-cover-remove').checked = false; setPreview(b ? NP.bookCoverUrl(b.cover_image_path) : '');
    $('#b-pdf').value = ''; $('#pdf-current').textContent = b && b.pdf_size_bytes ? 'A PDF is uploaded (' + (b.pdf_size_bytes / 1048576).toFixed(1) + ' MB). Choose a file only if you want to replace it.' : 'No PDF has been uploaded yet.';
    $('#btn-delete').hidden = !b; $('#access-panel').hidden = !b; $('#book-form .form-status').textContent = ''; $('#book-form .form-status').className = 'form-status';
    ['b-title', 'b-author', 'b-dept', 'b-year', 'b-isbn', 'b-read-price', 'b-dl-price', 'b-pdf', 'b-cover'].forEach(function (id) { var e = $('#' + id + '-err'); if (e) e.textContent = ''; });
    if (b) loadAccess(); window.scrollTo(0, 0); $('#b-title').focus();
  }
  function setAcademic(b) {
    if (!acctx) return;
    $('#b-prog').value = b && b.programme_id ? b.programme_id : ''; $('#b-prog').dispatchEvent(new Event('change'));
    if (b && b.academic_level_id) { $('#b-alevel').value = b.academic_level_id; $('#b-alevel').dispatchEvent(new Event('change')); }
    if (b && b.semester_id) $('#b-sem').value = b.semester_id;
  }
  var GF = { learning_objectives: 'g-obj', key_concepts: 'g-concepts', definitions: 'g-defs', summary_notes: 'g-summary', revision_points: 'g-revision', practice_questions: 'g-questions', recommended_reading: 'g-reading' };
  async function loadGuide(b) {
    Object.keys(GF).forEach(function (k) { $('#' + GF[k]).value = ''; });
    if (!b) return;
    var r = await sb.from('study_guide_content').select('*').eq('book_id', b.id).maybeSingle();
    if (r.data) Object.keys(GF).forEach(function (k) { $('#' + GF[k]).value = r.data[k] || ''; });
  }
  function guideRow(id) { var o = { book_id: id }; Object.keys(GF).forEach(function (k) { o[k] = $('#' + GF[k]).value.trim(); }); return o; }
  function price(id, errId, on) {
    if (!on) return 0; var v = $('#' + id).value.trim().replace(/,/g, '');
    if (!/^\d+(\.\d{1,2})?$/.test(v) || Number(v) > 10000000) { $('#' + errId).textContent = 'Enter a price like 500 or 1500.50 (0 means free).'; $('#' + id).focus(); return null; }
    return Number(v);
  }
  async function putPdf(id, file) {
    var buf = new Uint8Array(await file.slice(0, 5).arrayBuffer());
    if (String.fromCharCode.apply(null, buf) !== '%PDF-') throw new Error('notpdf');
    var st = sb.storage.from('book-files'), up = await st.upload(id + '/read.pdf', file, { contentType: 'application/pdf', upsert: true });
    if (up.error) throw new Error('upload');
    await st.remove([id + '/download.pdf']);                                  // replace the download copy
    var cp = await st.copy(id + '/read.pdf', id + '/download.pdf');
    if (cp.error) throw new Error('upload');
  }
  H.book = async function (form) {
    var fe = function (id, t) { $('#' + id + '-err').textContent = t; };
    ['b-year', 'b-isbn', 'b-read-price', 'b-dl-price', 'b-dept'].forEach(function (i) { fe(i, ''); });
    var slug = $('#b-dept').value, all = slug === 'all'; if (!all && !bySlug[slug]) { fe('b-dept', 'Please choose a department (or All departments).'); return; }
    var yr = $('#b-year').value.trim(), yrN = yr ? Number(yr) : null; if (yr && (!/^\d{4}$/.test(yr) || yrN < 1900 || yrN > 2100)) { fe('b-year', 'Enter a 4-digit year between 1900 and 2100.'); return; }
    var isbn = $('#b-isbn').value.replace(/[\s-]/g, '').toUpperCase(); if (isbn && !/^([0-9]{9}[0-9X]|[0-9]{13})$/.test(isbn)) { fe('b-isbn', 'An ISBN has 10 or 13 digits.'); return; }
    var rOn = $('#b-read-on').checked, dOn = $('#b-dl-on').checked;
    var rp = price('b-read-price', 'b-read-price-err', rOn); if (rp === null) return; var dp = price('b-dl-price', 'b-dl-price-err', dOn); if (dp === null) return;
    var wantStatus = $('#b-status').value;
    if (wantStatus === 'published' && !rOn && !dOn) { msg('list-msg', '', 'ok'); NP.setStatus(form, 'Turn on Read Online or Download (or both) before publishing.', 'error'); return; }
    var hasPdf = !!(pdfFile || (editing && editing.pdf_size_bytes));
    if (wantStatus === 'published' && !hasPdf && !isGuide()) { fe('b-pdf', 'Upload the PDF before publishing.'); return; }
    if (isGuide() && !hasPdf && dOn) { fe('b-dl-price', 'Download needs a PDF. Upload one or turn Download off.'); return; }
    if (isGuide() && wantStatus === 'published' && !$('#g-summary').value.trim() && !$('#g-concepts').value.trim() && !$('#g-obj').value.trim()) { NP.setStatus(form, 'Write some study guide content (objectives, key concepts or summary) before publishing.', 'error'); return; }
    var btn = $('button[type=submit]', form); btn.disabled = true; NP.setStatus(form, 'Saving… large PDFs can take a minute.', 'ok');
    var oldCover = editing ? editing.cover_image_path : null, newCover = oldCover, uploadedCover = null, newId = null;
    try {
      if (coverFile) {
        var blob = await NP.resizeImage(coverFile, 800); if (blob.size > 1048576) throw new Error('cover_big');
        uploadedCover = uuid() + '.jpg'; var cu = await sb.storage.from('book-covers').upload(uploadedCover, blob, { contentType: 'image/jpeg', upsert: false }); if (cu.error) throw new Error('cover'); newCover = uploadedCover;
      } else if (removeCover) newCover = null;
    } catch (e) { btn.disabled = false; NP.setStatus(form, e.message === 'cover_big' ? 'The cover is still too large after shrinking. Choose a smaller picture.' : 'The cover picture could not be uploaded. Use a JPG, PNG or WebP picture.', 'error'); return; }
    var payload = { title: $('#b-title').value.trim(), author: $('#b-author').value.trim(), description: $('#b-desc').value.trim(), table_of_contents: $('#b-toc').value.trim(),
      department_id: all ? null : bySlug[slug].id, applies_to_all: all, subject: $('#b-subject').value.trim(), publication_year: yrN, isbn: isbn || null,
      read_enabled: rOn, read_price: rp, download_enabled: dOn, download_price: dp, cover_image_path: newCover, featured: $('#b-featured').checked, topic: $('#b-topic').value.trim(), course_id: $('#b-course').value || null,
      programme_id: null, academic_level_id: null, semester_id: null };
    if (acctx && !all) { var av = acctx.value(); payload.programme_id = av.programme_id; payload.academic_level_id = av.level_id; payload.semester_id = av.semester_id; }
    var bookId = editing ? editing.id : null, saved = null, fail = null;
    try {
      if (!editing) {                                                       // new book: create as draft first (the PDF path needs its id)
        var ir = await sb.from('books').insert(Object.assign({}, payload, { status: 'draft', kind: KIND })).select(NP.BOOK_COLS);
        if (ir.error || !ir.data || !ir.data.length) { fail = ir.error || new Error('insert'); throw fail; }
        bookId = ir.data[0].id; newId = bookId; saved = ir.data[0];
      }
      if (isGuide()) { var gr = await sb.from('study_guide_content').upsert(guideRow(bookId)).select('book_id'); if (gr.error) { fail = gr.error; throw fail; } }
      var patch = editing ? Object.assign({}, payload, { status: wantStatus }) : { status: wantStatus };
      if (pdfFile) { await putPdf(bookId, pdfFile); patch.pdf_size_bytes = pdfFile.size; }
      if (editing || wantStatus !== 'draft' || pdfFile) {
        var ur = await sb.from('books').update(patch).eq('id', bookId).select(NP.BOOK_COLS);
        if (ur.error || !ur.data || !ur.data.length) { fail = ur.error || new Error('update'); throw fail; } saved = ur.data[0];
      }
    } catch (e) {
      btn.disabled = false;
      if (uploadedCover) sb.storage.from('book-covers').remove([uploadedCover]);
      if (newId) await sb.from('books').delete().eq('id', newId);            // do not leave a half-created book behind
      var t = e && e.message === 'notpdf' ? 'That file is not a PDF.' : e && e.message === 'upload' ? 'The PDF could not be uploaded. Check that it is smaller than 25 MB and try again.' :
        e && e.code === '23505' ? 'That ISBN is already used by another book.' :
        e && e.code === '23514' ? 'One of the values is not valid, or it cannot be published yet (it needs ' + (isGuide() ? 'content' : 'a PDF') + ' and Read Online or Download turned on). Title and author need at least 2 characters.' : NP.bookError(e);
      NP.setStatus(form, 'The ' + NOUN + ' could not be saved. ' + t, 'error'); return;
    }
    btn.disabled = false; if (oldCover && oldCover !== newCover) sb.storage.from('book-covers').remove([oldCover]);
    showList(); msg('list-msg', 'Saved: "' + saved.title + '" saved (' + NP.BOOK_STATUS[saved.status].toLowerCase() + ').', 'ok'); loadBooks(); loadStats();
  };
  async function del() {
    if (!editing) return;
    if (!window.confirm('Delete "' + editing.title + '" and its files permanently? This cannot be undone. (To hide it but keep it, use Unpublish.)')) return;
    var r = await sb.from('books').delete().eq('id', editing.id).select('id');
    if (r.error) { NP.setStatus($('#book-form'), r.error.code === '23503' ? 'This ' + NOUN + ' has purchase or access records, so it cannot be deleted. Unpublish it instead.' : 'The ' + NOUN + ' could not be deleted. ' + NP.bookError(r.error), 'error'); return; }
    if (!r.data || !r.data.length) { NP.setStatus($('#book-form'), 'The ' + NOUN + ' could not be deleted.', 'error'); return; }
    sb.storage.from('book-files').remove([editing.id + '/read.pdf', editing.id + '/download.pdf']);
    if (editing.cover_image_path) sb.storage.from('book-covers').remove([editing.cover_image_path]);
    var t = editing.title; showList(); msg('list-msg', '"' + t + '" was deleted.', 'ok'); loadBooks(); loadStats();
  }
  async function loadStats() {
    var r = KIND === 'book' ? await sb.rpc('admin_book_stats') : await sb.rpc('admin_resource_stats', { p_kind: KIND }), s = r.data;
    ['total', 'published', 'unpublished', 'featured'].forEach(function (k) { $('#bs-' + k).textContent = s ? s[k] : '?'; });
  }
  /* ---- manual access (admin grants/revokes Read Online or Download for one student; recorded as an admin action, not a payment) ---- */
  async function loadAccess() {
    var box = $('#ac-body'); box.textContent = '';
    var r = await sb.from('book_access').select('id,access_type,status,source,granted_at,expires_at,profiles(full_name,email)').eq('book_id', editing.id).order('granted_at', { ascending: false });
    if (r.error) { box.appendChild(el('li', 'Access list could not be loaded.')); return; }
    $('#ac-empty').hidden = r.data.length > 0;
    r.data.forEach(function (a) {
      var li = el('li'), who = a.profiles ? a.profiles.full_name + ' (' + a.profiles.email + ')' : 'Unknown student';
      li.appendChild(el('span', who + ' - ' + NP.ACCESS_TYPE[a.access_type] + ' - ' + a.status + ' (' + (a.source === 'admin_grant' ? 'granted by admin' : 'purchase') + ')'));
      if (a.status === 'active' && a.profiles) { var b = el('button', 'Revoke', 'btn btn-outline btn-sm'); b.type = 'button'; b.addEventListener('click', function () { revoke(a.profiles.email, a.access_type); }); li.appendChild(b); }
      box.appendChild(li);
    });
  }
  async function grant() {
    var em = $('#ac-email').value.trim(), ty = $('#ac-type').value, s = $('#ac-status');
    if (!em) { s.textContent = 'Enter the student\'s email address.'; s.className = 'form-status show err'; return; }
    var r = await sb.rpc('admin_grant_book_access', { p_book_id: editing.id, p_email: em, p_type: ty, p_expires_at: null });
    if (r.error) { s.textContent = r.error.message && r.error.message.indexOf('student_not_found') > -1 ? 'No student with that email address was found.' : 'Access could not be granted. ' + NP.bookError(r.error); s.className = 'form-status show err'; return; }
    s.textContent = NP.ACCESS_TYPE[ty] + ' access granted.'; s.className = 'form-status show ok'; $('#ac-email').value = ''; loadAccess();
  }
  async function revoke(email, type) {
    var s = $('#ac-status'), r = await sb.rpc('admin_revoke_book_access', { p_book_id: editing.id, p_email: email, p_type: type });
    if (r.error) { s.textContent = 'Access could not be revoked.'; s.className = 'form-status show err'; return; }
    s.textContent = 'Access revoked.'; s.className = 'form-status show ok'; loadAccess();
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); KIND = ($('#admin-books').getAttribute('data-kind')) || 'book'; NOUN = { book: 'book', lecture_note: 'lecture note', study_guide: 'study guide' }[KIND]; NOUNS = NOUN + 's';
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb;
      var dr = await sb.from('departments').select('id,name,slug').order('name');
      (dr.data || []).forEach(function (d) { bySlug[d.slug] = d; var o = el('option', d.name); o.value = d.id; $('#b-dept-f').appendChild(o); });
      var cr = await sb.from('courses').select('id,code,title').order('title'); (cr.data || []).forEach(function (c) { var o = el('option', (c.code ? c.code + ' - ' : '') + c.title); o.value = c.id; $('#b-course').appendChild(o); });
      var cat = NP.academic ? await NP.academic.load(sb) : null;
      if (cat) { acctx = NP.academic.bind({ cat: cat, dept: function () { return $('#b-dept').value; }, prog: $('#b-prog'), level: $('#b-alevel'), sem: $('#b-sem'), note: $('#b-acad-note'), optional: true }); $('#b-dept').addEventListener('change', function () { acctx.refresh(); }); }
      else NP.academic && NP.academic.hideAll({ prog: $('#b-prog'), level: $('#b-alevel'), sem: $('#b-sem') });
      m.hidden = true; $('#admin-books').hidden = false; $('#ad-welcome').textContent = { book: 'Book management', lecture_note: 'Lecture notes management', study_guide: 'Study guides management' }[KIND];
      await loadStats(); await loadBooks();
      $('#b-search').addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(function () { page = 0; loadBooks(); }, 300); });
      ['b-dept-f', 'b-status-f'].forEach(function (id) { $('#' + id).addEventListener('change', function () { page = 0; loadBooks(); }); });
      $('#pg-prev').addEventListener('click', function () { if (page > 0) { page--; loadBooks(); } }); $('#pg-next').addEventListener('click', function () { page++; loadBooks(); });
      $('#btn-new').addEventListener('click', function () { showForm(null); }); $('#btn-cancel').addEventListener('click', showList); $('#btn-delete').addEventListener('click', del);
      $('#b-read-on').addEventListener('change', syncPrices); $('#b-dl-on').addEventListener('change', syncPrices); $('#ac-grant').addEventListener('click', grant);
      $('#b-cover').addEventListener('change', function () {
        var f = this.files && this.files[0]; coverFile = null; $('#b-cover-err').textContent = '';
        if (!f) { setPreview(editing ? NP.bookCoverUrl(editing.cover_image_path) : ''); return; }
        if (['image/jpeg', 'image/png', 'image/webp'].indexOf(f.type) < 0) { $('#b-cover-err').textContent = 'Choose a JPG, PNG or WebP picture.'; this.value = ''; return; }
        if (f.size > 8 * 1024 * 1024) { $('#b-cover-err').textContent = 'That picture is larger than 8 MB.'; this.value = ''; return; }
        coverFile = f; removeCover = false; $('#b-cover-remove').checked = false; setPreview(URL.createObjectURL(f));
      });
      $('#b-cover-remove').addEventListener('change', function () { removeCover = this.checked; if (removeCover) { coverFile = null; $('#b-cover').value = ''; setPreview(''); } else setPreview(editing ? NP.bookCoverUrl(editing.cover_image_path) : ''); });
      $('#b-pdf').addEventListener('change', function () {
        var f = this.files && this.files[0]; pdfFile = null; $('#b-pdf-err').textContent = ''; if (!f) return;
        if (f.type !== 'application/pdf' && !/\.pdf$/i.test(f.name)) { $('#b-pdf-err').textContent = 'Choose a PDF file.'; this.value = ''; return; }
        if (f.size > MAXPDF) { $('#b-pdf-err').textContent = 'That file is larger than 25 MB. Compress it and try again.'; this.value = ''; return; }
        pdfFile = f;
      });
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
