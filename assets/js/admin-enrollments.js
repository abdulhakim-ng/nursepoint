/* NursePoint Academy - Phase 3: admin Course Enrollment Management (convenience UI; the database enforces access). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, page = 0, PAGE = 20, total = 0, timer = null;
  var ACTIONS = { pending: [['active', 'Approve', 'btn-green'], ['cancelled', 'Cancel', 'btn-outline']], active: [['completed', 'Mark completed', 'btn-navy'], ['cancelled', 'Deactivate', 'btn-outline']],
    completed: [['active', 'Re-activate', 'btn-green']], cancelled: [['active', 'Re-activate', 'btn-green']] };
  function note(t, kind) { var s = $('#en-msg'); s.textContent = t; s.className = 'form-status show' + (kind === 'ok' ? ' ok' : ' err'); }
  async function loadStats() {
    var r = await sb.rpc('admin_course_stats'), e = r.data && r.data.enrollments;
    ['total', 'pending', 'active', 'completed', 'cancelled'].forEach(function (k) { $('#es-' + k).textContent = e ? e[k] : '?'; });
  }
  async function load() {
    var term = $('#en-search').value.replace(/[%,()*\\"'`]/g, '').trim(), course = $('#en-course').value, st = $('#en-status').value, ids = null;
    if (term) {
      var pr = await sb.from('profiles').select('id').or('full_name.ilike.%' + term + '%,email.ilike.%' + term + '%').limit(100);
      ids = (pr.data || []).map(function (p) { return p.id; });
    }
    var body = $('#en-body'); body.textContent = '';
    if (ids && !ids.length) { $('#en-count').textContent = '0 enrollments'; $('#en-empty').hidden = false; total = 0; pager(); return; }
    var q = sb.from('course_enrollments').select('id,status,enrolled_at,course_id,student_id,courses(code,title),profiles(full_name,email,departments(name))', { count: 'exact' })
      .order('enrolled_at', { ascending: false }).range(page * PAGE, page * PAGE + PAGE - 1);
    if (course) q = q.eq('course_id', course); if (st) q = q.eq('status', st); if (ids) q = q.in('student_id', ids);
    var r = await q;
    if (r.error) { $('#en-count').textContent = 'Could not load enrollments.'; return; }
    total = r.count || 0; $('#en-count').textContent = total + (total === 1 ? ' enrollment' : ' enrollments'); $('#en-empty').hidden = r.data.length > 0;
    r.data.forEach(function (e) {
      var tr = el('tr'), p = e.profiles || {}, c = e.courses || {};
      [['Student', p.full_name || ''], ['Email', p.email || ''], ['Department', p.departments ? p.departments.name : ''], ['Course', (c.code || '') + ' - ' + (c.title || '')]].forEach(function (x) { var td = el('td', x[1]); td.setAttribute('data-label', x[0]); tr.appendChild(td); });
      var ts = el('td'); ts.setAttribute('data-label', 'Status'); ts.appendChild(NP.pill(NP.ENROLL_STATUS[e.status], e.status)); tr.appendChild(ts);
      var td = el('td', NP.fmtDate(e.enrolled_at)); td.setAttribute('data-label', 'Enrolled'); tr.appendChild(td);
      var ta = el('td'); ta.setAttribute('data-label', ''); var box = el('div', null, 'row-actions');
      (ACTIONS[e.status] || []).forEach(function (a) {
        var b = el('button', a[1], 'btn btn-sm ' + a[2]); b.type = 'button'; b.setAttribute('aria-label', a[1] + ' ' + (p.full_name || 'student') + ' in ' + (c.code || 'course'));
        b.addEventListener('click', function () { change(e, a[0], b); }); box.appendChild(b);
      });
      ta.appendChild(box); tr.appendChild(ta); body.appendChild(tr);
    });
    pager();
  }
  function pager() { var pages = Math.max(1, Math.ceil(total / PAGE)); $('#pg-info').textContent = 'Page ' + (page + 1) + ' of ' + pages; $('#pg-prev').disabled = page === 0; $('#pg-next').disabled = page + 1 >= pages; }
  async function change(e, status, btn) {
    btn.disabled = true;
    var r = await sb.rpc('admin_set_enrollment_status', { p_enrollment_id: e.id, p_status: status });
    btn.disabled = false;
    if (r.error) { note('The change could not be saved. ' + NP.courseError(r.error), 'err'); return; }
    note('Enrollment is now ' + NP.ENROLL_STATUS[status].toLowerCase() + '.', 'ok'); load(); loadStats();
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg');
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb;
      var cr = await sb.from('courses').select('id,code,title').order('code');
      (cr.data || []).forEach(function (c) { var o = el('option', c.code + ' - ' + c.title); o.value = c.id; $('#en-course').appendChild(o); });
      m.hidden = true; $('#admin-enr').hidden = false;
      await loadStats(); await load();
      $('#en-search').addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(function () { page = 0; load(); }, 300); });
      ['en-course', 'en-status'].forEach(function (id) { $('#' + id).addEventListener('change', function () { page = 0; load(); }); });
      $('#pg-prev').addEventListener('click', function () { if (page > 0) { page--; load(); } });
      $('#pg-next').addEventListener('click', function () { page++; load(); });
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
