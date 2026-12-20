/* NursePoint Academy - Stage 1: shared helpers for CBT practice and the question bank. Display only: the database decides everything. */
(function () {
  'use strict';
  var NP = window.NP;
  var MSG = { attempt_limit_reached: 'You have reached the maximum number of practice attempts for this course.', practice_disabled: 'Practice is currently switched off for this course.',
    no_questions: 'There are no questions available for that selection. Try another difficulty or topic.', course_not_available: 'This course is not available to you.',
    attempt_not_found: 'This attempt was not found.', exactly_one_correct: 'Choose exactly one correct answer.', options_2_to_6: 'A multiple choice question needs 2 to 6 answer options.',
    true_false_needs_two_options: 'A true/false question has exactly two options.', empty_option: 'An answer option cannot be empty.', publish_needs_course: 'Choose a course before publishing.',
    question_not_ready: 'A question needs a course, at least two options and exactly one correct answer before it can be published.', question_in_use: 'Students have already attempted this question, so it cannot be deleted. Archive it instead.',
    programme_department_mismatch: 'The programme does not belong to the course department.', level_programme_mismatch: 'The level does not belong to that programme.', semester_level_mismatch: 'The semester does not belong to that level.' };
  NP.cbtError = function (err) {
    if (!err) return '';
    var m = String(err.message || '');
    for (var k in MSG) if (m.indexOf(k) > -1) return MSG[k];
    if (err.code === '42501') return 'You are not allowed to do that.';
    if (err.code === '23514' || err.code === '22023') return 'One of the values is not valid. ' + (/text|q_text/.test(m) ? 'The question needs at least 5 characters.' : '');
    return 'Something went wrong. Please try again.';
  };
  NP.DIFFICULTY = { easy: 'Easy', medium: 'Medium', hard: 'Hard' };
  NP.QSTATUS = { draft: 'Unpublished (draft)', published: 'Published', archived: 'Archived' };
  NP.fmtDate = function (s) { try { return new Date(s).toLocaleString('en-GB', { dateStyle: 'medium', timeStyle: 'short' }); } catch (e) { return s || ''; } };
})();
