/* NursePoint Academy - Phase 3: student "My Courses". The database (RLS) decides which courses a student may see
   and the enroll_in_course() function decides who may enroll; this page only displays and asks. */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, me = null, courses = [], enr = {}, tab = 'available';
  var COLS = 'id,code,title,description,level,duration_weeks,cover_image_path,applies_to_all,department_id,enrollment_enabled,requires_approval,departments(name,slug)';
  function note(t, kind) { var s = $('#mc-msg'); s.textContent = t; s.className = 'form-status show' + (kind === 'ok' ? ' ok' : ' err'); }
  async function loadAll() {
    var cr = await sb.from('courses').select(COLS).order('title').range(0, 499);
    if (cr.error) { $('#mc-count').textContent = 'Courses could not be loaded. If this keeps happening, please contact the academy.'; return; }
    courses = cr.data || [];
    var er = await sb.from('course_enrollments').select('id,course_id,status,enrolled_at'); enr = {};
    (er.data || []).forEach(function (e) { enr[e.course_id] = e; });
    render();
  }
  function visible() {
    var term = $('#mc-search').value.trim().toLowerCase(), f = $('#mc-dept').value;
    return courses.filter(function (c) {
      var e = enr[c.id];
      if (tab === 'mine' && !(e && e.status !== 'cancelled')) return false;
      if (f === 'dept' && c.applies_to_all) return false;
      if (f === 'all' && !c.applies_to_all) return false;
      return !term || c.title.toLowerCase().indexOf(term) > -1 || c.code.toLowerCase().indexOf(term) > -1;
    });
  }
  function card(c) {
    var e = enr[c.id], a = el('article', null, 'course-card'); a.appendChild(NP.coverBox(c));
    var b = el('div', null, 'cc-body'); b.appendChild(el('span', c.code, 'cc-code')); b.appendChild(el('h3', c.title));
    var meta = el('div', null, 'cc-meta'); [NP.deptLabel(c), NP.COURSE_LEVELS[c.level] || c.level, NP.durationText(c.duration_weeks)].forEach(function (t) { if (t) meta.appendChild(el('span', t)); }); b.appendChild(meta);
    if (c.description) b.appendChild(el('p', c.description.length > 140 ? c.description.slice(0, 140).trim() + '…' : c.description, 'cc-desc'));
    var act = el('div', null, 'cc-actions');
    if (e) act.appendChild(NP.pill(NP.ENROLL_STATUS[e.status], e.status));
    var d = el('a', 'View details', 'btn btn-outline btn-sm'); d.href = 'course.html?id=' + encodeURIComponent(c.id); act.appendChild(d);
    if ((!e || e.status === 'cancelled') && c.enrollment_enabled) {
      var bt = el('button', e ? 'Enroll again' : (c.requires_approval ? 'Request enrollment' : 'Enroll'), 'btn btn-green btn-sm'); bt.type = 'button'; bt.setAttribute('aria-label', bt.textContent + ': ' + c.title);
      bt.addEventListener('click', function () { enroll(c, bt); }); act.appendChild(bt);
    } else if (!e && !c.enrollment_enabled) act.appendChild(el('span', 'Enrollment closed', 'book-meta'));
    b.appendChild(act); a.appendChild(b); return a;
  }
  function render() {
    var list = visible(), g = $('#mc-grid'); g.textContent = '';
    list.forEach(function (c) { g.appendChild(card(c)); });
    $('#mc-empty').hidden = list.length > 0;
    $('#mc-empty p').textContent = tab === 'mine' ? 'You are not enrolled in any course yet. Open "Available courses" to enroll.' : (courses.length ? 'No courses match your search.' : 'No courses have been published for your department yet.');
    $('#mc-count').textContent = list.length + (list.length === 1 ? ' course' : ' courses');
  }
  async function enroll(c, btn) {
    btn.disabled = true; var r = await sb.rpc('enroll_in_course', { p_course_id: c.id }); btn.disabled = false;
    if (r.error) { note(NP.courseError(r.error), 'err'); if (/already_enrolled|course_not_available/.test(r.error.message || '')) loadAll(); return; }
    enr[c.id] = r.data; note(r.data.status === 'pending' ? 'Your request was sent. An administrator will approve it.' : 'You are enrolled in ' + c.title + '.', 'ok'); render();
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg');
    try {
      var g = await NP.studentGuard(m, 'my-courses.html'); if (!g) return; sb = g.sb; me = g.profile;
      $('#mc-dept option[value=dept]').textContent = 'My department (' + (me.departments ? me.departments.name : '') + ')';
      m.hidden = true; $('#mc').hidden = false; await loadAll();
      $('#mc-search').addEventListener('input', render); $('#mc-dept').addEventListener('change', render);
      ['available', 'mine'].forEach(function (t) { $('#tab-' + t).addEventListener('click', function () { tab = t; ['available', 'mine'].forEach(function (x) { $('#tab-' + x).setAttribute('aria-selected', x === t); }); render(); }); });
    } catch (e) { m.textContent = 'Something went wrong while loading your courses. Please refresh the page.'; }
  });
})();
