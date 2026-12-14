/* NursePoint Academy - Phase 2: student dashboard (real data from Supabase, protected by login + RLS). */
(function () {
  'use strict';
  var H = window.NP_AUTH_HANDLERS = window.NP_AUTH_HANDLERS || {};
  var NP = window.NP, $ = NP.$;
  var cur = null, sbRef = null;
  function fmt(d) { try { return new Date(d).toLocaleDateString(undefined, { year: 'numeric', month: 'long', day: 'numeric' }); } catch (e) { return ''; } }
  function t(id, v) { var e = document.getElementById(id); if (e) e.textContent = v == null ? '' : v; }
  function render(p) {
    t('d-welcome', 'Welcome, ' + p.full_name.split(' ')[0]);
    t('d-name', p.full_name); t('d-email', p.email); t('d-phone', p.phone); t('d-inst', p.institution);
    t('d-dept', p.departments ? p.departments.name : 'Not set'); t('d-dept-big', p.departments ? p.departments.name : 'Not set');
    t('d-level', NP.LEVELS[p.level_of_study] || p.level_of_study); t('d-since', fmt(p.created_at));
    var st = $('#d-status'); st.textContent = p.account_status === 'active' ? 'Active' : 'Deactivated'; st.className = 'status-pill ' + p.account_status;
    t('d-status-txt', p.account_status === 'active' ? 'Active' : 'Deactivated');
    $('#p-name').value = p.full_name; $('#p-phone').value = p.phone; $('#p-inst').value = p.institution; $('#p-level').value = p.level_of_study;
  }
  H.profile = async function (form) {
    var sb = sbRef; if (!sb || !cur) return;
    var b = $('button[type=submit]', form); b.disabled = true;
    var r = await sb.from('profiles').update({
      full_name: $('#p-name').value.trim(), phone: $('#p-phone').value.trim(),
      institution: $('#p-inst').value.trim(), level_of_study: $('#p-level').value
    }).eq('id', cur.id).select('full_name,email,phone,institution,level_of_study,account_status,created_at,departments(name,slug)');
    b.disabled = false;
    if (r.error) { NP.setStatus(form, 'Your details could not be saved: ' + (r.error.code === '23514' ? 'one of the values is not valid.' : 'please try again.'), 'error'); return; }
    if (!r.data || !r.data.length) { NP.setStatus(form, 'Your details could not be saved. Your account may be deactivated.', 'error'); return; }
    render(r.data[0]); NP.setStatus(form, 'Your details have been saved.', 'ok');
  };
  document.addEventListener('DOMContentLoaded', async function () {
    var msg = $('#guard-msg'), box = $('#dash'), banner = $('[data-needs-config]');
    var prob = NP.configProblem(), sb = NP.client();
    if (prob || !sb) { msg.textContent = prob || 'Account services are unavailable.'; msg.className = 'note'; return; }
    sbRef = sb;
    try {
      var u = await NP.currentUser();
      if (!u) { location.replace('login.html?next=dashboard.html'); return; }
      cur = u;
      var q = await sb.from('profiles').select('full_name,email,phone,institution,level_of_study,account_status,created_at,departments(name,slug)').eq('id', u.id).maybeSingle();
      if (q.error) { msg.textContent = 'Your profile could not be loaded. Please refresh the page.'; return; }
      if (!q.data) {
        var a = await sb.rpc('is_admin');
        if (a.data === true) { location.replace('admin-dashboard.html'); return; }
        msg.textContent = 'No student profile was found for this account. Please contact the academy.'; return;
      }
      if (q.data.account_status !== 'active') { await sb.auth.signOut(); NP.flash('This account has been deactivated. Please contact the academy.', 'error'); location.replace('login.html'); return; }
      render(q.data); msg.hidden = true; box.hidden = false;
      sb.auth.onAuthStateChange(function (ev) { if (ev === 'SIGNED_OUT') location.replace('login.html?loggedout=1'); });
    } catch (e) { msg.textContent = 'Something went wrong while loading your dashboard. Please refresh the page.'; }
  });
})();
