/* NursePoint Academy - Stage 3: admin "Certificate Records": public verification checks and the full certificate audit history (read-only). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null;
  var ACT = { issued: 'Issued', revoked: 'Revoked', reissued: 'Reissued', certificate_settings: 'Certificate settings changed', hof_settings: 'Hall of Fame settings changed', hof_profile: 'Hall of Fame display name changed' };
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#admin-cr')) return;
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb; m.hidden = true; $('#admin-cr').hidden = false;
      var v = await sb.rpc('admin_verification_records', { p_limit: 200 }), a = await sb.rpc('admin_certificate_audit', { p_limit: 200 });
      if (!v.error) {
        $('#cr-checks').textContent = v.data.totals.checks; $('#cr-valid').textContent = v.data.totals.valid; $('#cr-revoked').textContent = v.data.totals.revoked;
        var body = $('#cr-vbody'); (v.data.recent || []).forEach(function (x) { var tr = el('tr'); NP.cell(tr, 'When', NP.fmtDate(x.at)); NP.cell(tr, 'Result', x.outcome === 'valid' ? 'Valid' : 'Revoked'); NP.cell(tr, 'Certificate No.', x.certificate_no); NP.cell(tr, 'Student', x.student_name); NP.cell(tr, 'Examination', x.exam_title); body.appendChild(tr); });
        $('#cr-vempty').hidden = (v.data.recent || []).length > 0;
      }
      if (!a.error) {
        var ab = $('#cr-abody'); (a.data || []).forEach(function (x) { var tr = el('tr'); NP.cell(tr, 'When', NP.fmtDate(x.at)); NP.cell(tr, 'Action', ACT[x.action] || x.action); NP.cell(tr, 'By', x.admin || '-'); NP.cell(tr, 'Certificate No.', x.certificate_no || '-'); NP.cell(tr, 'Student', x.student_name || '-'); NP.cell(tr, 'Examination', x.exam_title || '-');
          NP.cell(tr, 'Details', x.detail && x.detail.reason ? x.detail.reason : x.detail && Object.keys(x.detail).length ? Object.keys(x.detail).map(function (k) { return k + ': ' + x.detail[k]; }).join(', ') : ''); ab.appendChild(tr); });
        $('#cr-aempty').hidden = (a.data || []).length > 0;
      }
    } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
