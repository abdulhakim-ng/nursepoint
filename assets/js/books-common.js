/* NursePoint Academy - Phase 4: helpers shared by the bookstore pages (admin and student).
   Display only. Every permission (who can see a book, read it or download it) is enforced by the database
   (RLS + book_access_allowed + private storage policies), never by this file. */
(function () {
  'use strict';
  var NP = window.NP;
  NP.BOOK_STATUS = { draft: 'Unpublished (draft)', published: 'Published' };
  NP.ACCESS_TYPE = { read_online: 'Read Online', download: 'Download' };
    NP.money = function (n) { var c = (window.NP_CONFIG && window.NP_CONFIG.currency) || '₦'; return c + Number(n).toLocaleString(undefined, { minimumFractionDigits: 0, maximumFractionDigits: 2 }); };
  NP.bookDept = function (b) { return b.applies_to_all ? 'All departments' : (b.departments && b.departments.name) || ''; };
  NP.bookCoverUrl = function (path) {
    var sb = NP.client(); if (!sb || !path || !/^[A-Za-z0-9_\/-]+\.(jpg|jpeg|png|webp)$/.test(path)) return '';
    try { return sb.storage.from('book-covers').getPublicUrl(path).data.publicUrl || ''; } catch (e) { return ''; }
  };
  /* Price text for one product. Never shows a misleading price: an unavailable product shows "Not available". */
  NP.productPrice = function (b, type) {
    var on = type === 'read_online' ? b.read_enabled : b.download_enabled, p = Number(type === 'read_online' ? b.read_price : b.download_price);
    if (!on) return 'Not available';
    return p === 0 ? 'Free' : NP.money(p);
  };
  NP.isFree = function (b, type) { return (type === 'read_online' ? b.read_enabled && Number(b.read_price) === 0 : b.download_enabled && Number(b.download_price) === 0); };
  /* Loads the student's own entitlement rows into a lookup { bookId: { read_online: true, download: true } } (active, unexpired). */
  NP.loadAccess = async function (sb) {
    var r = await sb.from('book_access').select('book_id,access_type,status,expires_at'), map = {};
    (r.data || []).forEach(function (a) {
      if (a.status === 'active' && (!a.expires_at || new Date(a.expires_at) > new Date())) { (map[a.book_id] = map[a.book_id] || {})[a.access_type] = true; }
    });
    return map;
  };
  /* UI hint only: mirrors public.book_access_allowed. The server decides. */
  NP.canUse = function (b, access, type) {
    var on = type === 'read_online' ? b.read_enabled : b.download_enabled;
    return !!on && (NP.isFree(b, type) || !!(access[b.id] && access[b.id][type]));
  };
  NP.productState = function (b, access, type) {
    var label = NP.ACCESS_TYPE[type];
    if (!(type === 'read_online' ? b.read_enabled : b.download_enabled)) return { ok: false, text: label + ' is not available for this book.' };
    if (NP.canUse(b, access, type)) return { ok: true, text: NP.isFree(b, type) ? label + ' is free.' : 'You have ' + label + ' access.' };
    return { ok: false, buy: true, text: label + ' costs ' + NP.money(type === 'read_online' ? b.read_price : b.download_price) + '. Payment is made securely through Paystack.' };
  };
  NP.bookError = function (err) {
    var m = ((err && err.message) || '').toLowerCase(), c = (err && err.code) || '';
    if (m.indexOf('failed to fetch') > -1 || m.indexOf('network') > -1) return 'Network problem. Check your internet connection and try again.';
    if (m.indexOf('no_access') > -1 || c === '42501') return 'You do not have access to this.';
    return 'The action could not be completed. Please try again.';
  };
  NP.cover = function (b, small) {
    var box = NP.el('div', null, 'cover' + (b.cover_image_path ? '' : ' navy')), u = NP.bookCoverUrl(b.cover_image_path);
    if (u) { var i = document.createElement('img'); i.src = u; i.alt = 'Cover of ' + b.title; i.loading = 'lazy'; box.appendChild(i); }
    else { box.setAttribute('role', 'img'); box.setAttribute('aria-label', 'Cover of ' + b.title); box.appendChild(NP.el('strong', b.title)); box.appendChild(NP.icon('book')); }
    return box;
  };
  /* Catalogue card (same look as the approved Phase 1 card). */
  NP.KIND_LABEL = { book: 'book', lecture_note: 'lecture note', study_guide: 'study guide' };
  NP.readUrl = function (b) { return (b.kind === 'study_guide' ? 'guide.html?id=' : 'reader.html?id=') + encodeURIComponent(b.id); };
  NP.listUrl = function (kind) { return kind === 'lecture_note' ? 'lecture-notes.html' : kind === 'study_guide' ? 'study-guides.html' : 'books.html'; };
  NP.bookCard = function (b, access, bm) {
    var a = NP.el('article', null, 'book-card');
    a.appendChild(NP.cover(b));
    a.appendChild(NP.el('h3', b.title)); a.appendChild(NP.el('p', b.author, 'book-meta'));
    a.appendChild(NP.el('span', NP.bookDept(b), 'badge ' + (b.applies_to_all ? 'all' : (b.departments && b.departments.slug) || '')));
    if (b.subject) a.appendChild(NP.el('p', b.subject, 'book-meta'));
    if (b.topic) a.appendChild(NP.el('p', 'Topic: ' + b.topic, 'book-meta'));
    if (b.description) a.appendChild(NP.el('p', b.description.length > 140 ? b.description.slice(0, 137) + '…' : b.description, 'book-desc'));
    var pr = NP.el('p', null, 'price');
    pr.appendChild(document.createTextNode('Read online: ' + NP.productPrice(b, 'read_online'))); pr.appendChild(document.createElement('br'));
    pr.appendChild(document.createTextNode('Download: ' + NP.productPrice(b, 'download'))); a.appendChild(pr);
    var act = NP.el('div', null, 'book-actions'), l = NP.el('a', 'View details', 'btn btn-sm read'); l.href = 'book.html?id=' + encodeURIComponent(b.id); act.appendChild(l);
    if (access && NP.canUse(b, access, 'read_online')) { var r = NP.el('a', 'Read', 'btn btn-sm dl'); r.href = NP.readUrl(b); act.appendChild(r); }
    if (bm) { var k = NP.el('button', bm.has(b.id) ? '★ Bookmarked' : '☆ Bookmark', 'btn btn-sm btn-outline bm'); k.type = 'button'; k.setAttribute('aria-pressed', bm.has(b.id) ? 'true' : 'false'); k.setAttribute('aria-label', 'Bookmark ' + b.title); k.addEventListener('click', function () { bm.toggle(b, k); }); act.appendChild(k); }
    a.appendChild(act); return a;
  };
  /* Student/admin guard for pages that must work for any logged-in person allowed to read books. */
  NP.readerGuard = async function (msg, nextUrl) {
    var prob = NP.configProblem(), sb = NP.client();
    if (prob || !sb) { msg.textContent = prob || 'Account services are unavailable.'; return null; }
    var u = await NP.currentUser();
    if (!u) { location.replace('login.html?next=books.html'); return null; }
    var a = await sb.rpc('is_admin');
    if (a.data === true) return { sb: sb, user: u, admin: true };
    var q = await sb.from('profiles').select('full_name,account_status,department_id').eq('id', u.id).maybeSingle();
    if (q.error || !q.data) { msg.textContent = 'No student profile was found for this account.'; return null; }
    if (q.data.account_status !== 'active') { await sb.auth.signOut(); NP.flash('This account has been deactivated. Please contact the academy.', 'error'); location.replace('login.html'); return null; }
    return { sb: sb, user: u, profile: q.data, admin: false };
  };
  NP.BOOK_COLS = 'id,title,author,description,table_of_contents,department_id,applies_to_all,subject,publication_year,isbn,read_enabled,read_price,download_enabled,download_price,cover_image_path,pdf_size_bytes,status,featured,published_at,created_at,updated_at,topic,kind,programme_id,academic_level_id,semester_id,course_id,departments(name,slug)';
})();
