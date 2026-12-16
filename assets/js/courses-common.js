/* NursePoint Academy - Phase 3: helpers shared by the course pages (admin and student).
   Display only. Every permission is enforced by the database (RLS + functions), never by this file. */
(function () {
  'use strict';
  var NP = window.NP;
  NP.COURSE_LEVELS = Object.assign({ all: 'All levels' }, NP.LEVELS);
  NP.ENROLL_STATUS = { pending: 'Pending approval', active: 'Active', completed: 'Completed', cancelled: 'Cancelled' };
  NP.COURSE_STATUS = { draft: 'Unpublished (draft)', published: 'Published', archived: 'Archived' };
  NP.el = function (tag, text, cls) { var e = document.createElement(tag); if (text != null) e.textContent = text; if (cls) e.className = cls; return e; };
  NP.fmtDate = function (d) { try { return new Date(d).toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' }); } catch (e) { return ''; } };
  NP.durationText = function (w) { return w ? w + (w === 1 ? ' week' : ' weeks') : 'Not set'; };
  NP.deptLabel = function (c) { return c.applies_to_all ? 'All departments' : (c.departments && c.departments.name) || ''; };
  NP.icon = function (name) {
    var ns = 'http://www.w3.org/2000/svg', s = document.createElementNS(ns, 'svg'), u = document.createElementNS(ns, 'use');
    s.setAttribute('class', 'ic'); s.setAttribute('aria-hidden', 'true'); u.setAttribute('href', '#i-' + name); s.appendChild(u); return s;
  };
  NP.coverUrl = function (path) {
    var sb = NP.client(); if (!sb || !path || !/^[A-Za-z0-9_\/-]+\.(jpg|jpeg|png|webp)$/.test(path)) return '';
    try { return sb.storage.from('course-covers').getPublicUrl(path).data.publicUrl || ''; } catch (e) { return ''; }
  };
  NP.coverBox = function (c, cls) {
    var box = NP.el('div', null, cls || 'course-cover'), u = NP.coverUrl(c.cover_image_path);
    if (u) { var i = document.createElement('img'); i.src = u; i.alt = ''; i.loading = 'lazy'; i.width = 640; i.height = 280; box.appendChild(i); }
    else box.appendChild(NP.icon('cap'));
    return box;
  };
  NP.pill = function (text, status) { return NP.el('span', text, 'status-pill ' + status); };
  NP.courseError = function (err) {
    var m = ((err && err.message) || '').toLowerCase(), c = (err && err.code) || '';
    if (m.indexOf('already_enrolled') > -1 || c === '23505' && m.indexOf('enroll') > -1) return 'You are already enrolled in this course.';
    if (m.indexOf('wrong_department') > -1) return 'This course belongs to another department.';
    if (m.indexOf('course_not_available') > -1) return 'This course is not available.';
    if (m.indexOf('enrollment_closed') > -1) return 'Enrollment for this course is closed.';
    if (m.indexOf('enrollment_not_found') > -1) return 'No active enrollment was found.';
    if (c === '42501' || m.indexOf('not_authorized') > -1) return 'You are not authorised to do this.';
    if (m.indexOf('failed to fetch') > -1 || m.indexOf('network') > -1) return 'Network problem. Check your internet connection and try again.';
    return 'The action could not be completed. Please try again.';
  };
  /* Shrinks a chosen picture to at most maxW pixels wide (JPEG) in the browser, so uploads stay small on the Free plan. */
  NP.resizeImage = function (file, maxW) {
    return new Promise(function (res, rej) {
      var url = URL.createObjectURL(file), img = new Image();
      img.onload = function () {
        var s = Math.min(1, maxW / img.width), w = Math.max(1, Math.round(img.width * s)), h = Math.max(1, Math.round(img.height * s)), cv = document.createElement('canvas');
        cv.width = w; cv.height = h; var x = cv.getContext('2d'); x.fillStyle = '#fff'; x.fillRect(0, 0, w, h); x.drawImage(img, 0, 0, w, h);
        cv.toBlob(function (b) { URL.revokeObjectURL(url); b ? res(b) : rej(new Error('encode')); }, 'image/jpeg', 0.82);
      };
      img.onerror = function () { URL.revokeObjectURL(url); rej(new Error('bad image')); };
      img.src = url;
    });
  };
  /* Admin guard shared by the admin course pages: returns {sb, user, admin} or null after redirecting. */
  NP.adminGuard = async function (msg) {
    var prob = NP.configProblem(), sb = NP.client();
    if (prob || !sb) { msg.textContent = prob || 'Account services are unavailable.'; return null; }
    var u = await NP.currentUser();
    if (!u) { location.replace('admin-login.html'); return null; }
    var a = await sb.rpc('is_admin');
    if (a.error || a.data !== true) { await sb.auth.signOut(); NP.flash('This account is not authorised to use the admin area.', 'error'); location.replace('admin-login.html'); return null; }
    var m = await sb.from('admins').select('full_name,email').eq('id', u.id).maybeSingle();
    sb.auth.onAuthStateChange(function (ev) { if (ev === 'SIGNED_OUT') location.replace('admin-login.html'); });
    return { sb: sb, user: u, admin: m.data };
  };
  /* Student guard: returns {sb, user, profile} or null after redirecting. */
  NP.studentGuard = async function (msg, next) {
    var prob = NP.configProblem(), sb = NP.client();
    if (prob || !sb) { msg.textContent = prob || 'Account services are unavailable.'; return null; }
    var u = await NP.currentUser();
    if (!u) { location.replace('login.html' + (next ? '?next=' + next : '')); return null; }
    var q = await sb.from('profiles').select('full_name,account_status,department_id,departments(name,slug)').eq('id', u.id).maybeSingle();
    if (q.error) { msg.textContent = 'Your profile could not be loaded. Please refresh the page.'; return null; }
    if (!q.data) {
      var a = await sb.rpc('is_admin');
      if (a.data === true) { location.replace('admin-courses.html'); return null; }
      msg.textContent = 'No student profile was found for this account. Please contact the academy.'; return null;
    }
    if (q.data.account_status !== 'active') { await sb.auth.signOut(); NP.flash('This account has been deactivated. Please contact the academy.', 'error'); location.replace('login.html'); return null; }
    sb.auth.onAuthStateChange(function (ev) { if (ev === 'SIGNED_OUT') location.replace('login.html?loggedout=1'); });
    return { sb: sb, user: u, profile: q.data };
  };
})();
