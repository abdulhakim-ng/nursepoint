/* NursePoint Academy - Phase 3: admin Courses Management.
   Convenience UI only. The database (RLS policies + triggers + constraints from migrations 0006-0008) decides what is allowed. */
(function () {
  'use strict';
  var H = window.NP_AUTH_HANDLERS = window.NP_AUTH_HANDLERS || {};
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, depts = [], bySlug = {}, page = 0, PAGE = 15, total = 0, timer = null;
  var acctx = null, editing = null, coverFile = null, removeCover = false;
  var COLS = 'id,code,title,description,department_id,applies_to_all,level,duration_weeks,cover_image_path,learning_objectives,status,enrollment_enabled,requires_approval,programme_id,academic_level_id,semester_id,credit_units,published_at,created_at,updated_at,departments(name,slug)';
  function msg(id, text, kind) { var s = $('#' + id); s.textContent = text; s.className = 'form-status show' + (kind === 'ok' ? ' ok' : ' err'); }

  async function loadCourses() {
    var term = $('#c-search').value.replace(/[%,()*\\"'`]/g, '').trim(), dept = $('#c-dept-f').value, st = $('#c-status-f').value;
    var q = sb.from('courses').select(COLS, { count: 'exact' }).order('updated_at', { ascending: false }).range(page * PAGE, page * PAGE + PAGE - 1);
    if (dept === 'all') q = q.eq('applies_to_all', true); else if (dept) q = q.eq('department_id', dept);
    if (st) q = q.eq('status', st);
    if (term) q = q.or('title.ilike.%' + term + '%,code.ilike.%' + term + '%');
    var r = await q, body = $('#c-body'); body.textContent = '';
    if (r.error) { $('#c-count').textContent = 'Could not load courses.'; return; }
    total = r.count || 0; $('#c-count').textContent = total + (total === 1 ? ' course' : ' courses'); $('#c-empty').hidden = r.data.length > 0;
    r.data.forEach(function (c) {
      var tr = el('tr');
      [['Code', c.code], ['Title', c.title], ['Department', NP.deptLabel(c)], ['Level', NP.COURSE_LEVELS[c.level] || c.level]].forEach(function (x) { var td = el('td', x[1]); td.setAttribute('data-label', x[0]); tr.appendChild(td); });
      var ts = el('td'); ts.setAttribute('data-label', 'Status'); ts.appendChild(NP.pill(NP.COURSE_STATUS[c.status], c.status)); tr.appendChild(ts);
      var ta = el('td'); ta.setAttribute('data-label', ''); var box = el('div', null, 'row-actions');
      var be = el('button', 'Edit', 'btn btn-outline btn-sm'); be.type = 'button'; be.setAttribute('aria-label', 'Edit ' + c.title); be.addEventListener('click', function () { showForm(c); }); box.appendChild(be);
      var next = c.status === 'published' ? 'draft' : 'published', bt = el('button', c.status === 'published' ? 'Unpublish' : (c.status === 'archived' ? 'Publish' : 'Publish'), 'btn btn-sm ' + (c.status === 'published' ? 'btn-navy' : 'btn-green'));
      bt.type = 'button'; bt.setAttribute('aria-label', bt.textContent + ' ' + c.title); bt.addEventListener('click', function () { setStatus(c, next, bt); }); box.appendChild(bt);
      ta.appendChild(box); tr.appendChild(ta); body.appendChild(tr);
    });
    var pages = Math.max(1, Math.ceil(total / PAGE)); $('#pg-info').textContent = 'Page ' + (page + 1) + ' of ' + pages; $('#pg-prev').disabled = page === 0; $('#pg-next').disabled = page + 1 >= pages;
  }
  async function setStatus(c, next, btn) {
    btn.disabled = true;
    var r = await sb.from('courses').update({ status: next }).eq('id', c.id).select('id');
    btn.disabled = false;
    if (r.error || !r.data || !r.data.length) { msg('list-msg', 'The status could not be changed: ' + NP.courseError(r.error), 'err'); return; }
    msg('list-msg', '"' + c.title + '" is now ' + (next === 'published' ? 'published.' : 'unpublished.'), 'ok'); loadCourses();
  }

  function showList() { $('#form-view').hidden = true; $('#list-view').hidden = false; editing = null; window.scrollTo(0, 0); }
  function setPreview(url) {
    var box = $('#cv-preview'); box.textContent = '';
    if (url) { var i = document.createElement('img'); i.src = url; i.alt = 'Cover preview'; box.appendChild(i); } else box.textContent = 'No cover image';
  }
  function showForm(c) {
    editing = c || null; coverFile = null; removeCover = false;
    $('#form-view').hidden = false; $('#list-view').hidden = true;
    $('#form-title').textContent = c ? 'Edit course' : 'Add a new course';
    $('#c-title').value = c ? c.title : ''; $('#c-code').value = c ? c.code : ''; $('#c-desc').value = c ? c.description : '';
    $('#c-dept').value = c ? (c.applies_to_all ? 'all' : (c.departments ? c.departments.slug : '')) : '';
    $('#c-level').value = c ? c.level : 'all'; $('#c-duration').value = c && c.duration_weeks ? c.duration_weeks : '';
    $('#c-obj').value = c ? c.learning_objectives.join('\n') : ''; $('#c-status').value = c ? c.status : 'draft';
    $('#c-enroll').checked = c ? c.enrollment_enabled : true; $('#c-approval').checked = c ? c.requires_approval : false;
    if (acctx) {
      acctx.refresh();
      if (c && c.programme_id) {
        $('#c-prog').value = c.programme_id; $('#c-prog').dispatchEvent(new Event('change'));
        if (c.academic_level_id) { $('#c-alevel').value = c.academic_level_id; $('#c-alevel').dispatchEvent(new Event('change')); }
        if (c.semester_id) $('#c-sem').value = c.semester_id;
      }
      $('#c-credits').value = c && c.credit_units != null ? c.credit_units : '';
    }
    $('#c-cover').value = ''; $('#cv-remove-wrap').hidden = !(c && c.cover_image_path); $('#c-cover-remove').checked = false;
    setPreview(c ? NP.coverUrl(c.cover_image_path) : '');
    $('#btn-delete').hidden = !c; $('#course-form .form-status').textContent = ''; $('#course-form .form-status').className = 'form-status';
    ['c-title', 'c-code', 'c-desc', 'c-dept', 'c-level', 'c-duration', 'c-obj', 'c-status'].forEach(function (id) { var e = $('#' + id + '-err'); if (e) e.textContent = ''; });
    window.scrollTo(0, 0); $('#c-title').focus();
  }

  H.course = async function (form) {
    var fe = function (id, t) { $('#' + id + '-err').textContent = t; };
    var dur = $('#c-duration').value.trim(), durN = dur ? Number(dur) : null;
    if (dur && (!/^\d+$/.test(dur) || durN < 1 || durN > 260)) { fe('c-duration', 'Enter a whole number of weeks from 1 to 260.'); $('#c-duration').focus(); return; }
    var objs = $('#c-obj').value.split('\n').map(function (s) { return s.trim(); }).filter(Boolean);
    if (objs.length > 20) { fe('c-obj', 'Use at most 20 objectives.'); return; }
    if (objs.some(function (o) { return o.length > 300; })) { fe('c-obj', 'Each objective must be 300 characters or fewer.'); return; }
    var cr = $('#c-credits').value.trim();
    if (acctx && cr && (!/^\d+$/.test(cr) || Number(cr) > 30)) { fe('c-credits', 'Enter a whole number from 0 to 30.'); $('#c-credits').focus(); return; }
    var slug = $('#c-dept').value, all = slug === 'all';
    if (!all && !bySlug[slug]) { fe('c-dept', 'Please choose a department.'); return; }
    var btn = $('button[type=submit]', form); btn.disabled = true; NP.setStatus(form, 'Saving…', 'ok');
    var oldPath = editing ? editing.cover_image_path : null, newPath = oldPath, uploaded = null;
    try {
      if (coverFile) {
        var blob = await NP.resizeImage(coverFile, 1000);
        if (blob.size > 1048576) throw new Error('too_big');
        uploaded = (window.crypto && crypto.randomUUID ? crypto.randomUUID() : String(Date.now()) + Math.random().toString(16).slice(2)) + '.jpg';
        var up = await sb.storage.from('course-covers').upload(uploaded, blob, { contentType: 'image/jpeg', upsert: false });
        if (up.error) throw new Error('upload');
        newPath = uploaded;
      } else if (removeCover) newPath = null;
    } catch (e) {
      btn.disabled = false; NP.setStatus(form, e.message === 'too_big' ? 'The picture is still too large after shrinking. Choose a smaller picture.' : 'The cover picture could not be uploaded. Check that it is a JPG, PNG or WebP picture and try again.', 'error'); return;
    }
    var payload = { code: $('#c-code').value.trim(), title: $('#c-title').value.trim(), description: $('#c-desc').value.trim(), department_id: all ? null : bySlug[slug].id, applies_to_all: all,
      level: $('#c-level').value, duration_weeks: durN, learning_objectives: objs, status: $('#c-status').value, enrollment_enabled: $('#c-enroll').checked, requires_approval: $('#c-approval').checked, cover_image_path: newPath };
    if (acctx) {
      var av = acctx.value();
      payload.programme_id = all ? null : av.programme_id; payload.academic_level_id = all ? null : av.level_id; payload.semester_id = all ? null : av.semester_id;
      payload.credit_units = cr ? Number(cr) : null;
    }
    var r = editing ? await sb.from('courses').update(payload).eq('id', editing.id).select(COLS) : await sb.from('courses').insert(payload).select(COLS);
    btn.disabled = false;
    if (r.error || !r.data || !r.data.length) {
      if (uploaded) sb.storage.from('course-covers').remove([uploaded]);
      var t = r.error && r.error.code === '23505' ? 'That course code is already used. Choose a different code.' :
        r.error && r.error.code === '23514' ? 'One of the values is not valid. Course code: 2-20 letters, numbers, spaces, dots or hyphens. Title: at least 3 characters.' : NP.courseError(r.error);
      NP.setStatus(form, 'The course could not be saved. ' + t, 'error'); return;
    }
    if (oldPath && oldPath !== newPath) sb.storage.from('course-covers').remove([oldPath]);
    var saved = r.data[0]; showList(); msg('list-msg', 'Course "' + saved.title + '" saved (' + NP.COURSE_STATUS[saved.status].toLowerCase() + ').', 'ok'); loadCourses(); loadStats();
  };
  async function del() {
    if (!editing) return;
    if (!window.confirm('Delete "' + editing.title + '" permanently? This cannot be undone. (To keep it but hide it, set the status to Archived instead.)')) return;
    var r = await sb.from('courses').delete().eq('id', editing.id).select('id');
    if (r.error) { NP.setStatus($('#course-form'), r.error.code === '23503' ? 'This course has enrolled students, so it cannot be deleted. Set its status to Archived instead.' : 'The course could not be deleted. ' + NP.courseError(r.error), 'error'); return; }
    if (!r.data || !r.data.length) { NP.setStatus($('#course-form'), 'The course could not be deleted.', 'error'); return; }
    if (editing.cover_image_path) sb.storage.from('course-covers').remove([editing.cover_image_path]);
    var t = editing.title; showList(); msg('list-msg', 'Course "' + t + '" was deleted.', 'ok'); loadCourses(); loadStats();
  }
  async function loadStats() {
    var r = await sb.rpc('admin_course_stats'), s = r.data;
    ['total', 'published', 'unpublished', 'archived'].forEach(function (k) { $('#cs-' + k).textContent = s ? s[k] : '?'; });
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg');
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb;
      var dr = await sb.from('departments').select('id,name,slug').order('name'); depts = dr.data || [];
      depts.forEach(function (d) {
        bySlug[d.slug] = d;
        var o = el('option', d.name); o.value = d.id; $('#c-dept-f').appendChild(o);   // the form's own department list is fixed in the page (slugs + all departments)
      });
      var cat = await NP.academic.load(sb);
      if (cat) { acctx = NP.academic.bind({ cat: cat, dept: function () { return $('#c-dept').value; }, prog: $('#c-prog'), level: $('#c-alevel'), sem: $('#c-sem'), note: $('#c-acad-note'), optional: true }); $('#c-dept').addEventListener('change', function () { acctx.refresh(); }); }
      else NP.academic.hideAll({ prog: $('#c-prog'), level: $('#c-alevel'), sem: $('#c-sem') }), $('#c-credits').closest('.field').hidden = true;
      m.hidden = true; $('#admin-courses').hidden = false; $('#ad-welcome').textContent = 'Courses management';
      await loadStats(); await loadCourses();
      $('#c-search').addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(function () { page = 0; loadCourses(); }, 300); });
      ['c-dept-f', 'c-status-f'].forEach(function (id) { $('#' + id).addEventListener('change', function () { page = 0; loadCourses(); }); });
      $('#pg-prev').addEventListener('click', function () { if (page > 0) { page--; loadCourses(); } });
      $('#pg-next').addEventListener('click', function () { page++; loadCourses(); });
      $('#btn-new').addEventListener('click', function () { showForm(null); });
      $('#btn-cancel').addEventListener('click', showList);
      $('#btn-delete').addEventListener('click', del);
      $('#c-cover').addEventListener('change', function () {
        var f = this.files && this.files[0]; coverFile = null; $('#c-cover-err').textContent = '';
        if (!f) { setPreview(editing ? NP.coverUrl(editing.cover_image_path) : ''); return; }
        if (['image/jpeg', 'image/png', 'image/webp'].indexOf(f.type) < 0) { $('#c-cover-err').textContent = 'Choose a JPG, PNG or WebP picture.'; this.value = ''; return; }
        if (f.size > 8 * 1024 * 1024) { $('#c-cover-err').textContent = 'That picture is larger than 8 MB. Choose a smaller one.'; this.value = ''; return; }
        coverFile = f; removeCover = false; $('#c-cover-remove').checked = false; setPreview(URL.createObjectURL(f));
      });
      $('#c-cover-remove').addEventListener('change', function () { removeCover = this.checked; if (removeCover) { coverFile = null; $('#c-cover').value = ''; setPreview(''); } else setPreview(editing ? NP.coverUrl(editing.cover_image_path) : ''); });
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
