/* NursePoint Academy - Phase 6: shared helpers for Department -> Programme -> Level -> Semester selection.
   Convenience UI only: the DATABASE validates every combination (migration 0013) and rejects invalid ones. */
(function () {
  'use strict';
  var NP = window.NP, A = NP.academic = {};
  function el(tag, text) { var e = document.createElement(tag); if (text != null) e.textContent = text; return e; }
  function opt(value, text, data) { var o = el('option', text); o.value = value; if (data) Object.keys(data).forEach(function (k) { o.dataset[k] = data[k]; }); return o; }
  function wrap(sel) { return sel && sel.closest ? sel.closest('.field') : null; }
  function show(sel, on) { var w = wrap(sel); if (w) w.hidden = !on; }
  A.PENDING_TEXT = 'The official academic structure (levels and semesters) for this programme is still being verified, so it cannot be selected yet. You can continue and an administrator will complete it later.';

  /* Published programmes, with levels/semesters only for verified ones. Returns null when it cannot be loaded. */
  A.load = async function (sb) {
    try { var r = await sb.rpc('programme_catalog'); if (r.error || !Array.isArray(r.data)) return null; return r.data; } catch (e) { return null; }
  };
  A.find = function (cat, id) { for (var i = 0; i < cat.length; i++) if (cat[i].id === id) return cat[i]; return null; };
  A.levelOf = function (prog, id) { var L = (prog && prog.levels) || []; for (var i = 0; i < L.length; i++) if (L[i].id === id) return L[i]; return null; };

  /* ctx: { cat, dept: function()->slug, prog, level, sem (selects), note (element, optional) } */
  A.bind = function (ctx) {
    var cat = ctx.cat, P = ctx.prog, L = ctx.level, S = ctx.sem, first = ctx.optional ? 'Any / not set' : 'Select…';
    function req(sel, v) { sel.required = ctx.optional ? false : !!v; }
    function reset(sel, label) { sel.textContent = ''; sel.appendChild(opt('', label)); }
    function pending(p) { return p && p.verification_status !== 'verified'; }
    function setNote(p) { if (ctx.note) { ctx.note.textContent = pending(p) ? A.PENDING_TEXT : ''; ctx.note.hidden = !pending(p); } }
    function fillSems() {
      var prog = A.find(cat, P.value), lv = prog ? A.levelOf(prog, L.value) : null;
      reset(S, first);
      ((lv && lv.semesters) || []).forEach(function (s) { S.appendChild(opt(s.id, s.name, { number: s.number })); });
      req(S, lv);
    }
    function fillLevels() {
      var prog = A.find(cat, P.value), verified = prog && !pending(prog);
      reset(L, first);
      if (verified) prog.levels.forEach(function (l) { L.appendChild(opt(l.id, l.name, { code: l.code })); });
      show(L, !!verified); show(S, !!verified); req(L, verified); fillSems(); if (!verified) S.required = false;
      setNote(prog);
    }
    function fillProgs() {
      var d = ctx.dept(); reset(P, first);
      var list = cat.filter(function (p) { return p.department === d; });
      list.forEach(function (p) { P.appendChild(opt(p.id, p.verification_status === 'verified' ? p.name : p.name + ' (structure pending verification)', { slug: p.slug })); });
      var any = list.length > 0; show(P, any); req(P, any); fillLevels();
    }
    P.addEventListener('change', fillLevels); L.addEventListener('change', fillSems);
    ctx.refresh = fillProgs; fillProgs();
    ctx.value = function () {
      var o = function (s) { return s.options[s.selectedIndex]; };
      return { programme_id: P.value || null, level_id: L.value || null, semester_id: S.value || null,
        programme_slug: P.value ? o(P).dataset.slug : null, level_code: L.value ? o(L).dataset.code : null, semester_number: S.value ? o(S).dataset.number : null };
    };
    return ctx;
  };
  A.hideAll = function (ctx) { [ctx.prog, ctx.level, ctx.sem].forEach(function (s) { s.required = false; show(s, false); }); };

  A.errorText = function (e) {
    var c = e && (e.code || ''), m = e && e.message || '';
    if (/programme_change_admin_only/.test(m)) return 'Your programme can only be changed by an administrator.';
    if (/invalid_programme|invalid_academic_selection|programme_pending_no_structure/.test(m) || c === '22023') return 'That combination of programme, level and semester is not valid. Please choose again.';
    if (c === '42501') return 'You are not allowed to do this.';
    return 'The academic details could not be saved. Please try again.';
  };
})();
