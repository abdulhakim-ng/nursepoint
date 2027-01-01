/* NursePoint Academy - Academic Discussion (Stage 1). Every read and write goes through SECURITY DEFINER database functions; the database, not this page, decides who may do what. */
(function () {
  'use strict';
  var NP = window.NP, $ = function (id) { return document.getElementById(id); }, el = NP.dcEl;
  var ctx = null, cats = [], defaultCat = null, tab = 'feed', cursor = null, loading = false, pollTimer = null, curId = null, editing = false;

  function status(t, bad) { var s = $('dc-status'); s.textContent = t || ''; s.className = 'dc-status' + (bad ? ' bad' : ''); }
  function rpc(fn, args) { return ctx.sb.rpc(fn, args || {}); }

  /* ---------- chrome: drawer, account menu ---------- */
  function chrome() {
    var side = $('dc-side'), scrim = $('dc-scrim'), burger = $('dc-burger');
    function drawer(open) { side.classList.toggle('open', open); scrim.hidden = !open; burger.setAttribute('aria-expanded', open ? 'true' : 'false'); document.body.classList.toggle('dc-lock', open); }
    burger.addEventListener('click', function () { drawer(!side.classList.contains('open')); });
    scrim.addEventListener('click', function () { drawer(false); });
    document.addEventListener('keydown', function (e) { if (e.key === 'Escape') { drawer(false); $('dc-menu').hidden = true; if (!$('dc-modal').hidden) closeForm(); } });
    $('dc-avatar').addEventListener('click', function () { var m = $('dc-menu'); m.hidden = !m.hidden; $('dc-avatar').setAttribute('aria-expanded', m.hidden ? 'false' : 'true'); });
  }
  function initials(name) { var w = String(name || '').trim().split(/\s+/).filter(Boolean); return !w.length ? 'S' : w.length === 1 ? w[0][0].toUpperCase() : (w[0][0] + w[w.length - 1][0]).toUpperCase(); }

  /* ---------- cards ---------- */
  function badge(c) { return el('span', c.name, 'dc-badge ' + (c.kind === 'department' ? 'dep' : 'top')); }
  function card(d) {
    var a = el('article', null, 'dc-card dc-item' + (d.is_pinned ? ' pinned' : ''));
    var who = el('div', null, 'dc-who'); who.appendChild(el('span', d.author_initials, 'dc-av')); var nm = el('div'); nm.appendChild(el('b', d.author_name + (d.is_mine ? ' (you)' : ''))); nm.appendChild(el('small', NP.dcAgo(d.created_at) + (d.edited ? ' \u00b7 edited' : ''))); who.appendChild(nm); a.appendChild(who);
    var meta = el('div', null, 'dc-meta'); meta.appendChild(badge(d.category)); if (d.is_pinned) meta.appendChild(el('span', 'Pinned', 'dc-badge pin')); if (d.status === 'closed') meta.appendChild(el('span', 'Closed', 'dc-badge closed')); a.appendChild(meta);
    var h = el('h3'); var l = el('a', d.title); l.href = 'discussion.html?d=' + encodeURIComponent(d.id); h.appendChild(l); a.appendChild(h);
    a.appendChild(el('p', d.preview + (d.preview.length >= 180 ? '\u2026' : ''), 'dc-prev'));
    a.appendChild(el('div', d.reply_count + (d.reply_count === 1 ? ' reply' : ' replies') + ' \u00b7 active ' + NP.dcAgo(d.last_activity_at), 'dc-foot'));
    return a;
  }
  function replyCard(r) {
    var a = el('article', null, 'dc-card dc-item'); a.appendChild(badge(r.discussion.category));
    var h = el('h3'); var l = el('a', r.discussion.title); l.href = 'discussion.html?d=' + encodeURIComponent(r.discussion.id); h.appendChild(l); a.appendChild(h);
    a.appendChild(el('p', r.body, 'dc-prev')); a.appendChild(el('div', 'You replied ' + NP.dcAgo(r.created_at), 'dc-foot')); return a;
  }

  /* ---------- feed ---------- */
  function fillCats(list) {
    var sel = $('dc-cat'), keep = sel.value; while (sel.options.length > 1) sel.remove(1);
    list.forEach(function (c) { var o = el('option', c.name); o.value = c.id; sel.appendChild(o); }); sel.value = keep;
    var ul = $('dc-catpanel'); ul.textContent = '';
    list.forEach(function (c) { var li = el('li'); var b = el('button', null, 'dc-catbtn'); b.type = 'button'; b.appendChild(el('span', c.name)); b.appendChild(el('em', String(c.count))); b.addEventListener('click', function () { sel.value = c.id; setTab('feed'); }); li.appendChild(b); ul.appendChild(li); });
  }
  async function loadCats() {
    var r = await rpc('discussion_categories_list'); if (r.error) { status(NP.dcError(r.error), true); return; }
    cats = r.data.categories; defaultCat = r.data.default_category_id; fillCats(cats);
  }
  async function loadFeed(more) {
    if (loading) return; loading = true; var box = $('dc-items');
    if (!more) { box.textContent = ''; cursor = null; $('dc-loadmore').hidden = true; status('Loading\u2026'); }
    var args = { p_category: $('dc-cat').value || null, p_search: $('dc-q').value.trim() || null, p_scope: tab === 'mine' ? 'mine' : 'all', p_limit: 15 };
    if (cursor) { args.p_before_ts = cursor.ts; args.p_before_id = cursor.id; }
    var r = await rpc('discussion_feed', args); loading = false;
    if (r.error) { status(NP.dcError(r.error), true); return; }
    var d = r.data, list = (more ? [] : d.pinned).concat(d.items); list.forEach(function (x) { box.appendChild(card(x)); });
    if (d.items.length) { var last = d.items[d.items.length - 1]; cursor = { ts: last.last_activity_at, id: last.id }; }
    $('dc-loadmore').hidden = !d.has_more;
    status(box.children.length ? '' : (tab === 'mine' ? 'You have not started any discussions yet.' : ($('dc-q').value || $('dc-cat').value ? 'No discussions match your search.' : 'No discussions yet. Be the first to start one!')));
  }
  async function loadReplies(more) {
    if (loading) return; loading = true; var box = $('dc-items');
    if (!more) { box.textContent = ''; cursor = null; $('dc-loadmore').hidden = true; status('Loading\u2026'); }
    var args = { p_limit: 15 }; if (cursor) { args.p_before_ts = cursor.ts; args.p_before_id = cursor.id; }
    var r = await rpc('discussion_my_replies', args); loading = false;
    if (r.error) { status(NP.dcError(r.error), true); return; }
    r.data.items.forEach(function (x) { box.appendChild(replyCard(x)); });
    if (r.data.items.length) { var l = r.data.items[r.data.items.length - 1]; cursor = { ts: l.created_at, id: l.id }; }
    $('dc-loadmore').hidden = !r.data.has_more; status(box.children.length ? '' : 'You have not replied to any discussion yet.');
  }
  function setTab(t) {
    tab = t; ['feed', 'mine', 'replies', 'cats'].forEach(function (k) { $('tab-' + k).setAttribute('aria-selected', k === t ? 'true' : 'false'); });
    var filters = $('dc-filters'); filters.hidden = t === 'replies' || t === 'cats'; document.querySelector('.dc-panels').classList.toggle('only', t === 'cats'); document.querySelector('.dc-feedcol').hidden = t === 'cats';
    if (t === 'cats') { loadCats(); return; }
    if (t === 'replies') loadReplies(false); else loadFeed(false);
  }

  /* ---------- create / edit form ---------- */
  var formMode = null;
  function openForm(mode, d) {
    formMode = mode; $('dc-mtitle').textContent = mode === 'edit' ? 'Edit discussion' : 'New discussion'; $('dc-f-err').textContent = '';
    var sel = $('dc-f-cat'); sel.textContent = ''; cats.forEach(function (c) { var o = el('option', c.name); o.value = c.id; sel.appendChild(o); });
    $('dc-f-cat').value = mode === 'edit' ? d.category.id : (defaultCat || (cats[0] && cats[0].id)); $('dc-f-cat').disabled = mode === 'edit';
    $('dc-f-title').value = mode === 'edit' ? d.title : ''; $('dc-f-body').value = mode === 'edit' ? d.body : '';
    $('dc-f-save').textContent = mode === 'edit' ? 'Save changes' : 'Post discussion'; $('dc-modal').hidden = false; document.body.classList.add('dc-lock'); $('dc-f-title').focus();
  }
  function closeForm() { $('dc-modal').hidden = true; document.body.classList.remove('dc-lock'); }
  async function submitForm(e) {
    e.preventDefault(); var err = $('dc-f-err'), t = $('dc-f-title').value.replace(/\s+/g, ' ').trim(), b = $('dc-f-body').value.trim();
    if (t.length < 5 || t.length > 150) { err.textContent = 'The title must be between 5 and 150 characters.'; return; }
    if (b.length < 10 || b.length > 4000) { err.textContent = 'The text must be between 10 and 4000 characters.'; return; }
    err.textContent = ''; var btn = $('dc-f-save'); btn.disabled = true;
    var r = formMode === 'edit' ? await rpc('discussion_update', { p_id: curId, p_title: t, p_body: b }) : await rpc('discussion_create', { p_category: $('dc-f-cat').value, p_title: t, p_body: b });
    btn.disabled = false; if (r.error) { err.textContent = NP.dcError(r.error); return; }
    closeForm(); if (formMode === 'edit') { showDetail(curId); } else { location.href = 'discussion.html?d=' + encodeURIComponent(r.data); }
  }

  /* ---------- detail ---------- */
  function stopPoll() { if (pollTimer) { clearInterval(pollTimer); pollTimer = null; } }
  function back() { var a = el('a', '\u2190 Back to discussions', 'dc-back'); a.href = 'discussion.html'; return a; }
  async function showDetail(id, quiet) {
    curId = id; var v = $('dc-detail-view');
    var r = await rpc('discussion_get', { p_id: id });
    if (r.error) { stopPoll(); v.textContent = ''; v.appendChild(back()); v.appendChild(el('div', NP.dcError(r.error), 'dc-card')); return; }
    var d = r.data.discussion, reps = r.data.replies;
    if (quiet && document.activeElement && document.activeElement.id === 'dc-r-body' && document.activeElement.value) { /* do not disturb someone who is typing */ updateCount(d, reps); return; }
    v.textContent = ''; v.appendChild(back());
    var a = el('article', null, 'dc-card dc-detail'); var who = el('div', null, 'dc-who'); who.appendChild(el('span', d.author_initials, 'dc-av')); var nm = el('div'); nm.appendChild(el('b', d.author_name + (d.is_mine ? ' (you)' : ''))); nm.appendChild(el('small', NP.dcAgo(d.created_at) + (d.edited ? ' \u00b7 edited' : ''))); who.appendChild(nm); a.appendChild(who);
    var meta = el('div', null, 'dc-meta'); meta.appendChild(badge(d.category)); if (d.status === 'closed') meta.appendChild(el('span', 'Closed', 'dc-badge closed')); a.appendChild(meta);
    a.appendChild(el('h2', d.title, 'dc-dtitle')); a.appendChild(el('div', d.body, 'dc-body'));
    if (d.can_edit || d.can_delete) {
      var act = el('div', null, 'dc-actions');
      if (d.can_edit) { var eb = el('button', 'Edit', 'dc-btn ghost'); eb.type = 'button'; eb.addEventListener('click', function () { openForm('edit', d); }); act.appendChild(eb); }
      if (d.can_delete) { var db = el('button', 'Delete', 'dc-btn danger'); db.type = 'button'; db.addEventListener('click', async function () { if (!confirm('Delete this discussion? This cannot be undone.')) return; var x = await rpc('discussion_delete', { p_id: d.id }); if (x.error) { alert(NP.dcError(x.error)); return; } location.href = 'discussion.html'; }); act.appendChild(db); }
      a.appendChild(act);
    }
    v.appendChild(a);
    var h = el('h3', null, 'dc-rh'); var cnt = el('span', d.reply_count + (d.reply_count === 1 ? ' reply' : ' replies')); cnt.id = 'dc-rcount'; h.appendChild(cnt); v.appendChild(h);
    var list = el('div'); list.id = 'dc-replies'; if (!reps.length) list.appendChild(el('p', 'No replies yet.', 'dc-empty'));
    reps.forEach(function (x) {
      var c = el('article', null, 'dc-card dc-reply'); var w = el('div', null, 'dc-who'); w.appendChild(el('span', x.author_initials, 'dc-av')); var n2 = el('div'); n2.appendChild(el('b', x.author_name + (x.is_mine ? ' (you)' : ''))); n2.appendChild(el('small', NP.dcAgo(x.created_at))); w.appendChild(n2); c.appendChild(w); c.appendChild(el('div', x.body, 'dc-body'));
      if (x.can_delete) { var rb = el('button', 'Delete my reply', 'dc-btn ghost sm'); rb.type = 'button'; rb.addEventListener('click', async function () { var z = await rpc('discussion_reply_delete', { p_reply: x.id }); if (z.error) { alert(NP.dcError(z.error)); } showDetail(d.id); }); c.appendChild(rb); }
      list.appendChild(c);
    }); v.appendChild(list);
    if (d.can_reply) {
      var f = el('form', null, 'dc-card dc-rform'); f.noValidate = true; var lb = el('label', 'Write a reply'); lb.htmlFor = 'dc-r-body'; var ta = el('textarea'); ta.id = 'dc-r-body'; ta.rows = 4; ta.maxLength = 2000;
      var er = el('div', null, 'dc-err'); er.setAttribute('role', 'alert'); var bt = el('button', 'Post reply', 'dc-btn'); bt.type = 'submit'; f.appendChild(lb); f.appendChild(ta); f.appendChild(er); f.appendChild(bt);
      f.addEventListener('submit', async function (e) { e.preventDefault(); var t = ta.value.trim(); if (t.length < 2 || t.length > 2000) { er.textContent = 'A reply must be between 2 and 2000 characters.'; return; } er.textContent = ''; bt.disabled = true; var z = await rpc('discussion_reply', { p_discussion: d.id, p_body: t }); bt.disabled = false; if (z.error) { er.textContent = NP.dcError(z.error); return; } showDetail(d.id); });
      v.appendChild(f);
    } else { v.appendChild(el('div', 'This discussion is closed. You can read it but not reply.', 'dc-card dc-closednote')); }
    stopPoll(); if (d.status === 'open') pollTimer = setInterval(function () { if (!document.hidden) showDetail(id, true); }, 30000);
  }
  function updateCount(d, reps) { var c = $('dc-rcount'); if (c && c.textContent !== d.reply_count + (d.reply_count === 1 ? ' reply' : ' replies')) c.textContent = d.reply_count + (d.reply_count === 1 ? ' reply' : ' replies'); }

  /* ---------- start ---------- */
  async function start() {
    var guard = $('dc-guard'); chrome();
    var prob = NP.configProblem(), sb = NP.client();
    if (prob || !sb) { guard.textContent = prob || 'Account services are unavailable.'; return; }
    var u = await NP.currentUser(); if (!u) { location.replace('login.html?next=discussion.html'); return; }
    var adm = await sb.rpc('is_admin');
    if (adm.data === true) { guard.hidden = true; $('dc-admin').hidden = false; $('dc-create') && ($('dc-create').hidden = true); return; }
    var c = await NP.studentGuard(guard, 'discussion.html'); if (!c) return; ctx = c;
    $('dc-avatar').textContent = initials(c.profile.full_name); guard.hidden = true; $('dc-app').hidden = false;
    await loadCats(); if (!cats.length) { status('Discussions are not available right now.', true); }
    $('dc-create').addEventListener('click', function () { openForm('new'); });
    $('dc-f-cancel').addEventListener('click', closeForm); $('dc-form').addEventListener('submit', submitForm);
    $('dc-modal').addEventListener('click', function (e) { if (e.target === $('dc-modal')) closeForm(); });
    ['feed', 'mine', 'replies', 'cats'].forEach(function (k) { $('tab-' + k).addEventListener('click', function () { setTab(k); }); });
    $('dc-filters').addEventListener('submit', function (e) { e.preventDefault(); loadFeed(false); }); $('dc-cat').addEventListener('change', function () { loadFeed(false); });
    $('dc-loadmore').addEventListener('click', function () { tab === 'replies' ? loadReplies(true) : loadFeed(true); });
    var id = new URLSearchParams(location.search).get('d');
    if (id) { $('dc-list-view').hidden = true; $('dc-detail-view').hidden = false; await showDetail(id); } else { await loadFeed(false); }
    document.addEventListener('visibilitychange', function () { if (!document.hidden && curId && pollTimer) showDetail(curId, true); });
  }
  document.addEventListener('DOMContentLoaded', start);
})();
