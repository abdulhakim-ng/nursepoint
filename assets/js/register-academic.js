/* NursePoint Academy - Phase 6: registration academic fields (Department -> Programme -> Level -> Semester). */
(function () {
  'use strict';
  var NP = window.NP, $ = NP.$;
  window.NP_REG = { ctx: null, loaded: false };
  document.addEventListener('DOMContentLoaded', async function () {
    var dept = $('#r-dept'); if (!dept) return;
    var ctx = { prog: $('#r-prog'), level: $('#r-alevel'), sem: $('#r-sem'), note: $('#r-acad-note') };
    NP.academic.hideAll(ctx);                       // hidden until the programme list is loaded
    var sb = NP.client(); if (!sb || NP.configProblem()) return;
    var cat = await NP.academic.load(sb);
    if (!cat) return;                               // catalogue unavailable: register with department only
    ctx.cat = cat; ctx.dept = function () { return dept.value; };
    NP.academic.bind(ctx);
    dept.addEventListener('change', function () { ctx.refresh(); });
    window.NP_REG.ctx = ctx; window.NP_REG.loaded = true;
  });
})();
