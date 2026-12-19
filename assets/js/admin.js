/* NursePoint Academy - Phase 2: admin dashboard foundation (student management).
   The page checks is_admin() for convenience only; the DATABASE enforces access (RLS + admin_set_student_status). */
(function () {
  'use strict';
  var H = window.NP_AUTH_HANDLERS = window.NP_AUTH_HANDLERS || {};
  var NP = window.NP, $ = NP.$, acat = null, sctx = null, sb = null, me = null, depts = [], page = 0, PAGE = 20, total = 0, selected = null, timer = null;
  function el(tag, text, cls) { var e = document.createElement(tag); if (text != null) e.textContent = text; if (cls) e.className = cls; return e; }
  function fmt(d) { try { return new Date(d).toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' }); } catch (e) { return ''; } }
  function pill(status) { return el('span', status === 'active' ? 'Active' : 'Deactivated', 'status-pill ' + status); }

  async function loadOverview() {
    var box = $('#ov-depts'); box.textContent = '';
    async function count(f) { var q = sb.from('profiles').select('id', { count: 'exact', head: true }); if (f) q = f(q); var r = await q; return r.error ? '?' : r.count; }
    $('#ov-total').textContent = await count();
    $('#ov-active').textContent = await count(function (q) { return q.eq('account_status', 'active'); });
    $('#ov-deact').textContent = await count(function (q) { return q.eq('account_status', 'deactivated'); });
    for (var i = 0; i < depts.length; i++) {
      var d = depts[i], n = await count(function (q) { return q.eq('department_id', d.id); });
      var tile = el('div', null, 'stat'); tile.appendChild(el('strong', n)); tile.appendChild(el('span', d.name + ' students')); box.appendChild(tile);
    }
  }
  /* Real course statistics from the database (admin_course_stats function). */
  async function loadCourseStats() {
    var r = await sb.rpc('admin_course_stats'), s = r.error ? null : r.data, box = $('#cs-depts'); box.textContent = '';
    [['total', 'cs-total'], ['published', 'cs-published'], ['unpublished', 'cs-unpub'], ['archived', 'cs-archived']].forEach(function (k) { $('#' + k[1]).textContent = s ? s[k[0]] : '?'; });
    ['total', 'pending', 'active', 'completed', 'cancelled'].forEach(function (k) { $('#ce-' + k).textContent = s ? s.enrollments[k] : '?'; });
    if (!s) { $('#cs-note').hidden = false; return; }
    s.by_department.forEach(function (d) { var tile = el('div', null, 'stat'); tile.appendChild(el('strong', d.courses)); tile.appendChild(el('span', d.name + ' courses')); box.appendChild(tile); });
    var tl = el('div', null, 'stat'); tl.appendChild(el('strong', s.all_departments)); tl.appendChild(el('span', 'All-department courses')); box.appendChild(tl);
  }
  async function loadBookStats() {
    var r = await sb.rpc('admin_book_stats'), s = r.error ? null : r.data;
    [['total', 'bk-total'], ['published', 'bk-published'], ['unpublished', 'bk-unpub'], ['featured', 'bk-featured']].forEach(function (k) { $('#' + k[1]).textContent = s ? s[k[0]] : '?'; });
    if (!s) $('#bk-note').hidden = false;
  }
  async function loadPaymentStats() {
    var r = await sb.rpc('admin_payment_stats'), s = r.error ? null : r.data;
    [['successful', 'pm-successful'], ['pending', 'pm-pending'], ['refund_requests_open', 'pm-open']].forEach(function (k) { $('#' + k[1]).textContent = s ? s[k[0]] : '?'; });
    $('#pm-collected').textContent = s ? NP.naira(s.collected_total) : '?'; if (!s) $('#pm-note').hidden = false;
  }
  /* Academic labels come from the admin catalogue (admin_programme_catalog). Missing placement is shown plainly, never guessed. */
  function acadText(s) {
    var out = { prog: 'Not set', level: 'Not set', sem: 'Not set' };
    if (s.programme_id && acat) {
      var p = acat.filter(function (x) { return x.id === s.programme_id; })[0];
      if (p) {
        out.prog = p.name + (p.verification_status === 'pending' ? ' (pending)' : '');
        var l = p.levels.filter(function (x) { return x.id === s.level_id; })[0];
        if (l) { out.level = l.name; var m = l.semesters.filter(function (x) { return x.id === s.semester_id; })[0]; if (m) out.sem = m.name; }
        else if (p.verification_status === 'pending') { out.level = 'Pending verification'; out.sem = 'Pending verification'; }
      }
    } else if (s.level_of_study) out.level = (NP.LEVELS[s.level_of_study] || s.level_of_study) + ' (earlier registration)';
    return out;
  }
  async function loadStudents() {
    var term = $('#s-search').value.replace(/[%,()*\\"'`]/g, '').trim(), dept = $('#s-dept').value, status = $('#s-status').value;
    var q = sb.from('profiles').select('id,full_name,email,phone,institution,level_of_study,programme_id,level_id,semester_id,account_status,created_at,departments(name,slug)', { count: 'exact' })
      .order('created_at', { ascending: false }).range(page * PAGE, page * PAGE + PAGE - 1);
    if (dept) q = q.eq('department_id', dept);
    if (status) q = q.eq('account_status', status);
    if (term) q = q.or('full_name.ilike.%' + term + '%,email.ilike.%' + term + '%');
    var r = await q, body = $('#stu-body'); body.textContent = '';
    if (r.error) { $('#stu-count').textContent = 'Could not load students.'; return; }
    total = r.count || 0;
    $('#stu-count').textContent = total + (total === 1 ? ' student' : ' students');
    $('#stu-empty').hidden = r.data.length > 0;
    r.data.forEach(function (s) {
      var tr = el('tr');
      [['Name', s.full_name], ['Email', s.email], ['Department', s.departments ? s.departments.name : ''], ['Programme', acadText(s).prog], ['Level', acadText(s).level]].forEach(function (c) {
        var td = el('td', c[1]); td.setAttribute('data-label', c[0]); tr.appendChild(td);
      });
      var ts = el('td'); ts.setAttribute('data-label', 'Status'); ts.appendChild(pill(s.account_status)); tr.appendChild(ts);
      var ta = el('td'); ta.setAttribute('data-label', ''); var b = el('button', 'View', 'btn btn-outline btn-sm'); b.type = 'button';
      b.setAttribute('aria-label', 'View ' + s.full_name); b.addEventListener('click', function () { showStudent(s); }); ta.appendChild(b); tr.appendChild(ta);
      body.appendChild(tr);
    });
    var pages = Math.max(1, Math.ceil(total / PAGE));
    $('#pg-info').textContent = 'Page ' + (page + 1) + ' of ' + pages;
    $('#pg-prev').disabled = page === 0; $('#pg-next').disabled = page + 1 >= pages;
  }
  function showStudent(s) {
    selected = s; var box = $('#stu-detail'); box.hidden = false;
    var set = function (id, v) { $('#' + id).textContent = v == null ? '' : v; };
    set('sd-name', s.full_name); set('sd-email', s.email); set('sd-phone', s.phone); set('sd-inst', s.institution);
    set('sd-dept', s.departments ? s.departments.name : ''); var at = acadText(s); set('sd-prog', at.prog); set('sd-alevel', at.level); set('sd-sem', at.sem); set('sd-level', s.level_of_study ? (NP.LEVELS[s.level_of_study] || s.level_of_study) : '-'); initPlacement(s); set('sd-since', fmt(s.created_at));
    var st = $('#sd-status'); st.textContent = s.account_status === 'active' ? 'Active' : 'Deactivated'; st.className = 'status-pill ' + s.account_status;
    var btn = $('#sd-toggle'); btn.textContent = s.account_status === 'active' ? 'Deactivate account' : 'Activate account';
    btn.className = 'btn btn-sm ' + (s.account_status === 'active' ? 'btn-navy' : 'btn-green'); $('#sd-msg').textContent = '';
    box.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
  }
  function initPlacement(s) {
    var form = $('#sd-acad'); if (!acat) { form.hidden = true; return; } form.hidden = false;
    var ds = $('#sa-dept'); ds.value = s.departments ? s.departments.slug : '';
    if (!sctx) {
      sctx = NP.academic.bind({ cat: acat.filter(function (p) { return p.status === 'published'; }).map(function (p) { return Object.assign({}, p, { department: p.department_slug }); }), dept: function () { return ds.value; }, prog: $('#sa-prog'), level: $('#sa-level'), sem: $('#sa-sem'), note: $('#sa-note'), optional: true });
      ds.addEventListener('change', function () { sctx.refresh(); });
    } else sctx.refresh();
    if (s.programme_id) {
      $('#sa-prog').value = s.programme_id; $('#sa-prog').dispatchEvent(new Event('change'));
      if (s.level_id) { $('#sa-level').value = s.level_id; $('#sa-level').dispatchEvent(new Event('change')); }
      if (s.semester_id) $('#sa-sem').value = s.semester_id;
    }
    NP.setStatus(form, '', 'ok');
  }
  H.adminacademic = async function (form) {
    if (!selected) return; var v = sctx.value(), dep = depts.filter(function (d) { return d.slug === $('#sa-dept').value; })[0];
    if (!dep) { NP.setStatus(form, 'Choose a department.', 'error'); return; }
    var b = $('button[type=submit]', form); b.disabled = true;
    var r = await sb.rpc('admin_set_student_academic', { p_student: selected.id, p_department: dep.id, p_programme: v.programme_id, p_level: v.level_id, p_semester: v.semester_id });
    b.disabled = false;
    if (r.error) { NP.setStatus(form, NP.academic.errorText(r.error), 'error'); return; }
    selected.department_id = dep.id; selected.departments = { name: dep.name, slug: dep.slug };
    selected.programme_id = v.programme_id; selected.level_id = v.level_id; selected.semester_id = v.semester_id;
    showStudent(selected); NP.setStatus($('#sd-acad'), 'Academic placement saved.', 'ok'); loadStudents();
  };
  async function toggle() {
    if (!selected) return;
    var next = selected.account_status === 'active' ? 'deactivated' : 'active';
    if (!window.confirm((next === 'deactivated' ? 'Deactivate ' : 'Activate ') + selected.full_name + '?')) return;
    var btn = $('#sd-toggle'); btn.disabled = true;
    var r = await sb.rpc('admin_set_student_status', { p_student_id: selected.id, p_status: next });
    btn.disabled = false;
    if (r.error) { $('#sd-msg').textContent = r.error.code === '42501' ? 'You are not authorised to do this.' : 'The change could not be saved. Please try again.'; $('#sd-msg').className = 'form-status show err'; return; }
    selected.account_status = r.data.account_status;
    $('#sd-msg').textContent = 'Account ' + (next === 'active' ? 'activated.' : 'deactivated. The student can no longer log in.'); $('#sd-msg').className = 'form-status show ok';
    showStudent(selected); $('#sd-msg').textContent = 'Account ' + (next === 'active' ? 'activated.' : 'deactivated. The student can no longer log in.'); $('#sd-msg').className = 'form-status show ok';
    loadStudents(); loadOverview();
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var msg = $('#guard-msg'), prob = NP.configProblem(); sb = NP.client();
    if (prob || !sb) { msg.textContent = prob || 'Account services are unavailable.'; return; }
    try {
      var u = await NP.currentUser();
      if (!u) { location.replace('admin-login.html'); return; }
      var a = await sb.rpc('is_admin');
      if (a.error || a.data !== true) { await sb.auth.signOut(); NP.flash('This account is not authorised to use the admin area.', 'error'); location.replace('admin-login.html'); return; }
      var m = await sb.from('admins').select('full_name,email,is_active,created_at').eq('id', u.id).maybeSingle();
      me = m.data;
      $('#ad-welcome').textContent = 'Welcome, ' + (me ? me.full_name : 'Administrator');
      if (me) { $('#ap-name').textContent = me.full_name; $('#ap-email').textContent = me.email; $('#ap-status').textContent = me.is_active ? 'Active' : 'Inactive'; $('#ap-since').textContent = fmt(me.created_at); }
      var dr = await sb.from('departments').select('id,name,slug,is_active').order('name');
      depts = dr.data || [];
      depts.forEach(function (d) { var o = el('option', d.name); o.value = d.id; $('#s-dept').appendChild(o); });
      try { var ac = await sb.rpc('admin_programme_catalog'); acat = ac.error ? null : ac.data; } catch (e) { acat = null; }
      msg.hidden = true; $('#admin').hidden = false;
      await loadOverview(); await loadCourseStats(); await loadBookStats(); await loadPaymentStats(); await loadStudents();
      $('#s-search').addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(function () { page = 0; loadStudents(); }, 300); });
      ['s-dept', 's-status'].forEach(function (id) { $('#' + id).addEventListener('change', function () { page = 0; loadStudents(); }); });
      $('#pg-prev').addEventListener('click', function () { if (page > 0) { page--; loadStudents(); } });
      $('#pg-next').addEventListener('click', function () { page++; loadStudents(); });
      $('#sd-toggle').addEventListener('click', toggle);
      $('#sd-close').addEventListener('click', function () { $('#stu-detail').hidden = true; selected = null; });
      sb.auth.onAuthStateChange(function (ev) { if (ev === 'SIGNED_OUT') location.replace('admin-login.html'); });
    } catch (e) { msg.textContent = 'Something went wrong while loading the admin dashboard. Please refresh the page.'; }
  });
})();
