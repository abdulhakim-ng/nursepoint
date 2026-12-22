/* NursePoint Academy - Stage 3: admin certificate management (settings per exam, issue, revoke, reissue, preview).
   Convenience UI only: eligibility, duplicates and every permission are enforced by the database (migration 0019). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, overview = [];
  function msg(t, ok) { var s = $('#ac-msg'); s.textContent = t; s.className = 'form-status show ' + (ok ? 'ok' : 'err'); s.hidden = !t; }
  async function saveSettings(x, en, min) {
    var v = min.value.trim(), n = v === '' ? null : Number(v);
    if (v !== '' && (!/^\d+$/.test(v) || n < 1 || n > 100)) { msg('The minimum score must be a whole number from 1 to 100, or blank to use the pass mark.', false); return; }
    var r = await sb.rpc('admin_set_exam_certificate', { p_exam: x.exam_id, p_enabled: en.checked, p_min_percentage: n }); if (r.error) { msg(NP.certError(r.error), false); return; }
    msg('Certificate settings saved for "' + x.title + '".', true); load();
  }
  async function issue(x) {
    if (!confirm('Issue certificates to all ' + x.awaiting + ' eligible student(s) of "' + x.title + '"? Each student gets one certificate.')) return;
    var r = await sb.rpc('admin_issue_certificates', { p_exam: x.exam_id }); if (r.error) { msg(NP.certError(r.error), false); return; }
    msg(r.data.issued + ' certificate(s) issued. ' + r.data.skipped + ' skipped (not eligible or already issued).', true); load();
  }
  function examRow(x) {
    var tr = el('tr'); NP.cell(tr, 'Examination', x.title);
    NP.cell(tr, 'Results', x.released ? 'Released' : 'Not released');
    var td = NP.cell(tr, 'Certificates', ''); var lab = el('label', null, 'inline-check'), en = el('input'); en.type = 'checkbox'; en.checked = x.certificate_enabled; en.setAttribute('aria-label', 'Certificates enabled for ' + x.title); lab.appendChild(en); lab.appendChild(document.createTextNode(' On')); td.appendChild(lab);
    var td2 = NP.cell(tr, 'Minimum %', ''), min = el('input'); min.type = 'text'; min.inputMode = 'numeric'; min.size = 4; min.placeholder = 'Pass mark (' + x.pass_mark + ')'; min.value = x.certificate_min_percentage == null ? '' : x.certificate_min_percentage; min.setAttribute('aria-label', 'Minimum percentage for ' + x.title); td2.appendChild(min);
    NP.cell(tr, 'Completed', String(x.completed)); NP.cell(tr, 'Eligible', String(x.eligible)); NP.cell(tr, 'Awaiting', String(x.awaiting)); NP.cell(tr, 'Issued / revoked', x.issued_valid + ' / ' + x.revoked);
    var ta = NP.cell(tr, 'Actions', ''), sv = el('button', 'Save', 'btn btn-navy btn-sm'); sv.type = 'button'; sv.addEventListener('click', function () { saveSettings(x, en, min); }); ta.appendChild(sv);
    var is = el('button', 'Issue (' + x.awaiting + ')', 'btn btn-green btn-sm'); is.type = 'button'; is.disabled = !(x.certificate_enabled && x.awaiting > 0); is.addEventListener('click', function () { issue(x); }); ta.appendChild(is);
    var vw = el('button', 'View list', 'btn btn-outline btn-sm'); vw.type = 'button'; vw.addEventListener('click', function () { $('#ac-exam').value = x.exam_id; loadList(); $('#ac-list').scrollIntoView({ behavior: 'smooth' }); }); ta.appendChild(vw);
    return tr;
  }
  async function load() {
    var r = await sb.rpc('admin_certificate_overview'); if (r.error) { msg(NP.certError(r.error), false); return; } overview = r.data || [];
    var body = $('#ac-body'); body.textContent = ''; overview.forEach(function (x) { body.appendChild(examRow(x)); }); $('#ac-empty').hidden = overview.length > 0;
    var s = $('#ac-exam'), cur = s.value; s.textContent = ''; var o = el('option', 'All examinations'); o.value = ''; s.appendChild(o); overview.forEach(function (x) { var op = el('option', x.title); op.value = x.exam_id; s.appendChild(op); }); s.value = cur;
    loadList();
  }
  async function preview(id) {
    var r = await sb.rpc('admin_get_certificate', { p_id: id }); if (r.error) { msg(NP.certError(r.error), false); return; }
    var cv = await NP.certCanvas(r.data), box = $('#ac-preview'); box.textContent = ''; var img = new Image(); img.alt = 'Certificate preview'; img.src = cv.toDataURL('image/jpeg', 0.85); box.appendChild(img);
    $('#ac-prev-wrap').hidden = false; $('#ac-pdf').onclick = async function () { var b = await NP.certPdf(cv, 'Certificate ' + r.data.certificate_no); NP.downloadBlob(b, NP.certFileName(r.data)); }; $('#ac-print').onclick = function () { NP.printCert(cv); };
    $('#ac-prev-wrap').scrollIntoView({ behavior: 'smooth' });
  }
  async function act(kind, c) {
    var why = prompt(kind === 'revoke' ? 'Reason for revoking the certificate of ' + c.student_name + ' (at least 5 characters):' : 'Reason for reissuing the certificate of ' + c.student_name + ' (at least 5 characters):'); if (why == null) return;
    var r = await sb.rpc(kind === 'revoke' ? 'admin_revoke_certificate' : 'admin_reissue_certificate', { p_id: c.id, p_reason: why }); if (r.error) { msg(NP.certError(r.error), false); return; }
    msg(kind === 'revoke' ? 'Certificate revoked.' : 'Certificate reissued with a new number and QR code.', true); load();
  }
  async function loadList() {
    var r = await sb.rpc('admin_certificates', { p_exam: $('#ac-exam').value || null, p_status: $('#ac-status').value || null, p_search: $('#ac-search').value.trim() || null, p_limit: 200, p_offset: 0 });
    var body = $('#ac-lbody'); body.textContent = ''; if (r.error) { $('#ac-count').textContent = 'Could not load certificates.'; return; }
    var rows = r.data || []; $('#ac-count').textContent = rows.length + (rows.length === 1 ? ' certificate' : ' certificates'); $('#ac-lempty').hidden = rows.length > 0;
    rows.forEach(function (c) {
      var tr = el('tr'); NP.cell(tr, 'Student', c.student_name + (c.email ? ' (' + c.email + ')' : '')); NP.cell(tr, 'Certificate No.', c.certificate_no + (c.version > 1 ? ' (v' + c.version + ')' : '')); NP.cell(tr, 'Examination', c.exam_title);
      NP.cell(tr, 'Score', c.percentage + '%'); NP.cell(tr, 'Issued', NP.fmtDate(c.issued_at) + (c.issued_by ? ' by ' + c.issued_by : ''));
      var st = NP.cell(tr, 'Status', ''); st.appendChild(NP.chip(c.status === 'valid' ? 'Valid' : 'Revoked', c.status === 'valid' ? 'chip-ok' : 'chip-bad'));
      if (c.status === 'valid' && c.still_eligible === false) st.appendChild(NP.chip('Result changed', 'chip-warn'));
      if (c.status === 'revoked') st.appendChild(el('small', ' ' + NP.fmtDate(c.revoked_at) + (c.revoked_by ? ' by ' + c.revoked_by : '') + ': ' + c.revoke_reason, 'hint'));
      var ta = NP.cell(tr, 'Actions', ''); [['Preview', function () { preview(c.id); }, 'btn btn-outline btn-sm'], ['Reissue', function () { act('reissue', c); }, 'btn btn-navy btn-sm']].concat(c.status === 'valid' ? [['Revoke', function () { act('revoke', c); }, 'btn btn-danger btn-sm']] : []).forEach(function (a) { var b = el('button', a[0], a[2]); b.type = 'button'; b.addEventListener('click', a[1]); ta.appendChild(b); });
      body.appendChild(tr);
    });
  }
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg'); if (!$('#admin-ac')) return;
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb; m.hidden = true; $('#admin-ac').hidden = false;
      ['#ac-exam', '#ac-status'].forEach(function (s) { $(s).addEventListener('change', loadList); }); $('#ac-search').addEventListener('input', function () { clearTimeout(window.__acT); window.__acT = setTimeout(loadList, 300); });
      load();
    } catch (e) { m.hidden = false; m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
