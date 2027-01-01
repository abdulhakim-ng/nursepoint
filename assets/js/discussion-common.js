/* NursePoint Academy - Academic Discussion (Stage 1): shared helpers. All student text is inserted with textContent, never innerHTML. */
(function () {
  'use strict';
  var NP = window.NP = window.NP || {};
  var MSG = {
    rate_limited: 'You are posting too fast. Please wait a few minutes and try again.',
    duplicate_submission: 'You already posted a discussion with this title in this category today.',
    discussion_closed: 'This discussion is closed and cannot receive new replies.',
    discussion_not_found: 'This discussion is no longer available.',
    category_not_found: 'That category is not available.',
    reply_not_found: 'That reply is no longer available.',
    not_editable: 'This discussion can no longer be edited because it already has replies.',
    not_deletable: 'This discussion cannot be deleted because it already has replies.',
    delete_window_passed: 'A reply can only be deleted within 15 minutes of posting.',
    invalid_input: 'Please check the title and text lengths and try again.',
    admin_cannot_participate: 'Administrators cannot participate in student discussions.'
  };
  NP.dcError = function (err) {
    if (!err) return '';
    var m = String(err.message || '');
    for (var k in MSG) if (m.indexOf(k) > -1) return MSG[k];
    if (err.code === '42501') return 'You are not allowed to do that.';
    if (err.code === '22023') return MSG.invalid_input;
    return 'Something went wrong. Please try again.';
  };
  NP.dcEl = function (tag, text, cls) { var e = document.createElement(tag); if (text != null) e.textContent = text; if (cls) e.className = cls; return e; };
  NP.dcAgo = function (iso) {
    var s = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000);
    if (s < 60) return 'just now'; if (s < 3600) return Math.floor(s / 60) + ' min ago'; if (s < 86400) return Math.floor(s / 3600) + ' h ago';
    if (s < 604800) return Math.floor(s / 86400) + ' d ago';
    return new Date(iso).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' });
  };
})();
