/* NursePoint Academy - Phase 1 behaviour: navigation, carousel, book rendering, form validation (client-side only). */
(function () {
  'use strict';
  var cfg = window.NP_CONFIG || {};
  var $ = function (s, r) { return (r || document).querySelector(s); };
  var $$ = function (s, r) { return Array.prototype.slice.call((r || document).querySelectorAll(s)); };
  var esc = function (s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); };
  var params = new URLSearchParams(location.search);

  /* ---- site config (editable placeholders) ---- */
  $$('[data-year]').forEach(function (e) { e.textContent = new Date().getFullYear(); });
  $$('[data-site]').forEach(function (el) {
    var k = el.dataset.site; if (cfg[k]) el.textContent = cfg[k];
    if (el.dataset.prefix) {
      if (cfg.configured) el.setAttribute('href', el.dataset.prefix + String(cfg[k]).replace(/\s+/g, ''));
      else el.setAttribute('href', 'contact.html');
    }
  });
  $$('[data-social]').forEach(function (a) {
    var url = cfg.social && cfg.social[a.dataset.social];
    if (url) { a.href = url; a.target = '_blank'; a.rel = 'noopener noreferrer'; } else { a.href = 'contact.html'; }
  });

  /* ---- navigation ---- */
  var toggle = $('.nav-toggle'), wrap = $('#site-nav');
  function closeMenus(except) { $$('.has-menu.open').forEach(function (m) { if (m !== except) { m.classList.remove('open'); $('.menu-btn', m).setAttribute('aria-expanded', 'false'); } }); }
  if (toggle && wrap) {
    toggle.addEventListener('click', function () {
      var o = wrap.classList.toggle('is-open');
      toggle.setAttribute('aria-expanded', o); toggle.setAttribute('aria-label', o ? 'Close menu' : 'Open menu'); document.body.classList.toggle('nav-locked', o);
    });
  }
  $$('.has-menu > .menu-btn').forEach(function (b) {
    b.addEventListener('click', function (e) {
      e.stopPropagation();
      var li = b.parentElement, o = !li.classList.contains('open');
      closeMenus(li); li.classList.toggle('open', o); b.setAttribute('aria-expanded', o);
    });
  });
  document.addEventListener('click', function (e) { if (!e.target.closest('.has-menu')) closeMenus(); });
  $$('.has-menu').forEach(function (li) { li.addEventListener('focusout', function () { setTimeout(function () { if (!li.contains(document.activeElement)) { li.classList.remove('open'); $('.menu-btn', li).setAttribute('aria-expanded', 'false'); } }, 0); }); });
  document.addEventListener('keydown', function (e) {
    if (e.key === 'Escape') { var openMenu = $('.has-menu.open'); if (openMenu && openMenu.contains(document.activeElement)) $('.menu-btn', openMenu).focus(); closeMenus(); if (wrap && wrap.classList.contains('is-open')) { wrap.classList.remove('is-open'); document.body.classList.remove('nav-locked'); toggle.setAttribute('aria-expanded', 'false'); } }
  });
  window.addEventListener('resize', function () { if (window.innerWidth >= 1120 && wrap) { wrap.classList.remove('is-open'); document.body.classList.remove('nav-locked'); } });

  /* ---- books ---- */
  var books = window.NP_BOOKS || [], depts = window.NP_DEPARTMENTS || {};
  var ICONS = { pulse: 'i-pulse', house: 'i-house', steth: 'i-steth', globe: 'i-globe', heart: 'i-heart' };
  function money(n) { return (cfg.currency || '') + Number(n).toLocaleString(); }
  function bookCard(b) {
    var tag = b.isSample ? '<span class="sample-tag">SAMPLE</span>' : '';
    var cover = b.coverUrl
      ? '<div class="cover">' + tag + '<img src="' + esc(b.coverUrl) + '" alt="Cover of ' + esc(b.title) + '" loading="lazy"></div>'
      : '<div class="cover ' + esc(b.theme || 'navy') + '" role="img" aria-label="Cover of ' + esc(b.title) + (b.isSample ? ' (sample demonstration book)' : '') + '">' + tag + '<strong>' + esc(b.title) + '</strong><svg class="ic"><use href="#' + (ICONS[b.icon] || 'i-book') + '"/></svg></div>';
    var prices = '';
    if (b.readPrice != null) prices += 'Read online: ' + money(b.readPrice) + '<br>';
    if (b.downloadPrice != null) prices += 'Download: ' + money(b.downloadPrice);
    return '<article class="book-card">' + cover +
      '<h3>' + esc(b.title) + '</h3><p class="book-meta">' + esc(b.author) + '</p>' +
      '<span class="badge ' + esc(b.department) + '">' + esc(depts[b.department] || b.department) + '</span>' +
      '<p class="book-desc">' + esc(b.description) + '</p>' +
      (prices ? '<p class="price">' + prices + '</p>' : '') +
      '<div class="book-actions"><a class="btn btn-sm read" href="login.html" title="Sign in to read online"><svg class="ic"><use href="#i-book"/></svg> Read Online</a>' +
      '<a class="btn btn-sm dl" href="login.html" title="Sign in to download"><svg class="ic"><use href="#i-download"/></svg> Download</a></div></article>';
  }
  var featured = $('#featured-books');
  if (featured) featured.innerHTML = books.map(bookCard).join('');

  var grid = $('#book-grid');
  if (grid) {
    var q = $('#book-search'), sel = $('#book-dept'), count = $('#book-count'), empty = $('#book-empty');
    var pd = params.get('dept'); if (pd && sel && sel.querySelector('option[value="' + pd.replace(/[^a-z-]/g, '') + '"]')) sel.value = pd;
    var run = function () {
      var term = (q.value || '').trim().toLowerCase(), d = sel.value;
      var list = books.filter(function (b) {
        var okD = d === 'all' || b.department === d || b.department === 'all';
        var okQ = !term || (b.title + ' ' + b.author + ' ' + b.description).toLowerCase().indexOf(term) > -1;
        return okD && okQ;
      });
      grid.innerHTML = list.map(bookCard).join('');
      count.textContent = list.length + (list.length === 1 ? ' book' : ' books');
      empty.hidden = list.length > 0;
    };
    q.addEventListener('input', run); sel.addEventListener('change', run); run();
  }

  /* ---- carousel ---- */
  $$('[data-carousel]').forEach(function (c) {
    var track = $('.carousel-track', c), prev = $('.prev', c), next = $('.next', c);
    function upd() { prev.disabled = track.scrollLeft < 4; next.disabled = track.scrollLeft + track.clientWidth >= track.scrollWidth - 4; }
    function go(dir) { track.scrollBy({ left: dir * track.clientWidth * 0.85, behavior: 'smooth' }); }
    prev.addEventListener('click', function () { go(-1); }); next.addEventListener('click', function () { go(1); });
    track.addEventListener('scroll', upd, { passive: true }); window.addEventListener('resize', upd); upd();
    track.addEventListener('keydown', function (e) { if (e.key === 'ArrowRight') go(1); if (e.key === 'ArrowLeft') go(-1); });
  });

  /* ---- department filter chips on resource pages ---- */
  var dp = params.get('dept'); if (dp && (dp === 'all' || !depts[dp])) dp = null;
  $$('[data-dept-chip]').forEach(function (a) { if ((a.dataset.deptChip || '') === (dp || '')) a.setAttribute('aria-current', 'true'); });
  $$('[data-dept-label]').forEach(function (el) { if (dp && depts[dp]) el.textContent = depts[dp]; });

  /* ---- form validation (client-side checks only) ---- */
  var rules = {
    name: function (v) { return v.trim().split(/\s+/).length >= 2 || 'Enter your full name (first and last name).'; },
    email: function (v) { return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(v) || 'Enter a valid email address.'; },
    phone: function (v) { return (/^\+?[0-9\s-]{7,18}$/.test(v) && v.replace(/\D/g, '').length >= 7) || 'Enter a valid phone number.'; },
    password: function (v) { return (v.length >= 8 && /[a-z]/.test(v) && /[A-Z]/.test(v) && /\d/.test(v)) || 'Use 8+ characters with an upper-case letter, a lower-case letter and a number.'; }
  };
  function check(f) {
    var v = f.value, msg = '';
    if (f.required && !v.trim()) msg = 'This field is required.';
    else if (v && f.dataset.rule && rules[f.dataset.rule]) { var r = rules[f.dataset.rule](v); if (r !== true) msg = r; }
    if (!msg && f.dataset.match) { var o = document.getElementById(f.dataset.match); if (o && o.value !== v) msg = 'Passwords do not match.'; }
    if (!msg && v && f.dataset.departments !== undefined && !(cfg.departments && Object.prototype.hasOwnProperty.call(cfg.departments, v))) msg = 'Please choose a valid department.';
    if (!msg && f.type === 'checkbox' && f.required && !f.checked) msg = 'Please tick this box to continue.';
    var err = document.getElementById(f.id + '-err');
    if (err) err.textContent = msg;
    f.setAttribute('aria-invalid', msg ? 'true' : 'false');
    return !msg;
  }
  $$('form[data-validate]').forEach(function (form) {
    var fields = $$('input,select,textarea', form).filter(function (f) { return f.id && f.type !== 'hidden' && !f.classList.contains('hp-in'); });
    fields.forEach(function (f) { f.addEventListener('blur', function () { check(f); }); f.addEventListener('input', function () { if (f.getAttribute('aria-invalid') === 'true') check(f); }); });
    form.addEventListener('submit', function (e) {
      e.preventDefault();
      var status = $('.form-status', form), ok = true, first = null;
      fields.forEach(function (f) { if (!check(f)) { ok = false; if (!first) first = f; } });
      status.className = 'form-status';
      if (!ok) { if (first) first.focus(); status.textContent = 'Please correct the highlighted fields.'; status.className = 'form-status show err'; return; }
      if (form.dataset.validate === 'contact') {
        if (!cfg.configured) { status.textContent = 'The contact email address has not been configured yet (see assets/js/site-config.js). Nothing was sent.'; status.className = 'form-status show err'; return; }
        var body = 'Name: ' + $('#c-name', form).value + '\nEmail: ' + $('#c-email', form).value + '\n\n' + $('#c-msg', form).value;
        location.href = 'mailto:' + cfg.email + '?subject=' + encodeURIComponent($('#c-subject', form).value) + '&body=' + encodeURIComponent(body);
        status.textContent = 'Opening your email app. If nothing opens, please email us directly at ' + cfg.email + '.'; status.className = 'form-status show'; return;
      }
      var handler = window.NP_AUTH_HANDLERS && window.NP_AUTH_HANDLERS[form.dataset.validate];
      if (handler) { handler(form); return; }
      status.textContent = 'This form is not connected to an account service on this page.';
      status.className = 'form-status show err';
    });
  });
  $$('[data-toggle-password]').forEach(function (b) {
    b.addEventListener('click', function () {
      var i = document.getElementById(b.dataset.togglePassword), show = i.type === 'password';
      i.type = show ? 'text' : 'password'; b.textContent = show ? 'Hide' : 'Show'; b.setAttribute('aria-pressed', show);
    });
  });
})();

