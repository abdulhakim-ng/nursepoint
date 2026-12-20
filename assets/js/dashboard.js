/* NursePoint Academy - Phase 2: student dashboard (real data from Supabase, protected by login + RLS). */
(function () {
  'use strict';
  var H = window.NP_AUTH_HANDLERS = window.NP_AUTH_HANDLERS || {};
  var NP = window.NP, $ = NP.$;
  var cur = null, sbRef = null;
  function fmt(d) { try { return new Date(d).toLocaleDateString(undefined, { year: 'numeric', month: 'long', day: 'numeric' }); } catch (e) { return ''; } }
  function t(id, v) { var e = document.getElementById(id); if (e) e.textContent = v == null ? '' : v; }
  function render(p) {
    t('d-welcome', 'Welcome, ' + p.full_name.split(' ')[0]);
    t('d-name', p.full_name); t('d-email', p.email); t('d-phone', p.phone); t('d-inst', p.institution);
    t('d-dept', p.departments ? p.departments.name : 'Not set'); t('d-dept-big', p.departments ? p.departments.name : 'Not set');
    t('d-level', p.level_of_study ? (NP.LEVELS[p.level_of_study] || p.level_of_study) : '-'); t('d-since', fmt(p.created_at));
    var st = $('#d-status'); st.textContent = p.account_status === 'active' ? 'Active' : 'Deactivated'; st.className = 'status-pill ' + p.account_status;
    t('d-status-txt', p.account_status === 'active' ? 'Active' : 'Deactivated');
    $('#p-name').value = p.full_name; $('#p-phone').value = p.phone; $('#p-inst').value = p.institution;
  }
  /* Academic profile (Phase 6). Programme can be chosen once; the database validates every combination. */
  var acadCtx = null, acadCat = null;
  function renderAcademic(a) {
    t('d-prog', a && a.programme ? a.programme + (a.verification_status === 'pending' ? ' (structure pending verification)' : '') : 'Not set');
    t('d-alevel', a && a.level ? a.level : (a && a.programme && a.verification_status === 'pending' ? 'Pending verification' : 'Not set'));
    t('d-sem', a && a.semester ? a.semester : (a && a.programme && a.verification_status === 'pending' ? 'Pending verification' : 'Not set'));
    $('#acad-prompt').hidden = !!(a && a.complete);
  }
  async function academicInit(sb, deptSlug) {
    var card = $('#acad-card'), a = null, r = null;
    try { r = await sb.rpc('my_academic_profile'); } catch (e) { r = null; }
    if (!r || r.error) return;                       // migration not applied: keep the older dashboard
    a = r.data; renderAcademic(a);
    acadCat = await NP.academic.load(sb); if (!acadCat) return;
    card.hidden = false;
    acadCtx = NP.academic.bind({ cat: acadCat, dept: function () { return deptSlug; }, prog: $('#ap-prog'), level: $('#ap-level'), sem: $('#ap-sem'), note: $('#acad-note') });
    if (a && a.programme_id) {
      $('#ap-prog').value = a.programme_id; $('#ap-prog').dispatchEvent(new Event('change'));
      if (a.level_id) { $('#ap-level').value = a.level_id; $('#ap-level').dispatchEvent(new Event('change')); }
      if (a.semester_id) $('#ap-sem').value = a.semester_id;
      $('#ap-prog').disabled = true; $('#ap-hint').textContent = 'Your programme can only be changed by an administrator. You can update your level and semester.';
    }
  }
  H.academic = async function (form) {
    var sb = sbRef; if (!sb || !acadCtx) return;
    var v = acadCtx.value(), b = $('button[type=submit]', form); b.disabled = true;
    var r = await sb.rpc('set_my_academic_profile', { p_programme: v.programme_id, p_level: v.level_id, p_semester: v.semester_id });
    b.disabled = false;
    if (r.error) { NP.setStatus(form, NP.academic.errorText(r.error), 'error'); return; }
    renderAcademic(r.data); $('#ap-prog').disabled = true; NP.setStatus(form, 'Your academic profile has been saved.', 'ok');
  };
  H.profile = async function (form) {
    var sb = sbRef; if (!sb || !cur) return;
    var b = $('button[type=submit]', form); b.disabled = true;
    var r = await sb.from('profiles').update({
      full_name: $('#p-name').value.trim(), phone: $('#p-phone').value.trim(),
      institution: $('#p-inst').value.trim()
    }).eq('id', cur.id).select('full_name,email,phone,institution,level_of_study,account_status,created_at,departments(name,slug)');
    b.disabled = false;
    if (r.error) { NP.setStatus(form, 'Your details could not be saved: ' + (r.error.code === '23514' ? 'one of the values is not valid.' : 'please try again.'), 'error'); return; }
    if (!r.data || !r.data.length) { NP.setStatus(form, 'Your details could not be saved. Your account may be deactivated.', 'error'); return; }
    render(r.data[0]); NP.setStatus(form, 'Your details have been saved.', 'ok');
  };
  /* Real course figures for the dashboard (from the database; shows a neutral note if courses are not set up yet). */
  async function bookSummary(sb) {
    var note = $('#db-note');
    try {
      var b = await sb.from('books').select('id', { count: 'exact', head: true }).eq('kind', 'book'), a = await sb.from('book_access').select('id,books!inner(kind)', { count: 'exact', head: true }).eq('status', 'active').eq('books.kind', 'book');
      if (b.error || a.error) { note.textContent = 'Book information is not available yet.'; note.hidden = false; return; }
      t('db-available', b.count); t('db-access', a.count);
    } catch (e) { note.textContent = 'Book information could not be loaded.'; note.hidden = false; }
  }
  /* Latest payments (own rows only; the database returns nothing else). */
  async function paymentSummary(sb) {
    var note = $('#dp-note');
    try {
      var r = await sb.rpc('my_payments');
      if (r.error) { note.textContent = 'Payment history is not available yet.'; note.hidden = false; return; }
      var rows = (r.data || []).slice(0, 3); $('#dp-empty').hidden = rows.length > 0; $('#dp-table').hidden = rows.length === 0; NP.renderPayments($('#dp-body'), rows, false);
    } catch (e) { note.textContent = 'Payment history could not be loaded.'; note.hidden = false; }
  }
  async function courseSummary(sb) {
    var note = $('#dc-note');
    try {
      var c = await sb.from('courses').select('id', { count: 'exact', head: true });
      var e = await sb.from('course_enrollments').select('status,enrolled_at,courses(id,code,title)').order('enrolled_at', { ascending: false });
      if (c.error || e.error) { note.textContent = 'Course information is not available yet.'; note.hidden = false; return; }
      var rows = e.data || [], by = { pending: 0, active: 0, completed: 0, cancelled: 0 };
      rows.forEach(function (r) { by[r.status]++; });
      t('dc-available', c.count); t('dc-enrolled', by.pending + by.active + by.completed);
      t('dc-active', by.active); t('dc-completed', by.completed); t('dc-pending', by.pending);
      var list = $('#dc-list'); list.textContent = '';
      rows.filter(function (r) { return r.status !== 'cancelled' && r.courses; }).slice(0, 5).forEach(function (r) {
        var li = document.createElement('li'), a = document.createElement('a');
        a.href = 'course.html?id=' + encodeURIComponent(r.courses.id); a.textContent = r.courses.code + ' - ' + r.courses.title; li.appendChild(a);
        var s = document.createElement('span'); s.className = 'status-pill ' + r.status; s.style.marginLeft = '8px'; s.textContent = NP.ENROLL_STATUS[r.status]; li.appendChild(s); list.appendChild(li);
      });
      $('#dc-empty').hidden = list.children.length > 0;
    } catch (x) { note.textContent = 'Course information is not available yet.'; note.hidden = false; }
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var msg = $('#guard-msg'), box = $('#dash'), banner = $('[data-needs-config]');
    var prob = NP.configProblem(), sb = NP.client();
    if (prob || !sb) { msg.textContent = prob || 'Account services are unavailable.'; msg.className = 'note'; return; }
    sbRef = sb;
    try {
      var u = await NP.currentUser();
      if (!u) { location.replace('login.html?next=dashboard.html'); return; }
      cur = u;
      var q = await sb.from('profiles').select('full_name,email,phone,institution,level_of_study,account_status,created_at,departments(name,slug)').eq('id', u.id).maybeSingle();
      if (q.error) { msg.textContent = 'Your profile could not be loaded. Please refresh the page.'; return; }
      if (!q.data) {
        var a = await sb.rpc('is_admin');
        if (a.data === true) { location.replace('admin-dashboard.html'); return; }
        msg.textContent = 'No student profile was found for this account. Please contact the academy.'; return;
      }
      if (q.data.account_status !== 'active') { await sb.auth.signOut(); NP.flash('This account has been deactivated. Please contact the academy.', 'error'); location.replace('login.html'); return; }
      render(q.data); academicInit(sb, q.data.departments ? q.data.departments.slug : ''); msg.hidden = true; box.hidden = false; courseSummary(sb); bookSummary(sb); paymentSummary(sb);
      sb.auth.onAuthStateChange(function (ev) { if (ev === 'SIGNED_OUT') location.replace('login.html?loggedout=1'); });
    } catch (e) { msg.textContent = 'Something went wrong while loading your dashboard. Please refresh the page.'; }
  });
})();
