/* NursePoint Academy - Stage 3: shared messages for certificates and the Hall of Fame. Display only: the database decides everything. */
(function () {
  'use strict';
  var NP = window.NP = window.NP || {};
  var MSG = { certificates_disabled: 'Certificates are not switched on for this examination.', results_not_released: 'The results of this examination have not been released yet.',
    not_completed: 'This student has not completed the examination.', not_passed: 'This student did not pass, so a pass certificate cannot be issued.',
    below_minimum: 'The score is below the minimum set for the certificate.', student_inactive: 'This student account is deactivated.',
    already_issued_use_reissue: 'A certificate was already issued to this student. Use "Reissue" to replace it.', certificate_not_found: 'Certificate not found.',
    already_revoked: 'This certificate is already revoked.', reason_required: 'Please write a reason (at least 5 characters).', hall_of_fame_not_enabled: 'Switch the Hall of Fame on for this examination before publishing it.',
    exam_not_published: 'Only published examinations can be shown in the Hall of Fame.', invalid_display_name: 'The display name must be 2-60 characters and must not contain an e-mail address or phone number.',
    invalid_input: 'One of the values is not valid.', student_not_found: 'Student not found.', exam_not_found: 'Examination not found.' };
  NP.certError = function (err) {
    if (!err) return ''; var m = String(err.message || '');
    for (var k in MSG) if (m.indexOf(k) > -1) return MSG[k];
    if (err.code === '42501') return 'You are not allowed to do that.';
    if (err.code === '23514' || err.code === '22023') return 'One of the values is not valid.';
    return 'Something went wrong. Please try again.';
  };
  NP.fmtDay = function (s) { try { return new Date(s).toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' }); } catch (e) { return s || ''; } };
  NP.cell = function (tr, label, text) { var td = NP.el('td', text); td.setAttribute('data-label', label); tr.appendChild(td); return td; };
  NP.chip = function (text, cls) { return NP.el('span', text, 'chip ' + (cls || '')); };
})();