/* Start fetching a page as soon as a link is touched or hovered, so it opens faster. */
(function () {
  var done = {};
  function prefetch(e) {
    var a = e.target.closest && e.target.closest('a[href]'); if (!a) return;
    var h = a.getAttribute('href');
    if (!h || h.charAt(0) === '#' || /^(https?:|mailto:|tel:)/.test(h) || done[h]) return;
    done[h] = 1; var l = document.createElement('link'); l.rel = 'prefetch'; l.href = h; document.head.appendChild(l);
  }
  document.addEventListener('touchstart', prefetch, { passive: true });
  document.addEventListener('mouseover', prefetch);
})();

/* If a Supabase session is stored in this browser, offer a Dashboard button instead of Login/Register.
   This is only a display hint; the dashboards themselves verify the session with the server. */
(function () {
  try {
    var signedIn = false;
    for (var i = 0; i < localStorage.length; i++) {
      var k = localStorage.key(i);
      if (/^sb-.+-auth-token$/.test(k)) {
        var s = JSON.parse(localStorage.getItem(k));
        if (s && s.access_token && s.expires_at * 1000 > Date.now()) signedIn = true;
      }
    }
    var box = document.querySelector('.nav-actions');
    if (signedIn && box) { box.innerHTML = '<a class="btn btn-gold" href="dashboard.html">My Dashboard</a>'; }
  } catch (e) { }
})();
