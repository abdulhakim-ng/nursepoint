/* NursePoint Academy - Academic Discussion management (administrators only). Every action is an admin_discussion_* database function that re-checks the administrator
   on the server; this page only presents the results. Student text is always inserted with textContent. Students never see or reach these functions. */
(function () {
  'use strict';
  var NP = window.NP, $ = function (id) { return document.getElementById(id); }, el = NP.dcEl, sb = null;
  var cur = { tab: 'disc', discCursor: null, repCursor: null, logCursor: null, open: null };
  function plural(n, w) { return n + ' ' + w + (n === 1 ? '' : 's'); }
  function msg(t, bad) { var m = $('ad-msg'); m.textContent = t || ''; m.className = 'ad-msg' + (bad ? ' bad' : ''); }
  async function rpc(fn, a) { var r = await sb.rpc(fn, a || {}); if (r.error) msg(NP.dcError(r.error), true); return r; }

  /* ---- tabs / stats ---- */
  var TABS = ['disc', 'rep', 'cat', 'log'];
  function setTab(t) { cur.tab = t; TABS.forEach(function (k) { $('atab-' + k).setAttribute('aria-selected', k === t ? 'true' : 'false'); $('ad-p-' + k).hidden = k !== t; }); msg('');
    if (t === 'disc') loadList(false); else if (t === 'rep') loadReports(false); else if (t === 'cat') loadCats(); else loadLog(false); }
  async function loadStats() {
    var r = await sb.rpc('admin_discussion_stats'); if (r.error) return; var s = r.data, box = $('ad-stats'); box.textContent = '';
    [['Discussions', s.discussions], ['Open', s.open], ['Closed', s.closed], ['Hidden', s.hidden], ['Replies', s.replies], ['Hidden replies', s.hidden_replies], ['Open reports', s.open_reports], ['Categories', s.categories]].forEach(function (x) {
      var d = el('div', null, 'ad-stat'); d.appendChild(el('strong', String(x[1]))); d.appendChild(el('span', x[0])); box.appendChild(d); });
    var n = $('ad-repn'); n.textContent = s.open_reports; n.hidden = !s.open_reports;
  }
  async function fillCats() { var r = await sb.rpc('admin_discussion_categories'); if (r.error) return r; var sel = $('ad-cat'); while (sel.options.length > 1) sel.remove(1); r.data.items.forEach(function (c) { var o = el('option', c.name + (c.is_active ? '' : ' (inactive)')); o.value = c.id; sel.appendChild(o); }); return r; }

  /* ---- discussions ---- */
  function row(d) {
    var a = el('article', null, 'dc-card ad-item' + (d.status === 'hidden' ? ' hidden-row' : '')); var h = el('h3', d.title); a.appendChild(h);
    var meta = el('div', null, 'dc-meta'); meta.appendChild(el('span', d.category.name, 'dc-badge top')); meta.appendChild(el('span', d.status, 'dc-badge st-' + d.status));
    if (d.is_pinned) meta.appendChild(el('span', 'Pinned', 'dc-badge pin')); if (d.is_featured) meta.appendChild(el('span', 'Featured', 'dc-badge feat')); if (d.open_reports) meta.appendChild(el('span', plural(d.open_reports, 'open report'), 'dc-badge rep')); a.appendChild(meta);
    a.appendChild(el('p', d.preview, 'dc-prev')); a.appendChild(el('div', d.author_name + ' \u00b7 ' + plural(d.reply_count, 'reply') + ' \u00b7 \u2665 ' + d.helpful_count + ' \u00b7 ' + plural(d.attachment_count, 'image') + ' \u00b7 ' + NP.dcAgo(d.last_activity_at), 'dc-foot'));
    var b = el('button', 'Review & moderate', 'dc-btn'); b.type = 'button'; b.addEventListener('click', function () { openDetail(d.id); }); a.appendChild(b); return a;
  }
  async function loadList(more) {
    var box = $('ad-list'); if (!more) { box.textContent = ''; cur.discCursor = null; $('ad-more').hidden = true; msg('Loading\u2026'); }
    var a = { p_status: $('ad-status').value || null, p_category: $('ad-cat').value || null, p_search: $('ad-q').value.trim() || null, p_flag: $('ad-flag').value || null, p_limit: 20 };
    if (cur.discCursor) { a.p_before_ts = cur.discCursor.ts; a.p_before_id = cur.discCursor.id; }
    var r = await rpc('admin_discussion_list', a); if (r.error) return; if (!more) msg('');
    r.data.items.forEach(function (d) { box.appendChild(row(d)); });
    if (r.data.items.length) { var l = r.data.items[r.data.items.length - 1]; cur.discCursor = { ts: l.last_activity_at, id: l.id }; }
    $('ad-more').hidden = !r.data.has_more; if (!box.children.length) msg('No discussions match these filters.');
  }

  /* ---- detail / moderation ---- */
  function closeModal() { $('ad-modal').hidden = true; document.body.classList.remove('dc-lock'); cur.open = null; }
  async function openDetail(id) {
    var r = await rpc('admin_discussion_get', { p_id: id }); if (r.error) return; cur.open = id; var d = r.data.discussion, reps = r.data.replies, body = $('ad-mbody'); body.textContent = '';
    $('ad-mtitle').textContent = d.title; var meta = el('div', null, 'dc-meta'); meta.appendChild(el('span', d.category.name, 'dc-badge top')); meta.appendChild(el('span', d.status, 'dc-badge st-' + d.status)); if (d.is_pinned) meta.appendChild(el('span', 'Pinned', 'dc-badge pin')); if (d.is_featured) meta.appendChild(el('span', 'Featured', 'dc-badge feat')); body.appendChild(meta);
    body.appendChild(el('p', 'By ' + d.author_name + ' \u00b7 ' + NP.dcAgo(d.created_at), 'dc-foot')); body.appendChild(el('div', d.body, 'dc-body'));
    function atts(list) { return list.length ? NP.dcRenderAtts(sb, list.map(function (x) { return { id: x.id, path: x.path, can_delete: true }; }), async function (x) { if (!confirm('Remove this image for everyone?')) return; var z = await rpc('admin_discussion_attachment_remove', { p_attachment: x.id, p_note: $('ad-note').value }); if (!z.error) { await sb.storage.from('discussion-attachments').remove([z.data]); msg('Image removed.'); openDetail(id); loadStats(); } }) : null; }
    var ad = atts(d.attachments); if (ad) body.appendChild(ad);
    var note = el('label', 'Moderator note (optional, recorded in the activity log)'); note.htmlFor = 'ad-note'; var ni = el('input'); ni.id = 'ad-note'; ni.maxLength = 500; ni.autocomplete = 'off'; body.appendChild(note); body.appendChild(ni);
    var acts = el('div', null, 'ad-actions');
    function act(label, action, cls) { var b = el('button', label, 'dc-btn ' + (cls || 'ghost')); b.type = 'button'; b.setAttribute('data-act', action); b.addEventListener('click', async function () { var z = await rpc('admin_discussion_set', { p_id: id, p_action: action, p_note: ni.value || null }); if (!z.error) { msg('Done: ' + label + '.'); await openDetail(id); loadStats(); if (cur.tab === 'disc') loadList(false); } }); acts.appendChild(b); }
    if (d.status === 'open' || d.status === 'closed') { act(d.is_pinned ? 'Unpin' : 'Pin', d.is_pinned ? 'unpin' : 'pin'); act(d.is_featured ? 'Unfeature' : 'Feature', d.is_featured ? 'unfeature' : 'feature'); act(d.status === 'open' ? 'Close' : 'Reopen', d.status === 'open' ? 'close' : 'reopen'); act('Hide', 'hide', 'danger'); }
    else if (d.status === 'hidden') act('Restore', 'restore', 'primary');
    body.appendChild(acts);
    body.appendChild(el('h3', plural(reps.length, 'reply') + ' (including hidden)', 'dc-rh'));
    if (!reps.length) body.appendChild(el('p', 'No replies.', 'dc-empty'));
    reps.forEach(function (x) {
      var c = el('article', null, 'dc-card dc-reply' + (x.status === 'hidden' ? ' hidden-row' : '')); c.appendChild(el('div', x.author_name + ' \u00b7 ' + NP.dcAgo(x.created_at) + ' \u00b7 ' + x.status + (x.open_reports ? ' \u00b7 ' + plural(x.open_reports, 'open report') : ''), 'dc-foot'));
      c.appendChild(el('div', x.body, 'dc-body')); var ar = atts(x.attachments); if (ar) c.appendChild(ar);
      var b = el('button', x.status === 'hidden' ? 'Restore reply' : 'Hide reply', 'dc-btn ' + (x.status === 'hidden' ? 'ghost' : 'danger')); b.type = 'button'; b.setAttribute('data-reply-act', x.status === 'hidden' ? 'restore' : 'hide');
      b.addEventListener('click', async function () { var z = await rpc('admin_discussion_reply_set', { p_reply: x.id, p_action: x.status === 'hidden' ? 'restore' : 'hide', p_note: ni.value || null }); if (!z.error) { msg('Reply ' + z.data + '.'); await openDetail(id); loadStats(); } });
      c.appendChild(b); body.appendChild(c);
    });
    $('ad-modal').hidden = false; document.body.classList.add('dc-lock');
  }

  /* ---- reports ---- */
  async function loadReports(more) {
    var box = $('ad-replist'); if (!more) { box.textContent = ''; cur.repCursor = null; $('ad-repmore').hidden = true; }
    var a = { p_status: $('ad-rstatus').value, p_limit: 20 }; if (cur.repCursor) { a.p_before_ts = cur.repCursor.ts; a.p_before_id = cur.repCursor.id; }
    var r = await rpc('admin_discussion_reports', a); if (r.error) return; msg('');
    r.data.items.forEach(function (x) {
      var c = el('article', null, 'dc-card ad-item'); c.appendChild(el('h3', (x.target_type === 'reply' ? 'Reply on: ' : 'Discussion: ') + x.discussion_title));
      var meta = el('div', null, 'dc-meta'); meta.appendChild(el('span', x.reason, 'dc-badge rep')); meta.appendChild(el('span', x.status, 'dc-badge st-' + x.status)); meta.appendChild(el('span', 'target: ' + x.target_status, 'dc-badge closed')); c.appendChild(meta);
      c.appendChild(el('p', x.target_text, 'dc-prev')); c.appendChild(el('div', 'Reported by ' + x.reporter_name + ' \u00b7 author ' + x.target_author + ' \u00b7 ' + NP.dcAgo(x.created_at), 'dc-foot'));
      if (x.details) c.appendChild(el('p', 'Reporter note: ' + x.details, 'dc-prev')); if (x.resolution_note) c.appendChild(el('p', 'Resolution note: ' + x.resolution_note, 'dc-prev'));
      var acts = el('div', null, 'ad-actions'); var v = el('button', 'Review & moderate', 'dc-btn ghost'); v.type = 'button'; v.addEventListener('click', function () { openDetail(x.discussion_id); }); acts.appendChild(v);
      if (x.status === 'open') { var n = el('input'); n.placeholder = 'Resolution note (optional)'; n.maxLength = 500; n.setAttribute('aria-label', 'Resolution note'); acts.appendChild(n);
        [['Resolve', 'resolve', 'dc-btn'], ['Dismiss', 'dismiss', 'dc-btn ghost']].forEach(function (p) { var b = el('button', p[0], p[2]); b.type = 'button'; b.setAttribute('data-report', p[1]); b.addEventListener('click', async function () { var z = await rpc('admin_discussion_report_resolve', { p_report: x.id, p_action: p[1], p_note: n.value || null }); if (!z.error) { msg(p[0] + 'd ' + plural(z.data, 'report') + '.'); loadReports(false); loadStats(); } }); acts.appendChild(b); }); }
      c.appendChild(acts); box.appendChild(c);
    });
    if (r.data.items.length) { var l = r.data.items[r.data.items.length - 1]; cur.repCursor = { ts: l.created_at, id: l.id }; }
    $('ad-repmore').hidden = !r.data.has_more; if (!box.children.length) msg('No ' + $('ad-rstatus').value + ' reports.');
  }

  /* ---- categories ---- */
  async function loadCats() {
    var r = await fillCats(); if (!r || r.error) return; var box = $('ad-catlist'); box.textContent = '';
    r.data.items.forEach(function (c) {
      var card = el('article', null, 'dc-card ad-cat' + (c.is_active ? '' : ' hidden-row')); var nm = el('input'); nm.value = c.name; nm.maxLength = 80; nm.setAttribute('aria-label', 'Category name'); nm.disabled = c.kind !== 'topic';
      var top = el('div', null, 'ad-row'); top.appendChild(nm); card.appendChild(top);
      card.appendChild(el('div', c.kind + ' \u00b7 ' + plural(c.count, 'discussion') + ' \u00b7 ' + (c.is_active ? 'active' : 'inactive'), 'dc-foot'));
      var acts = el('div', null, 'ad-actions');
      if (c.kind === 'topic') { var sv = el('button', 'Save name', 'dc-btn ghost'); sv.type = 'button'; sv.addEventListener('click', async function () { var z = await rpc('admin_discussion_category_save', { p_id: c.id, p_name: nm.value, p_sort: null }); if (!z.error) { msg('Category saved.'); loadCats(); } }); acts.appendChild(sv); }
      var tg = el('button', c.is_active ? 'Deactivate' : 'Activate', 'dc-btn ' + (c.is_active ? 'danger' : 'ghost')); tg.type = 'button'; tg.addEventListener('click', async function () { var z = await rpc('admin_discussion_category_set_active', { p_id: c.id, p_active: !c.is_active }); if (!z.error) { msg('Category ' + (c.is_active ? 'deactivated' : 'activated') + '.'); loadCats(); loadStats(); } }); acts.appendChild(tg);
      card.appendChild(acts); box.appendChild(card);
    });
  }

  /* ---- activity ---- */
  var LABEL = { pin: 'Pinned', unpin: 'Unpinned', feature: 'Featured', unfeature: 'Unfeatured', close: 'Closed', reopen: 'Reopened', hide: 'Hid', restore: 'Restored', hide_reply: 'Hid a reply on', restore_reply: 'Restored a reply on', resolve_report: 'Resolved a report on', dismiss_report: 'Dismissed a report on', category_create: 'Created category', category_edit: 'Edited category', category_activate: 'Activated category', category_deactivate: 'Deactivated category', remove_attachment: 'Removed an image on' };
  async function loadLog(more) {
    var box = $('ad-loglist'); if (!more) { box.textContent = ''; cur.logCursor = null; $('ad-logmore').hidden = true; }
    var a = { p_limit: 30 }; if (cur.logCursor) { a.p_before_ts = cur.logCursor.ts; a.p_before_id = cur.logCursor.id; }
    var r = await rpc('admin_discussion_activity', a); if (r.error) return; msg('');
    r.data.items.forEach(function (x) { var c = el('article', null, 'dc-card ad-log'); c.appendChild(el('b', (x.admin_name || 'An administrator') + ' \u2014 ' + (LABEL[x.action] || x.action) + (x.discussion_title ? ' "' + x.discussion_title + '"' : (x.target_type === 'category' && x.note ? ' "' + x.note + '"' : '')))); c.appendChild(el('div', NP.dcAgo(x.created_at) + (x.note && x.target_type !== 'category' ? ' \u00b7 Note: ' + x.note : ''), 'dc-foot')); box.appendChild(c); });
    if (r.data.items.length) { var l = r.data.items[r.data.items.length - 1]; cur.logCursor = { ts: l.created_at, id: l.id }; }
    $('ad-logmore').hidden = !r.data.has_more; if (!box.children.length) msg('No moderation activity yet.');
  }

  async function start() {
    var g = $('guard-msg'); var c = await NP.adminGuard(g); if (!c) return; sb = c.sb; g.hidden = true; $('admin-dc').hidden = false;
    await Promise.all([loadStats(), fillCats()]);
    TABS.forEach(function (k) { $('atab-' + k).addEventListener('click', function () { setTab(k); }); });
    $('ad-filters').addEventListener('submit', function (e) { e.preventDefault(); loadList(false); });
    $('ad-more').addEventListener('click', function () { loadList(true); }); $('ad-repmore').addEventListener('click', function () { loadReports(true); }); $('ad-logmore').addEventListener('click', function () { loadLog(true); });
    $('ad-rstatus').addEventListener('change', function () { loadReports(false); }); $('ad-mclose').addEventListener('click', closeModal);
    $('ad-modal').addEventListener('click', function (e) { if (e.target === $('ad-modal')) closeModal(); }); document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && !$('ad-modal').hidden) closeModal(); });
    $('ad-catform').addEventListener('submit', async function (e) { e.preventDefault(); var n = $('ad-catname').value; if (n.trim().length < 2) { msg('Enter a category name of at least 2 characters.', true); return; } var z = await rpc('admin_discussion_category_save', { p_id: null, p_name: n, p_sort: null }); if (!z.error) { $('ad-catname').value = ''; msg('Category added.'); loadCats(); loadStats(); } });
    loadList(false);
  }
  document.addEventListener('DOMContentLoaded', start);
})();
