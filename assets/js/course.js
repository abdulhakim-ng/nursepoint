/* NursePoint Academy - Phase 3: course details page (student). Access is decided by the database (RLS). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, course = null, enr = null;
  var COLS = 'id,code,title,description,level,duration_weeks,cover_image_path,learning_objectives,applies_to_all,enrollment_enabled,requires_approval,published_at,updated_at,departments(name,slug)';
  function note(t, kind) { var s = $('#cd-msg'); s.textContent = t; s.className = 'form-status show' + (kind === 'ok' ? ' ok' : ' err'); }
  function render() {
    var c = course; $('#cd-title').textContent = c.title; $('#cd-code').textContent = c.code; $('#cd-dept').textContent = NP.deptLabel(c);
    $('#cd-level').textContent = NP.COURSE_LEVELS[c.level] || c.level; $('#cd-duration').textContent = NP.durationText(c.duration_weeks);
    var d = $('#cd-desc'); d.textContent = ''; (c.description || 'No description has been added yet.').split(/\n+/).forEach(function (p) { if (p.trim()) d.appendChild(el('p', p.trim())); });
    var o = $('#cd-obj'); o.textContent = ''; (c.learning_objectives || []).forEach(function (t) { o.appendChild(el('li', t)); });
    $('#cd-obj-wrap').hidden = !(c.learning_objectives && c.learning_objectives.length);
    var cv = $('#cd-cover'); cv.textContent = ''; cv.appendChild(NP.coverBox(c, 'course-cover'));
    var st = $('#cd-status'); st.textContent = ''; var act = $('#cd-actions'); act.textContent = '';
    if (enr) st.appendChild(NP.pill(NP.ENROLL_STATUS[enr.status], enr.status)); else st.appendChild(el('span', 'Not enrolled', 'book-meta'));
    if (!enr || enr.status === 'cancelled') {
      if (c.enrollment_enabled) { var b = el('button', enr ? 'Enroll again' : (c.requires_approval ? 'Request enrollment' : 'Enroll in this course'), 'btn btn-green'); b.type = 'button'; b.id = 'btn-enroll'; b.addEventListener('click', enroll); act.appendChild(b); }
      else act.appendChild(el('p', 'Enrollment for this course is closed.', 'book-meta'));
    } else if (enr.status === 'pending' || enr.status === 'active') {
      var x = el('button', 'Cancel my enrollment', 'btn btn-outline'); x.type = 'button'; x.id = 'btn-cancel'; x.addEventListener('click', cancel); act.appendChild(x);
    } else act.appendChild(el('p', 'You completed this course.', 'book-meta'));
    document.title = c.title + ' | NursePoint Academy';
  }
  async function enroll() {
    var b = $('#btn-enroll'); b.disabled = true; var r = await sb.rpc('enroll_in_course', { p_course_id: course.id }); b.disabled = false;
    if (r.error) { note(NP.courseError(r.error), 'err'); return; }
    enr = r.data; note(enr.status === 'pending' ? 'Your request was sent. An administrator will approve it.' : 'You are enrolled in this course.', 'ok'); render();
  }
  async function cancel() {
    if (!window.confirm('Cancel your enrollment in ' + course.title + '?')) return;
    var b = $('#btn-cancel'); b.disabled = true; var r = await sb.rpc('cancel_my_enrollment', { p_course_id: course.id }); b.disabled = false;
    if (r.error) { note(NP.courseError(r.error), 'err'); return; }
    enr = r.data; note('Your enrollment was cancelled.', 'ok'); render();
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'), id = new URLSearchParams(location.search).get('id') || '';
    try {
      var g = await NP.studentGuard(m, null); if (!g) return; sb = g.sb;
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) { m.textContent = 'This course link is not valid.'; return; }
      var r = await sb.from('courses').select(COLS).eq('id', id).maybeSingle();
      if (r.error) { m.textContent = 'The course could not be loaded. Please try again.'; return; }
      if (!r.data) { m.textContent = 'This course is not available. It may have been unpublished, or it may belong to another department.'; return; }
      course = r.data;
      var e = await sb.from('course_enrollments').select('id,status,enrolled_at').eq('course_id', id).maybeSingle(); enr = e.data || null;
      m.hidden = true; $('#cd').hidden = false; render();
    } catch (e) { m.textContent = 'Something went wrong while loading the course. Please refresh the page.'; }
  });
})();
