/* NursePoint Academy - Academic Discussion (student side). Every read and write goes through SECURITY DEFINER database functions; the database, not this page, decides who may do what.
   All student text is inserted with textContent. Polling: notification badge every 60 s and an open discussion every 30 s, only while the tab is visible. */
(function () {
  'use strict';
  var NP = window.NP, $ = function (id) { return document.getElementById(id); }, el = NP.dcEl;
  var ctx = null, cats = [], defaultCat = null, tab = 'feed', cursor = null, loading = false, pollTimer = null, bellTimer = null, curId = null, formMode = null, reportTarget = null, pendingFiles = [];
  var TABS = ['feed', 'popular', 'saved', 'mine', 'replies', 'cats'];

  function status(t, bad) { var s = $('dc-status'); s.textContent = t || ''; s.className = 'dc-status' + (bad ? ' bad' : ''); }
  function rpc(fn, args) { return ctx.sb.rpc(fn, args || {}); }
  function plural(n, w) { return n + ' ' + w + (n === 1 ? '' : 's'); }
  function initials(name) { var w = String(name || '').trim().split(/\s+/).filter(Boolean); return !w.length ? 'S' : w.length === 1 ? w[0][0].toUpperCase() : (w[0][0] + w[w.length - 1][0]).toUpperCase(); }

  /* ---------- chrome: drawer, account menu, notifications ---------- */
  function chrome() {
    var side = $('dc-side'), scrim = $('dc-scrim'), burger = $('dc-burger');
    function drawer(open) { side.classList.toggle('open', open); scrim.hidden = !open; burger.setAttribute('aria-expanded', open ? 'true' : 'false'); document.body.classList.toggle('dc-lock', open); }
    burger.addEventListener('click', function () { drawer(!side.classList.contains('open')); });
    scrim.addEventListener('click', function () { drawer(false); });
    document.addEventListener('keydown', function (e) { if (e.key === 'Escape') { drawer(false); $('dc-menu').hidden = true; $('dc-notes').hidden = true; if (!$('dc-modal').hidden) closeForm(); if (!$('dc-rmodal').hidden) closeReport(); } });
    $('dc-avatar').addEventListener('click', function () { var m = $('dc-menu'); m.hidden = !m.hidden; $('dc-notes').hidden = true; $('dc-avatar').setAttribute('aria-expanded', m.hidden ? 'false' : 'true'); });
    document.addEventListener('click', function (e) { var n = $('dc-notes'); if (!n.hidden && !n.contains(e.target) && !$('dc-bell').contains(e.target)) n.hidden = true; });
  }
  function setBadge(n) { var b = $('dc-bellN'); b.textContent = n > 99 ? '99+' : String(n); b.hidden = !(n > 0); $('dc-bell').setAttribute('aria-label', n > 0 ? 'Notifications, ' + n + ' unread' : 'Notifications'); }
  async function refreshBadge() { if (document.hidden) return; var r = await rpc('discussion_unread_count'); if (!r.error) setBadge(r.data); }
  function noteHref(n) { return n.discussion_id ? 'discussion.html?d=' + encodeURIComponent(n.discussion_id) + (n.reply_id ? '#r-' + encodeURIComponent(n.reply_id) : '') : 'discussion.html'; }
  async function openNotes() {
    var box = $('dc-notes'), list = $('dc-notes-list'); $('dc-menu').hidden = true; box.hidden = !box.hidden; $('dc-bell').setAttribute('aria-expanded', box.hidden ? 'false' : 'true'); if (box.hidden) return;
    list.textContent = 'Loading\u2026'; var r = await rpc('discussion_notifications_list', { p_limit: 20 }); list.textContent = '';
    if (r.error) { list.appendChild(el('p', NP.dcError(r.error), 'dc-empty')); return; }
    setBadge(r.data.unread);
    if (!r.data.items.length) list.appendChild(el('p', 'No notifications yet.', 'dc-empty'));
    r.data.items.forEach(function (n) {
      var a = el('a', null, 'dc-note' + (n.is_read ? '' : ' unread')); a.href = noteHref(n); a.appendChild(el('span', n.message, 'dc-note-m')); a.appendChild(el('small', NP.dcAgo(n.created_at)));
      a.addEventListener('click', function () { if (!n.is_read) rpc('discussion_notifications_read', { p_id: n.id }); });
      list.appendChild(a);
    });
  }
  async function readAll() { var r = await rpc('discussion_notifications_read'); if (!r.error) { setBadge(0); var u = document.querySelectorAll('#dc-notes-list .unread'); for (var i = 0; i < u.length; i++) u[i].classList.remove('unread'); } }

  /* ---------- cards ---------- */
  function badge(c) { return el('span', c.name, 'dc-badge ' + (c.kind === 'department' ? 'dep' : 'top')); }
  function who(name, ini, when, mine) { var w = el('div', null, 'dc-who'); w.appendChild(el('span', ini, 'dc-av')); var nm = el('div'); nm.appendChild(el('b', name + (mine ? ' (you)' : ''))); nm.appendChild(el('small', when)); w.appendChild(nm); return w; }
  function card(d) {
    var a = el('article', null, 'dc-card dc-item' + (d.is_pinned ? ' pinned' : '') + (d.is_featured ? ' featured' : ''));
    a.appendChild(who(d.author_name, d.author_initials, NP.dcAgo(d.created_at) + (d.edited ? ' \u00b7 edited' : ''), d.is_mine));
    var meta = el('div', null, 'dc-meta'); meta.appendChild(badge(d.category)); if (d.is_pinned) meta.appendChild(el('span', 'Pinned', 'dc-badge pin')); if (d.is_featured) meta.appendChild(el('span', 'Featured', 'dc-badge feat')); if (d.status === 'closed') meta.appendChild(el('span', 'Closed', 'dc-badge closed')); if (d.has_answer) meta.appendChild(el('span', 'Answered', 'dc-badge ans')); a.appendChild(meta);
    var h = el('h3'); var l = el('a', d.title); l.href = 'discussion.html?d=' + encodeURIComponent(d.id); h.appendChild(l); a.appendChild(h);
    a.appendChild(el('p', d.preview + (d.preview.length >= 180 ? '\u2026' : ''), 'dc-prev'));
    var f = el('div', null, 'dc-foot'); f.appendChild(el('span', plural(d.reply_count, 'reply'))); f.appendChild(el('span', '\u2665 ' + d.helpful_count + ' helpful')); if (d.attachment_count) f.appendChild(el('span', plural(d.attachment_count, 'image'))); if (d.is_saved) f.appendChild(el('span', 'Saved', 'dc-saved')); f.appendChild(el('span', 'active ' + NP.dcAgo(d.last_activity_at))); a.appendChild(f);
    return a;
  }
  function replyCard(r) {
    var a = el('article', null, 'dc-card dc-item'); a.appendChild(badge(r.discussion.category));
    var h = el('h3'); var l = el('a', r.discussion.title); l.href = 'discussion.html?d=' + encodeURIComponent(r.discussion.id) + '#r-' + encodeURIComponent(r.id); h.appendChild(l); a.appendChild(h);
    a.appendChild(el('p', r.body, 'dc-prev')); a.appendChild(el('div', 'You replied ' + NP.dcAgo(r.created_at), 'dc-foot')); return a;
  }

  /* ---------- categories ---------- */
  function fillCats(list) {
    var sel = $('dc-cat'), keep = sel.value; while (sel.options.length > 1) sel.remove(1);
    list.forEach(function (c) { var o = el('option', c.name); o.value = c.id; sel.appendChild(o); }); sel.value = keep;
    var ul = $('dc-catpanel'); ul.textContent = '';
    list.forEach(function (c) { var li = el('li'); var b = el('button', null, 'dc-catbtn'); b.type = 'button'; b.appendChild(el('span', c.name)); b.appendChild(el('em', String(c.count))); b.addEventListener('click', function () { sel.value = c.id; setTab('feed'); }); li.appendChild(b); ul.appendChild(li); });
  }
  async function loadCats() { var r = await rpc('discussion_categories_list'); if (r.error) { status(NP.dcError(r.error), true); return; } cats = r.data.categories; defaultCat = r.data.default_category_id; fillCats(cats); }
  function renderCatsTab() {
    var box = $('dc-items'); box.textContent = ''; status('');
    [['department', 'Departments'], ['topic', 'Academic topics']].forEach(function (g) {
      box.appendChild(el('h2', g[1], 'dc-grp')); var grid = el('div', null, 'dc-catgrid');
      cats.filter(function (c) { return c.kind === g[0]; }).forEach(function (c) {
        var b = el('button', null, 'dc-catcard'); b.type = 'button'; b.appendChild(el('b', c.name)); b.appendChild(el('span', plural(c.count, 'discussion')));
        b.addEventListener('click', function () { $('dc-cat').value = c.id; setTab('feed'); }); grid.appendChild(b);
      }); box.appendChild(grid);
    });
  }
  async function loadPopularPanel() {
    var r = await rpc('discussion_popular', { p_days: 30 }); var ul = $('dc-poplist'); ul.textContent = ''; if (r.error) return;
    var items = r.data.items.slice(0, 5); $('dc-poppanel').hidden = !items.length;
    items.forEach(function (d) { var li = el('li'); var a = el('a', d.title); a.href = 'discussion.html?d=' + encodeURIComponent(d.id); li.appendChild(a); li.appendChild(el('small', '\u2665 ' + d.helpful_count + ' \u00b7 ' + plural(d.reply_count, 'reply'))); ul.appendChild(li); });
  }

  /* ---------- lists ---------- */
  function resetList(more) { var box = $('dc-items'); if (!more) { box.textContent = ''; cursor = null; $('dc-loadmore').hidden = true; status('Loading\u2026'); } return box; }
  async function loadFeed(more) {
    if (loading) return; loading = true; var box = resetList(more);
    var args = { p_category: $('dc-cat').value || null, p_search: $('dc-q').value.trim() || null, p_scope: tab === 'mine' ? 'mine' : 'all', p_limit: 15 };
    if (cursor) { args.p_before_ts = cursor.ts; args.p_before_id = cursor.id; }
    var r = await rpc('discussion_feed', args); loading = false;
    if (r.error) { status(NP.dcError(r.error), true); return; }
    var d = r.data, list = (more ? [] : d.pinned).concat(d.items); list.forEach(function (x) { box.appendChild(card(x)); });
    if (d.items.length) { var last = d.items[d.items.length - 1]; cursor = { ts: last.last_activity_at, id: last.id }; }
    $('dc-loadmore').hidden = !d.has_more;
    status(box.children.length ? '' : (tab === 'mine' ? 'You have not started any discussions yet.' : ($('dc-q').value || $('dc-cat').value ? 'No discussions match your search.' : 'No discussions yet. Be the first to start one!')));
  }
  async function loadPopular() {
    if (loading) return; loading = true; var box = resetList(false); var r = await rpc('discussion_popular', { p_category: $('dc-cat').value || null, p_days: 30 }); loading = false;
    if (r.error) { status(NP.dcError(r.error), true); return; }
    r.data.items.forEach(function (x) { box.appendChild(card(x)); }); status(box.children.length ? '' : 'Nothing is popular yet. Mark helpful posts and join discussions to get things started.');
  }
  async function loadSaved(more) {
    if (loading) return; loading = true; var box = resetList(more); var args = { p_limit: 15 }; if (cursor) { args.p_before_ts = cursor.ts; args.p_before_id = cursor.id; }
    var r = await rpc('discussion_saved_list', args); loading = false; if (r.error) { status(NP.dcError(r.error), true); return; }
    r.data.items.forEach(function (x) { box.appendChild(card(x.card)); });
    if (r.data.items.length) { var l = r.data.items[r.data.items.length - 1]; cursor = { ts: l.saved_at, id: l.card.id }; }
    $('dc-loadmore').hidden = !r.data.has_more; status(box.children.length ? '' : 'You have not saved any discussions yet. Use the Save button on a discussion.');
  }
  async function loadReplies(more) {
    if (loading) return; loading = true; var box = resetList(more); var args = { p_limit: 15 }; if (cursor) { args.p_before_ts = cursor.ts; args.p_before_id = cursor.id; }
    var r = await rpc('discussion_my_replies', args); loading = false; if (r.error) { status(NP.dcError(r.error), true); return; }
    r.data.items.forEach(function (x) { box.appendChild(replyCard(x)); });
    if (r.data.items.length) { var l = r.data.items[r.data.items.length - 1]; cursor = { ts: l.created_at, id: l.id }; }
    $('dc-loadmore').hidden = !r.data.has_more; status(box.children.length ? '' : 'You have not replied to any discussion yet.');
  }
  function setTab(t) {
    tab = t; TABS.forEach(function (k) { $('tab-' + k).setAttribute('aria-selected', k === t ? 'true' : 'false'); });
    $('dc-filters').hidden = t === 'replies' || t === 'cats' || t === 'saved'; $('dc-q').parentNode.querySelector('#dc-q').hidden = t === 'popular';
    $('dc-q').disabled = t === 'popular'; $('dc-loadmore').hidden = true;
    if (t === 'cats') { loadCats().then(renderCatsTab); return; }
    if (t === 'replies') loadReplies(false); else if (t === 'saved') loadSaved(false); else if (t === 'popular') loadPopular(); else loadFeed(false);
  }
  function more() { if (tab === 'replies') loadReplies(true); else if (tab === 'saved') loadSaved(true); else loadFeed(true); }

  /* ---------- create / edit form (with images) ---------- */
  function renderPending() {
    var ul = $('dc-f-filelist'); ul.textContent = '';
    pendingFiles.forEach(function (f, i) { var li = el('li'); li.appendChild(el('span', f.name + ' (' + Math.max(1, Math.round(f.size / 1024)) + ' KB)')); var b = el('button', 'Remove', 'dc-link'); b.type = 'button'; b.addEventListener('click', function () { pendingFiles.splice(i, 1); renderPending(); }); li.appendChild(b); ul.appendChild(li); });
  }
  function openForm(mode, d) {
    formMode = mode; pendingFiles = []; renderPending(); $('dc-mtitle').textContent = mode === 'edit' ? 'Edit discussion' : 'New discussion'; $('dc-f-err').textContent = '';
    var sel = $('dc-f-cat'); sel.textContent = ''; cats.forEach(function (c) { var o = el('option', c.name); o.value = c.id; sel.appendChild(o); });
    $('dc-f-cat').value = mode === 'edit' ? d.category.id : (defaultCat || (cats[0] && cats[0].id)); $('dc-f-cat').disabled = mode === 'edit';
    $('dc-f-title').value = mode === 'edit' ? d.title : ''; $('dc-f-body').value = mode === 'edit' ? d.body : ''; $('dc-f-files').value = '';
    $('dc-f-files').hidden = $('dc-f-fileslbl').hidden = $('dc-f-filelist').hidden = mode === 'edit';
    $('dc-f-save').textContent = mode === 'edit' ? 'Save changes' : 'Post discussion'; $('dc-modal').hidden = false; document.body.classList.add('dc-lock'); $('dc-f-title').focus();
  }
  function closeForm() { $('dc-modal').hidden = true; document.body.classList.remove('dc-lock'); }
  function pickFiles(input, err) {
    var room = 3 - pendingFiles.length; var fs = Array.prototype.slice.call(input.files || []); var msg = '';
    fs.forEach(function (f) { var bad = NP.dcCheckFile(f); if (bad) msg = f.name + ': ' + bad; else if (room > 0) { pendingFiles.push(f); room--; } else msg = 'You can attach up to 3 images.'; });
    input.value = ''; err.textContent = msg; renderPending();
  }
  async function submitForm(e) {
    e.preventDefault(); var err = $('dc-f-err'), t = $('dc-f-title').value.replace(/\s+/g, ' ').trim(), b = $('dc-f-body').value.trim();
    if (t.length < 5 || t.length > 150) { err.textContent = 'The title must be between 5 and 150 characters.'; return; }
    if (b.length < 10 || b.length > 4000) { err.textContent = 'The text must be between 10 and 4000 characters.'; return; }
    err.textContent = ''; var btn = $('dc-f-save'); btn.disabled = true;
    var r = formMode === 'edit' ? await rpc('discussion_update', { p_id: curId, p_title: t, p_body: b }) : await rpc('discussion_create', { p_category: $('dc-f-cat').value, p_title: t, p_body: b });
    if (r.error) { btn.disabled = false; err.textContent = NP.dcError(r.error); return; }
    var id = formMode === 'edit' ? curId : r.data, errs = [];
    if (formMode !== 'edit' && pendingFiles.length) { err.textContent = 'Uploading images\u2026'; errs = await NP.dcUploadAll(ctx.sb, ctx.user.id, pendingFiles, id, null); }
    btn.disabled = false; closeForm();
    if (errs.length) alert('Your discussion was posted, but some images were not attached:\n' + errs.join('\n'));
    if (formMode === 'edit') showDetail(curId); else location.href = 'discussion.html?d=' + encodeURIComponent(id);
  }

  /* ---------- report ---------- */
  function openReport(target) { reportTarget = target; $('dc-r-err').textContent = ''; $('dc-r-details').value = ''; $('dc-r-reason').value = 'spam'; $('dc-rtitle').textContent = target.reply ? 'Report this reply' : 'Report this discussion'; $('dc-rmodal').hidden = false; document.body.classList.add('dc-lock'); $('dc-r-reason').focus(); }
  function closeReport() { $('dc-rmodal').hidden = true; document.body.classList.remove('dc-lock'); }
  async function submitReport(e) {
    e.preventDefault(); var btn = $('dc-r-save'); btn.disabled = true;
    var r = await rpc('discussion_report', { p_discussion: reportTarget.discussion, p_reply: reportTarget.reply || null, p_reason: $('dc-r-reason').value, p_details: $('dc-r-details').value.trim() || null });
    btn.disabled = false; if (r.error) { $('dc-r-err').textContent = NP.dcError(r.error); return; }
    closeReport(); showDetail(curId);
  }

  /* ---------- detail ---------- */
  function stopPoll() { if (pollTimer) { clearInterval(pollTimer); pollTimer = null; } }
  function back() { var a = el('a', '\u2190 Back to discussions', 'dc-back'); a.href = 'discussion.html'; return a; }
  function btn(text, cls, fn, label) { var b = el('button', text, 'dc-btn ' + cls); b.type = 'button'; if (label) b.setAttribute('aria-label', label); b.addEventListener('click', fn); return b; }
  async function toggle(fn, args, id) { var r = await rpc(fn, args); if (r.error) { alert(NP.dcError(r.error)); return; } showDetail(id); }
  async function removeAtt(a, id) { if (!confirm('Remove this image?')) return; var r = await NP.dcRemoveAtt(ctx.sb, a.id); if (r.error) alert(NP.dcError(r.error)); showDetail(id); }
  async function showDetail(id, quiet) {
    curId = id; var v = $('dc-detail-view');
    var r = await rpc('discussion_get', { p_id: id });
    if (r.error) { stopPoll(); v.textContent = ''; v.appendChild(back()); v.appendChild(el('div', NP.dcError(r.error), 'dc-card')); return; }
    var d = r.data.discussion, reps = r.data.replies;
    var typing = document.activeElement && document.activeElement.id === 'dc-r-body' && document.activeElement.value;
    if (quiet && typing) { var c = $('dc-rcount'); if (c) c.textContent = plural(d.reply_count, 'reply'); return; }
    v.textContent = ''; v.appendChild(back());
    var a = el('article', null, 'dc-card dc-detail'); a.appendChild(who(d.author_name, d.author_initials, NP.dcAgo(d.created_at) + (d.edited ? ' \u00b7 edited' : ''), d.is_mine));
    var meta = el('div', null, 'dc-meta'); meta.appendChild(badge(d.category)); if (d.is_pinned) meta.appendChild(el('span', 'Pinned', 'dc-badge pin')); if (d.is_featured) meta.appendChild(el('span', 'Featured', 'dc-badge feat')); if (d.status === 'closed') meta.appendChild(el('span', 'Closed', 'dc-badge closed')); if (d.has_answer) meta.appendChild(el('span', 'Answered', 'dc-badge ans')); a.appendChild(meta);
    a.appendChild(el('h2', d.title, 'dc-dtitle')); a.appendChild(el('div', d.body, 'dc-body'));
    if (d.attachments.length) a.appendChild(NP.dcRenderAtts(ctx.sb, d.attachments, d.is_mine ? function (x) { removeAtt(x, d.id); } : null));
    var act = el('div', null, 'dc-actions dc-left');
    if (!d.is_mine) { var hb = btn('\u2665 Helpful \u00b7 ' + d.helpful_count, 'ghost' + (d.i_helpful ? ' on' : ''), function () { toggle('discussion_toggle_helpful', { p_discussion: d.id }, d.id); }, d.i_helpful ? 'Remove helpful mark' : 'Mark as helpful'); hb.setAttribute('aria-pressed', d.i_helpful ? 'true' : 'false'); hb.id = 'dc-helpful'; act.appendChild(hb); }
    else act.appendChild(el('span', '\u2665 ' + d.helpful_count + ' helpful', 'dc-count'));
    var sv = btn(d.is_saved ? 'Saved' : 'Save', 'ghost' + (d.is_saved ? ' on' : ''), function () { toggle('discussion_toggle_save', { p_discussion: d.id }, d.id); }, d.is_saved ? 'Remove from saved discussions' : 'Save this discussion'); sv.id = 'dc-save'; sv.setAttribute('aria-pressed', d.is_saved ? 'true' : 'false'); act.appendChild(sv);
    if (d.can_report) { var rp = btn(d.i_reported ? 'Reported' : 'Report', 'ghost', function () { openReport({ discussion: d.id }); }); rp.id = 'dc-report'; rp.disabled = d.i_reported; act.appendChild(rp); }
    if (d.can_edit) act.appendChild(btn('Edit', 'ghost', function () { openForm('edit', d); }));
    if (d.can_delete) act.appendChild(btn('Delete', 'danger', async function () {
      if (!confirm('Delete this discussion? This cannot be undone.')) return;
      for (var i = 0; i < d.attachments.length; i++) await NP.dcRemoveAtt(ctx.sb, d.attachments[i].id);
      var x = await rpc('discussion_delete', { p_id: d.id }); if (x.error) { alert(NP.dcError(x.error)); return; } location.href = 'discussion.html'; }));
    a.appendChild(act); v.appendChild(a);
    var h = el('h3', null, 'dc-rh'); var cnt = el('span', plural(d.reply_count, 'reply')); cnt.id = 'dc-rcount'; h.appendChild(cnt); v.appendChild(h);
    var list = el('div'); list.id = 'dc-replies'; if (!reps.length) list.appendChild(el('p', 'No replies yet.', 'dc-empty'));
    reps.forEach(function (x) {
      var c = el('article', null, 'dc-card dc-reply' + (x.is_answer ? ' answer' : '')); c.id = 'r-' + x.id; c.appendChild(who(x.author_name, x.author_initials, NP.dcAgo(x.created_at), x.is_mine));
      if (x.is_answer) c.appendChild(el('span', '\u2713 Helpful answer', 'dc-badge ans'));
      c.appendChild(el('div', x.body, 'dc-body')); if (x.attachments.length) c.appendChild(NP.dcRenderAtts(ctx.sb, x.attachments, x.is_mine ? function (y) { removeAtt(y, d.id); } : null));
      var ra = el('div', null, 'dc-actions dc-left');
      if (!x.is_mine) { var h2 = btn('\u2665 Helpful \u00b7 ' + x.helpful_count, 'ghost sm' + (x.i_helpful ? ' on' : ''), function () { toggle('discussion_toggle_helpful', { p_discussion: d.id, p_reply: x.id }, d.id); }); h2.setAttribute('aria-pressed', x.i_helpful ? 'true' : 'false'); h2.className += ' dc-rhelp'; ra.appendChild(h2); } else ra.appendChild(el('span', '\u2665 ' + x.helpful_count, 'dc-count'));
      if (x.can_mark_answer) { var mk = btn(x.is_answer ? 'Unmark answer' : 'Mark as answer', 'ghost sm', function () { toggle('discussion_mark_answer', { p_discussion: d.id, p_reply: x.id }, d.id); }); mk.className += ' dc-mark'; ra.appendChild(mk); }
      if (x.can_report) { var rr = btn(x.i_reported ? 'Reported' : 'Report', 'ghost sm dc-rrep', function () { openReport({ discussion: d.id, reply: x.id }); }); rr.disabled = x.i_reported; ra.appendChild(rr); }
      if (x.can_delete) ra.appendChild(btn('Delete my reply', 'ghost sm', async function () { for (var i = 0; i < x.attachments.length; i++) await NP.dcRemoveAtt(ctx.sb, x.attachments[i].id); var z = await rpc('discussion_reply_delete', { p_reply: x.id }); if (z.error) alert(NP.dcError(z.error)); showDetail(d.id); }));
      c.appendChild(ra); list.appendChild(c);
    }); v.appendChild(list);
    if (d.can_reply) v.appendChild(replyForm(d)); else v.appendChild(el('div', 'This discussion is closed. You can read it but not reply.', 'dc-card dc-closednote'));
    if (!quiet && location.hash.indexOf('#r-') === 0) { var tgt = document.getElementById(location.hash.slice(1)); if (tgt) { tgt.scrollIntoView({ block: 'center' }); tgt.classList.add('flash'); } }
    stopPoll(); if (d.status === 'open') pollTimer = setInterval(function () { if (!document.hidden) showDetail(id, true); }, 30000);
  }
  function replyForm(d) {
    var f = el('form', null, 'dc-card dc-rform'); f.noValidate = true; var lb = el('label', 'Write a reply'); lb.htmlFor = 'dc-r-body'; var ta = el('textarea'); ta.id = 'dc-r-body'; ta.rows = 4; ta.maxLength = 2000;
    var fl = el('label', 'Attach images (optional, up to 3, 2 MB each)'); fl.htmlFor = 'dc-rfiles'; fl.className = 'dc-sublabel'; var fi = document.createElement('input'); fi.type = 'file'; fi.id = 'dc-rfiles'; fi.accept = 'image/jpeg,image/png,image/webp'; fi.multiple = true;
    var picked = [], ul = el('ul', null, 'dc-filelist'); var er = el('div', null, 'dc-err'); er.setAttribute('role', 'alert'); var bt = el('button', 'Post reply', 'dc-btn'); bt.type = 'submit';
    function draw() { ul.textContent = ''; picked.forEach(function (p, i) { var li = el('li'); li.appendChild(el('span', p.name)); var b = el('button', 'Remove', 'dc-link'); b.type = 'button'; b.addEventListener('click', function () { picked.splice(i, 1); draw(); }); li.appendChild(b); ul.appendChild(li); }); }
    fi.addEventListener('change', function () { var msg = ''; Array.prototype.forEach.call(fi.files, function (x) { var bad = NP.dcCheckFile(x); if (bad) msg = x.name + ': ' + bad; else if (picked.length < 3) picked.push(x); else msg = 'You can attach up to 3 images.'; }); fi.value = ''; er.textContent = msg; draw(); });
    [lb, ta, fl, fi, ul, er, bt].forEach(function (n) { f.appendChild(n); });
    f.addEventListener('submit', async function (e) {
      e.preventDefault(); var t = ta.value.trim(); if (t.length < 2 || t.length > 2000) { er.textContent = 'A reply must be between 2 and 2000 characters.'; return; }
      er.textContent = ''; bt.disabled = true; var z = await rpc('discussion_reply', { p_discussion: d.id, p_body: t });
      if (z.error) { bt.disabled = false; er.textContent = NP.dcError(z.error); return; }
      var errs = picked.length ? await NP.dcUploadAll(ctx.sb, ctx.user.id, picked, d.id, z.data) : []; bt.disabled = false;
      if (errs.length) alert('Your reply was posted, but some images were not attached:\n' + errs.join('\n')); showDetail(d.id);
    });
    return f;
  }

  /* ---------- start ---------- */
  async function start() {
    var guard = $('dc-guard'); chrome();
    var prob = NP.configProblem(), sb = NP.client();
    if (prob || !sb) { guard.textContent = prob || 'Account services are unavailable.'; return; }
    var u = await NP.currentUser(); if (!u) { location.replace('login.html?next=discussion.html'); return; }
    var adm = await sb.rpc('is_admin');
    if (adm.data === true) { guard.hidden = true; $('dc-admin').hidden = false; return; }
    var c = await NP.studentGuard(guard, 'discussion.html'); if (!c) return; ctx = c; ctx.user = ctx.user || u;
    $('dc-avatar').textContent = initials(c.profile.full_name); guard.hidden = true; $('dc-app').hidden = false; $('dc-bell').hidden = false;
    await loadCats(); if (!cats.length) status('Discussions are not available right now.', true);
    $('dc-create').addEventListener('click', function () { openForm('new'); });
    $('dc-f-cancel').addEventListener('click', closeForm); $('dc-form').addEventListener('submit', submitForm); $('dc-f-files').addEventListener('change', function () { pickFiles($('dc-f-files'), $('dc-f-err')); });
    $('dc-r-cancel').addEventListener('click', closeReport); $('dc-rform2').addEventListener('submit', submitReport);
    $('dc-modal').addEventListener('click', function (e) { if (e.target === $('dc-modal')) closeForm(); }); $('dc-rmodal').addEventListener('click', function (e) { if (e.target === $('dc-rmodal')) closeReport(); });
    TABS.forEach(function (k) { $('tab-' + k).addEventListener('click', function () { setTab(k); }); });
    $('dc-filters').addEventListener('submit', function (e) { e.preventDefault(); if (tab === 'popular') loadPopular(); else loadFeed(false); }); $('dc-cat').addEventListener('change', function () { if (tab === 'popular') loadPopular(); else loadFeed(false); });
    $('dc-loadmore').addEventListener('click', more); $('dc-bell').addEventListener('click', openNotes); $('dc-readall').addEventListener('click', readAll);
    refreshBadge(); bellTimer = setInterval(refreshBadge, 60000);
    var id = new URLSearchParams(location.search).get('d');
    if (id) { $('dc-list-view').hidden = true; $('dc-detail-view').hidden = false; await showDetail(id); } else { loadPopularPanel(); await loadFeed(false); }
    document.addEventListener('visibilitychange', function () { if (!document.hidden) { refreshBadge(); if (curId && pollTimer) showDetail(curId, true); } });
  }
  document.addEventListener('DOMContentLoaded', start);
})();
