/* NursePoint Academy - Stage 2: shared helpers for scheduled examinations and results. Display only: the database decides everything. */
(function () {
  'use strict';
  var NP = window.NP;
  var MSG = { exam_not_started: 'This examination has not started yet.', exam_closed: 'This examination is closed. The start window has ended.', attempts_exhausted: 'You have used all the attempts allowed for this examination.',
    exam_not_available: 'This examination is not available to you.', no_questions: 'No questions are available for this examination yet. Please contact your administrator.',
    not_enough_questions: 'There are not enough published exam questions for one of the courses. Add more exam questions or lower the number of questions.',
    exam_needs_courses: 'Choose at least one course and the number of questions for each.', invalid_course_row: 'Each course needs a number of questions of at least 1.', duplicate_course: 'A course was added twice.',
    exam_has_attempts: 'Students have already attempted this examination, so this is not allowed.', unknown_student_email: 'One of the student e-mail addresses is not registered.',
    reason_required: 'Please write a reason (at least 5 characters).', score_out_of_range: 'The score must be between 0 and the total marks.', exam_still_running: 'The examination can still be sat, so results cannot be released yet.',
    results_not_released: 'Results are not released yet.', review_not_enabled: 'Answer review is not enabled for this examination.', exam_cancelled: 'This examination was cancelled.',
    exam_already_ended: 'The examination (and its late window) has already ended.', exam_not_published: 'The examination is not published.', result_not_found: 'This student has no result for this examination.',
    ex_release: 'The result release time must be after the end of the examination and its late-start window.', ex_times: 'The closing time must be after the start time.',
    ex_pass: 'The pass mark must be between 1 and 100 percent.', ex_duration: 'The duration must be between 1 and 600 minutes.', ex_attempts: 'Attempts must be between 1 and 10.', ex_late_hours: 'The late window must be between 1 and 168 hours.',
    ex_title_len: 'The title needs at least 3 characters.', invalid_extra: 'Extra attempts must be between 1 and 10.', question_in_use: 'Students have already attempted this question, so it cannot be deleted. Archive it instead.' };
  NP.examError = function (err) {
    if (!err) return '';
    var m = String(err.message || '');
    for (var k in MSG) if (m.indexOf(k) > -1) return MSG[k];
    if (err.code === '42501') return 'You are not allowed to do that.';
    if (err.code === '23514' || err.code === '22023') return 'One of the values is not valid.';
    return 'Something went wrong. Please try again.';
  };
  NP.fmtDT = function (s) { try { return new Date(s).toLocaleString('en-GB', { dateStyle: 'full', timeStyle: 'short' }); } catch (e) { return s || ''; } };
  NP.fmtDur = function (ms) {
    if (ms < 0) ms = 0; var s = Math.floor(ms / 1000), d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60), x = s % 60;
    return (d ? d + 'd ' : '') + (d || h ? h + 'h ' : '') + m + 'm' + (!d && !h ? ' ' + x + 's' : '');
  };
  NP.toLocalInput = function (iso) { if (!iso) return ''; var d = new Date(iso), p = function (n) { return (n < 10 ? '0' : '') + n; }; return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()) + 'T' + p(d.getHours()) + ':' + p(d.getMinutes()); };
  NP.fromLocalInput = function (v) { if (!v) return null; var d = new Date(v); return isNaN(d.getTime()) ? null : d.toISOString(); };
  NP.EXSTATUS = { draft: 'Draft - hidden from students', published: 'Published', cancelled: 'Cancelled' };
})();
