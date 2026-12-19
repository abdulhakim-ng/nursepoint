/* NursePoint Academy - Phase 2: Supabase authentication (student + admin). Loaded only on pages that need it. */
(function () {
  'use strict';
  var S = window.NP_SUPABASE || {}, CFG = window.NP_CONFIG || {};
  var NP = window.NP = window.NP || {};
  var params = new URLSearchParams(location.search);
  var H = window.NP_AUTH_HANDLERS = window.NP_AUTH_HANDLERS || {};
  var LEVELS = { 'year-1': 'Year 1', 'year-2': 'Year 2', 'year-3': 'Year 3', 'year-4': 'Year 4', 'other': 'Other' };
  NP.LEVELS = LEVELS;

  /* ---------- configuration and client ---------- */
  function keyLooksSecret(k) {
    if (/^sb_secret_/.test(k)) return true;
    try { var p = JSON.parse(atob(k.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))); return p.role === 'service_role'; } catch (e) { return false; }
  }
  NP.isConfigured = function () { return !!(S.url && S.publishableKey && /^https:\/\/[^/]+/.test(S.url)); };
  var client = null;
  NP.client = function () {
    if (client) return client;
    if (!NP.isConfigured() || keyLooksSecret(S.publishableKey)) return null;
    if (!window.supabase || !window.supabase.createClient) return null;
    client = window.supabase.createClient(S.url, S.publishableKey, {
      auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, flowType: 'pkce' }
    });
    return client;
  };
  NP.configProblem = function () {
    if (!NP.isConfigured()) return 'Account services are not connected yet. The website owner must add the Supabase URL and publishable key in assets/js/supabase-config.js (see README).';
    if (keyLooksSecret(S.publishableKey)) return 'A secret key was found in supabase-config.js. Remove it immediately and use only the publishable key. Sign-in is disabled until this is fixed.';
    if (!window.supabase) return 'The Supabase library could not be loaded. Check your internet connection and try again.';
    return '';
  };

  /* ---------- small helpers ---------- */
  function abs(path) { return new URL(path, location.href).href; }
  NP.abs = abs;
  function $(s, r) { return (r || document).querySelector(s); }
  NP.$ = $;
  function setStatus(form, msg, kind) {
    var s = form ? $('.form-status', form) : $('#page-status');
    if (!s) return;
    s.textContent = msg; s.className = 'form-status show' + (kind === 'error' ? ' err' : kind === 'ok' ? ' ok' : '');
  }
  NP.setStatus = setStatus;
  function busy(form, on) {
    var b = $('button[type=submit]', form); if (!b) return;
    if (on) { b.dataset.label = b.innerHTML; b.textContent = 'Please wait…'; b.disabled = true; } else { if (b.dataset.label) b.innerHTML = b.dataset.label; b.disabled = false; }
  }
  function flash(msg, kind) { try { sessionStorage.setItem('np_flash', JSON.stringify({ msg: msg, kind: kind || 'ok' })); } catch (e) { } }
  NP.flash = flash;
  function showFlash() {
    try { var f = sessionStorage.getItem('np_flash'); if (f) { sessionStorage.removeItem('np_flash'); f = JSON.parse(f); setStatus(null, f.msg, f.kind); } } catch (e) { }
  }
  var NEXT_ALLOWED = ['dashboard.html', 'books.html', 'my-books.html', 'my-courses.html', 'my-payments.html'];
  function safeNext() { var n = params.get('next'); return NEXT_ALLOWED.indexOf(n) > -1 ? n : null; }

  NP.friendly = function (err) {
    var m = ((err && err.message) || '').toLowerCase(), c = ((err && err.code) || '').toLowerCase(), st = err && err.status;
    if (c === 'invalid_credentials' || m.indexOf('invalid login credentials') > -1) return 'Incorrect email or password.';
    if (c === 'email_not_confirmed' || m.indexOf('email not confirmed') > -1) return 'Please confirm your email address first. Check your inbox (and spam folder) for the confirmation link.';
    if (c === 'user_banned' || m.indexOf('banned') > -1) return 'This account has been deactivated. Please contact the academy.';
    if (c.indexOf('rate_limit') > -1 || st === 429 || m.indexOf('rate limit') > -1) return 'Too many attempts. Please wait a few minutes and try again.';
    if (c === 'user_already_exists' || m.indexOf('already registered') > -1) return 'An account with this email already exists. Please log in or reset your password.';
    if (c === 'weak_password') return 'That password is too weak. Use at least 8 characters with upper-case, lower-case and a number.';
    if (c === 'same_password') return 'Please choose a password different from your current one.';
    if (c === 'otp_expired' || m.indexOf('expired') > -1) return 'This link has expired or was already used. Please request a new one.';
    if (m.indexOf('database error saving new user') > -1) return 'We could not create your account. Please check all details, especially your department, and try again.';
    if (m.indexOf('failed to fetch') > -1 || m.indexOf('network') > -1) return 'Network problem. Check your internet connection and try again.';
    return 'Something went wrong. Please try again.';
  };

  /* ---------- session helpers ---------- */
  NP.currentUser = async function () {  // asks the server, so deleted/banned users are detected
    var sb = NP.client(); if (!sb) return null;
    var r = await sb.auth.getUser();
    return r && r.data && r.data.user && !r.error ? r.data.user : null;
  };
  NP.logout = async function (to) {
    var sb = NP.client();
    try { if (sb) await sb.auth.signOut(); } catch (e) { }
    location.replace(to || 'login.html?loggedout=1');
  };
  document.addEventListener('click', function (e) {
    var b = e.target.closest && e.target.closest('[data-logout]');
    if (b) { e.preventDefault(); NP.logout(b.dataset.logout || undefined); }
  });
  function need(form) {
    var p = NP.configProblem(), sb = NP.client();
    if (p || !sb) { setStatus(form, p || 'Account services are unavailable.', 'error'); return null; }
    return sb;
  }
  function val(form, id) { return form.querySelector('#' + id).value.trim(); }

  /* ---------- registration ---------- */
  H.register = async function (form) {
    var sb = need(form); if (!sb) return;
    var dept = form.querySelector('#r-dept').value, email = val(form, 'r-email').toLowerCase();
    if (!(CFG.departments && Object.prototype.hasOwnProperty.call(CFG.departments, dept))) { setStatus(form, 'Please choose a valid department.', 'error'); return; }
    var acad = {}, R = window.NP_REG;
    if (R && R.loaded && R.ctx) {
      var v = R.ctx.value();
      if (v.programme_slug) acad.programme = v.programme_slug;
      if (v.level_code) acad.level = v.level_code;
      if (v.semester_number) acad.semester = v.semester_number;
    }
    busy(form, true);
    try {
      var res = await sb.auth.signUp({
        email: email, password: form.querySelector('#r-pw').value,
        options: {
          emailRedirectTo: abs('login.html?verified=1'),
          data: Object.assign({ full_name: val(form, 'r-name'), phone: val(form, 'r-phone'), institution: val(form, 'r-inst'), department: dept }, acad)
        }
      });
      if (res.error) throw res.error;
      var u = res.data && res.data.user;
      if (u && Array.isArray(u.identities) && u.identities.length === 0) { setStatus(form, 'An account with this email already exists. Please log in or reset your password.', 'error'); return; }
      if (res.data && res.data.session) { flash('Welcome to NursePoint Academy! Your account is ready.'); location.replace('dashboard.html'); return; }
      form.reset();
      setStatus(form, 'Account created. We sent a confirmation link to ' + email + '. Open it to verify your email, then log in. (Check your spam folder too.)', 'ok');
    } catch (e) { setStatus(form, NP.friendly(e), 'error'); } finally { busy(form, false); }
  };

  /* ---------- student login ---------- */
  H.login = async function (form) {
    var sb = need(form); if (!sb) return;
    var email = val(form, 'l-email').toLowerCase(), resend = $('#resend-btn');
    if (resend) resend.hidden = true;
    busy(form, true);
    try {
      var res = await sb.auth.signInWithPassword({ email: email, password: form.querySelector('#l-pw').value });
      if (res.error) {
        setStatus(form, NP.friendly(res.error), 'error');
        if (resend && (res.error.code === 'email_not_confirmed' || /not confirmed/i.test(res.error.message || ''))) {
          resend.hidden = false;
          resend.onclick = async function () {
            resend.disabled = true;
            var r = await sb.auth.resend({ type: 'signup', email: email, options: { emailRedirectTo: abs('login.html?verified=1') } });
            setStatus(form, r.error ? NP.friendly(r.error) : 'A new confirmation email has been sent to ' + email + '.', r.error ? 'error' : 'ok');
            setTimeout(function () { resend.disabled = false; }, 30000);
          };
        }
        return;
      }
      var p = await sb.from('profiles').select('account_status').eq('id', res.data.user.id).maybeSingle();
      if (p.data && p.data.account_status !== 'active') { await sb.auth.signOut(); setStatus(form, 'This account has been deactivated. Please contact the academy.', 'error'); return; }
      location.replace(safeNext() || 'dashboard.html');
    } catch (e) { setStatus(form, NP.friendly(e), 'error'); } finally { busy(form, false); }
  };

  /* ---------- forgot password (neutral message: does not reveal whether the email exists) ---------- */
  H.reset = async function (form) {
    var sb = need(form); if (!sb) return;
    var email = val(form, 'f-email').toLowerCase();
    busy(form, true);
    try {
      var r = await sb.auth.resetPasswordForEmail(email, { redirectTo: abs('reset-password.html') });
      if (r.error && (r.error.status === 429 || /rate/i.test(r.error.message || ''))) throw r.error;
      setStatus(form, 'If an account exists for ' + email + ', a password reset link has been sent. Check your inbox and spam folder.', 'ok');
    } catch (e) { setStatus(form, NP.friendly(e), 'error'); } finally { busy(form, false); }
  };

  /* ---------- set new password (after clicking the emailed link) ---------- */
  H.newpassword = async function (form) {
    var sb = need(form); if (!sb) return;
    busy(form, true);
    try {
      var s = await sb.auth.getSession();
      if (!s.data || !s.data.session) { setStatus(form, 'This reset link is invalid or has expired. Please request a new one.', 'error'); return; }
      var r = await sb.auth.updateUser({ password: form.querySelector('#n-pw').value });
      if (r.error) throw r.error;
      await sb.auth.signOut();
      flash('Your password has been changed. Please log in with the new password.');
      location.replace('login.html');
    } catch (e) { setStatus(form, NP.friendly(e), 'error'); } finally { busy(form, false); }
  };

  /* ---------- admin login (separate page; authorization is decided by the database) ---------- */
  H.adminlogin = async function (form) {
    var sb = need(form); if (!sb) return;
    busy(form, true);
    try {
      var res = await sb.auth.signInWithPassword({ email: val(form, 'al-email').toLowerCase(), password: form.querySelector('#al-pw').value });
      if (res.error) { setStatus(form, NP.friendly(res.error), 'error'); return; }
      var a = await sb.rpc('is_admin');
      if (a.error || a.data !== true) { await sb.auth.signOut(); setStatus(form, 'This account is not authorised to use the admin area.', 'error'); return; }
      location.replace('admin-dashboard.html');
    } catch (e) { setStatus(form, NP.friendly(e), 'error'); } finally { busy(form, false); }
  };

  /* ---------- page setup ---------- */
  document.addEventListener('DOMContentLoaded', function () {
    var banner = $('[data-needs-config]'), p = NP.configProblem();
    if (banner && p) { banner.textContent = p; banner.hidden = false; }
    if ($('#page-status')) {
      showFlash();
      if (params.get('verified') === '1' && !$('#page-status').textContent) setStatus(null, 'If you followed the link in your email, your address is now confirmed. Please log in.', 'ok');
      if (params.get('loggedout') === '1' && !$('#page-status').textContent) setStatus(null, 'You have been logged out.', 'ok');
      // Arriving from the email-confirmation link: if Supabase signed the user in, continue to the dashboard.
      if (params.get('verified') === '1' && NP.client()) {
        NP.client().auth.getSession().then(function (r) { if (r.data && r.data.session) location.replace('dashboard.html'); });
      }
    }
    // reset-password page: show form only when a recovery link brought us here
    var rp = $('#reset-box');
    if (rp) {
      var sb = NP.client(), hash = location.hash || '', q = location.search || '';
      if (/error=|error_code=|error_description=/.test(hash + q)) { setStatus(null, 'This reset link is invalid or has expired. Please request a new one.', 'error'); return; }
      if (sb) {
        sb.auth.getSession().then(function (r) {
          if (r.data && r.data.session) rp.hidden = false;
          else { setStatus(null, 'Open this page from the reset link in your email. If the link has expired, request a new one.', 'error'); }
        });
        sb.auth.onAuthStateChange(function (ev) { if (ev === 'PASSWORD_RECOVERY') { rp.hidden = false; setStatus(null, 'Choose a new password.', 'ok'); } });
      }
    }
  });
})();
