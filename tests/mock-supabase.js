/* TEST-ONLY: in-memory imitation of the small part of supabase-js that the website uses.
   It lets the frontend be tested in a browser WITHOUT a real Supabase project. It is NOT Supabase:
   results from tests using it prove the website's logic, not real Supabase behaviour. */
(function () {
  var KEY = 'mock_db', TOK = 'sb-mock-auth-token';
  function load() { try { return JSON.parse(localStorage.getItem(KEY)); } catch (e) { return null; } }
  function save(db) { localStorage.setItem(KEY, JSON.stringify(db)); }
  function db() {
    var d = load();
    if (!d) { d = { n: 0, users: [], profiles: [], admins: [], outbox: [], confirmRequired: true,
      depts: [{ id: 'd1', name: 'General Nursing', slug: 'general-nursing', is_active: true }, { id: 'd2', name: 'Community Nursing', slug: 'community-nursing', is_active: true }, { id: 'd3', name: 'Midwifery', slug: 'midwifery', is_active: true }] }; save(d); }
    return d;
  }
  var listeners = [];
  function notify(ev, s) { listeners.forEach(function (f) { try { f(ev, s); } catch (e) { } }); }
  function session() { try { var s = JSON.parse(localStorage.getItem(TOK)); return s && s.expires_at * 1000 > Date.now() ? s : null; } catch (e) { return null; } }
  function setSession(u) { var s = { access_token: 'mock-' + u.id, expires_at: Math.floor(Date.now() / 1000) + 3600, user: { id: u.id, email: u.email } }; localStorage.setItem(TOK, JSON.stringify(s)); return s; }
  function uid() { var s = session(); return s ? s.user.id : null; }
  function isAdmin(d) { var u = uid(); return !!u && d.admins.some(function (a) { return a.id === u && a.is_active; }); }
  function err(code, message, status) { return { code: code, message: message, status: status || 400 }; }
  var LEVELS = ['year-1', 'year-2', 'year-3', 'year-4', 'other'];
  function checks(p) { // mirrors the CHECK constraints in the migrations
    if (!p.full_name || p.full_name.trim().length < 2) return '23502';
    if (!/^\+?[0-9 ()-]{7,20}$/.test(p.phone || '')) return '23514';
    if (p.level_of_study != null && LEVELS.indexOf(p.level_of_study) < 0) return '23514';
    if (!p.institution || p.institution.trim().length < 2) return '23514';
    return null;
  }

  var auth = {
    signUp: async function (a) {
      var d = db(), m = (a.options && a.options.data) || {}, email = String(a.email).toLowerCase();
      if (!a.password || a.password.length < 8) return { data: {}, error: err('weak_password', 'Password should be at least 8 characters') };
      if (d.users.some(function (u) { return u.email === email; })) return { data: { user: { id: 'x', email: email, identities: [] }, session: null }, error: null };
      var dept = d.depts.filter(function (x) { return x.slug === m.department && x.is_active; })[0];
      var hasMeta = ['full_name', 'phone', 'institution', 'department', 'level_of_study'].some(function (k) { return k in m; });
      ensure(d);
      var pl = { programme_id: null, level_id: null, semester_id: null };
      if (hasMeta && dept) {   // mirrors private.handle_new_user (migration 0013)
        var pslug = m.programme ? String(m.programme).trim() : '', lc = m.level ? String(m.level).trim() : '', sn = m.semester ? String(m.semester).trim() : '', pg = null, lv = null, sm = null, bad6 = false;
        if (pslug) {
          pg = d.programmes.filter(function (x) { return x.slug === pslug && x.department_id === dept.id && x.status === 'published'; })[0]; bad6 = !pg;
          if (pg && lc) { lv = lvlsOf(d, pg.id).filter(function (x) { return x.code.toLowerCase() === lc.toLowerCase(); })[0]; bad6 = bad6 || !lv; }
          if (pg && sn) { sm = lv && /^[1-3]$/.test(sn) ? semsOf(d, lv.id).filter(function (x) { return x.number === Number(sn); })[0] : null; bad6 = bad6 || !sm; }
        } else if (lc || sn) bad6 = true;
        var rs6 = bad6 ? 'x' : resolve6(d, dept.id, pg && pg.id, lv && lv.id, sm && sm.id);
        if (typeof rs6 === 'string') return { data: {}, error: err('unexpected_failure', 'Database error saving new user', 500) };
        pl = rs6;
      }
      if (hasMeta && (!dept || checks(Object.assign({}, m, { level_of_study: m.level_of_study || null })))) return { data: {}, error: err('unexpected_failure', 'Database error saving new user', 500) };
      d.n++; var u = { id: 'u' + d.n, email: email, password: a.password, confirmed: !d.confirmRequired, banned: false };
      d.users.push(u);
      if (hasMeta) d.profiles.push({ id: u.id, full_name: m.full_name.trim(), email: email, phone: m.phone.trim(), institution: m.institution.trim(), department_id: dept.id, level_of_study: m.level_of_study || null, programme_id: pl.programme_id, level_id: pl.level_id, semester_id: pl.semester_id, account_status: 'active', created_at: new Date().toISOString() });
      save(d);
      return { data: { user: { id: u.id, email: email, identities: [{}] }, session: u.confirmed ? setSession(u) : null }, error: null };
    },
    signInWithPassword: async function (a) {
      var d = db(), u = d.users.filter(function (x) { return x.email === String(a.email).toLowerCase(); })[0];
      if (!u || u.password !== a.password) return { data: {}, error: err('invalid_credentials', 'Invalid login credentials') };
      if (!u.confirmed) return { data: {}, error: err('email_not_confirmed', 'Email not confirmed') };
      if (u.banned) return { data: {}, error: err('user_banned', 'User is banned', 403) };
      var s = setSession(u); notify('SIGNED_IN', s); return { data: { user: { id: u.id, email: u.email }, session: s }, error: null };
    },
    getUser: async function () {
      var d = db(), s = session(), u = s && d.users.filter(function (x) { return x.id === s.user.id; })[0];
      if (!u || u.banned) return { data: { user: null }, error: err('bad_jwt', 'invalid JWT', 401) };
      return { data: { user: { id: u.id, email: u.email } }, error: null };
    },
    getSession: async function () { var s = session(); return { data: { session: s }, error: null }; },
    signOut: async function () { localStorage.removeItem(TOK); notify('SIGNED_OUT', null); return { error: null }; },
    resend: async function (a) { var d = db(); d.outbox.push({ type: 'resend', to: a.email }); save(d); return { data: {}, error: null }; },
    resetPasswordForEmail: async function (email) {
      var d = db(); email = String(email).toLowerCase();
      if (d.users.some(function (u) { return u.email === email; })) { d.outbox.push({ type: 'recovery', to: email }); save(d); }
      return { data: {}, error: null };   // identical answer whether or not the account exists
    },
    updateUser: async function (a) {
      var d = db(), s = session(), u = s && d.users.filter(function (x) { return x.id === s.user.id; })[0];
      if (!u) return { data: {}, error: err('session_not_found', 'Auth session missing', 401) };
      if (!a.password || a.password.length < 8) return { data: {}, error: err('weak_password', 'weak') };
      if (a.password === u.password) return { data: {}, error: err('same_password', 'same') };
      u.password = a.password; save(d); return { data: { user: { id: u.id } }, error: null };
    },
    onAuthStateChange: function (cb) {
      listeners.push(cb);
      if (localStorage.getItem('mock_recovery') === '1' && session()) setTimeout(function () { cb('PASSWORD_RECOVERY', session()); }, 0);
      return { data: { subscription: { unsubscribe: function () { } } } };
    }
  };

  /* ---------- Phase 3 emulation of courses / enrollments (mirrors migrations 0006-0008; still NOT Supabase) ---------- */
  var COURSE_LEVELS = ['all', 'year-1', 'year-2', 'year-3', 'year-4', 'other'], COURSE_STATUS = ['draft', 'published', 'archived'];
  var COURSE_WRITE = ['code', 'title', 'description', 'department_id', 'applies_to_all', 'level', 'duration_weeks', 'cover_image_path', 'learning_objectives', 'status', 'enrollment_enabled', 'requires_approval', 'programme_id', 'academic_level_id', 'semester_id', 'credit_units'];

  /* ---------- Phase 6 emulation of programmes / levels / semesters (mirrors migration 0013; still NOT Supabase) ---------- */

  // ===== Stage 1: CBT practice (mirrors migration 0015) =====
  var CBT_T = ['questions', 'question_options', 'practice_settings', 'practice_attempts', 'practice_attempt_questions', 'cbt_audit_log'];
  function cbtInit(d) {
    d.questions = d.questions || []; d.qopts = d.qopts || []; d.pattempts = d.pattempts || []; d.paq = d.paq || []; d.cbtaudit = d.cbtaudit || [];
    if (!d.psettings) d.psettings = [{ id: 'ps-global', course_id: null, enabled: true, max_questions: 20, duration_minutes: 30, pass_mark: 50, max_attempts: null, allow_difficulty_choice: true, show_results: true, show_answers: true, show_explanations: true }];
    return d;
  }
  function cbtCfg(d, courseId) { return d.psettings.filter(function (x) { return x.course_id === courseId; })[0] || d.psettings.filter(function (x) { return x.course_id === null; })[0]; }
  function cbtAudit(d, me, action, entity, id, detail) { d.cbtaudit.push({ id: d.cbtaudit.length + 1, admin_id: me, action: action, entity: entity, entity_id: id, detail: detail || {}, created_at: new Date().toISOString() }); }
  function cbtEligible(d, me, courseId, diff, topic) {
    var p = myProfile(d, me); if (!p || p.account_status !== 'active') return [];
    return d.questions.filter(function (q) {
      return q.status === 'published' && q.course_id === courseId && (!q.department_id || q.department_id === p.department_id) && (!q.programme_id || q.programme_id === p.programme_id) &&
        (!q.academic_level_id || q.academic_level_id === p.level_id) && (!q.semester_id || q.semester_id === p.semester_id) && (!diff || q.difficulty === diff) &&
        (!topic || String(q.topic).toLowerCase() === String(topic).toLowerCase()) && (q.usage || 'practice') !== 'exam' && d.qopts.filter(function (o) { return o.question_id === q.id; }).length >= 2;
    });
  }
  function cbtSnap(d, q) { var os = d.qopts.filter(function (o) { return o.question_id === q.id; }).sort(function (x, y) { return x.position - y.position; });
    return { question_type: q.question_type, question_text: q.question_text, explanation: q.explanation, difficulty: q.difficulty, topic: q.topic, course_id: q.course_id, options: os.map(function (o) { return { id: o.id, label: o.label, is_correct: !!o.is_correct }; }) }; }
  function cbtGrade(d, a, status) {
    var qs = d.paq.filter(function (x) { return x.attempt_id === a.id; });
    qs.forEach(function (x) { var o = (x.snapshot.options || []).filter(function (y) { return y.id === x.selected_option_id; })[0]; x.is_correct = !!(o && o.is_correct); });
    var c = qs.filter(function (x) { return x.is_correct; }).length, t = qs.length;
    a.status = status; a.total = t; a.correct = c; a.score_pct = Math.round(10000 * c / Math.max(t, 1)) / 100; a.passed = a.score_pct >= a.pass_mark; a.submitted_at = status === 'expired' ? a.deadline : new Date().toISOString();
  }
  function cbtFinalize(d, a) { if (a && a.status === 'in_progress' && Date.now() >= new Date(a.deadline).getTime()) { cbtGrade(d, a, 'expired'); save(d); } }
  function cbtShuffle(arr) { var a = arr.slice(); for (var i = a.length - 1; i > 0; i--) { var j = Math.floor(Math.random() * (i + 1)); var t = a[i]; a[i] = a[j]; a[j] = t; } return a; }
  function cbtView(d, a) {
    var c = d.courses.filter(function (x) { return x.id === a.course_id; })[0] || {};
    var r = { id: a.id, status: a.status, course: { code: c.code, title: c.title }, started_at: a.started_at, deadline: a.deadline, server_now: new Date().toISOString(), duration_minutes: a.duration_minutes, pass_mark: a.pass_mark, difficulty: a.difficulty, topic: a.topic, question_count: d.paq.filter(function (x) { return x.attempt_id === a.id; }).length };
    var rows = d.paq.filter(function (x) { return x.attempt_id === a.id; }).sort(function (x, y) { return x.position - y.position; });
    if (a.status === 'in_progress') {
      r.questions = rows.map(function (pq) { var q = pq.snapshot;
        return { id: pq.question_id, position: pq.position, type: q.question_type, text: q.question_text, difficulty: q.difficulty, marked: pq.marked_review, selected_option_id: pq.selected_option_id,
          options: pq.option_order.map(function (oid) { var o = q.options.filter(function (y) { return y.id === oid; })[0]; return o && { id: o.id, label: o.label }; }).filter(Boolean) }; });
      return r;
    }
    if (a.show_results) { r.total = a.total; r.correct = a.correct; r.incorrect = a.total - a.correct; r.score_pct = a.score_pct; r.passed = a.passed; r.submitted_at = a.submitted_at; } else { r.results_hidden = true; r.submitted_at = a.submitted_at; }
    if (a.show_results && a.show_answers) r.review = rows.map(function (pq) { var q = pq.snapshot;
      return { id: pq.question_id, position: pq.position, text: q.question_text, is_correct: pq.is_correct, selected_option_id: pq.selected_option_id, explanation: a.show_explanations ? q.explanation : null,
        options: pq.option_order.map(function (oid) { var o = q.options.filter(function (y) { return y.id === oid; })[0]; return o && { id: o.id, label: o.label, is_correct: o.is_correct }; }).filter(Boolean) }; });
    return r;
  }
  function cbtRpc(name, args, d, me, er) {
    if (['practice_catalog', 'get_practice_attempt', 'start_practice', 'save_practice_answer', 'clear_practice_answer', 'submit_practice', 'my_practice_history', 'admin_save_question', 'admin_set_question_status', 'admin_delete_question', 'admin_cbt_stats'].indexOf(name) < 0) return null;
    cbtInit(d); var adm = isAdmin(d), ap = activeStudent(d, me), nf = function () { return er('42501', 'not_authorized', 403); };
    if (name.indexOf('admin_') === 0) {
      if (!adm) return nf();
      if (name === 'admin_cbt_stats') { var cs = function (f) { return d.pattempts.filter(f).length; }; var done = d.pattempts.filter(function (a) { return a.status !== 'in_progress'; });
        return { data: { questions: d.questions.length, published: d.questions.filter(function (q) { return q.status === 'published'; }).length, draft: d.questions.filter(function (q) { return q.status === 'draft'; }).length, archived: d.questions.filter(function (q) { return q.status === 'archived'; }).length,
          attempts: d.pattempts.length, completed: done.length, passed: cs(function (a) { return a.passed; }), average_score: done.length ? Math.round(10 * done.reduce(function (t, a) { return t + a.score_pct; }, 0) / done.length) / 10 : 0 }, error: null }; }
      if (name === 'admin_delete_question') {
        if (d.paq.some(function (x) { return x.question_id === args.p_id; })) return er('23503', 'question_in_use', 409);
        var qi = d.questions.filter(function (q) { return q.id === args.p_id; })[0]; if (!qi) return er('P0002', 'question_not_found', 404);
        d.questions = d.questions.filter(function (q) { return q !== qi; }); d.qopts = d.qopts.filter(function (o) { return o.question_id !== args.p_id; }); cbtAudit(d, me, 'question_deleted', 'question', args.p_id); save(d); return { data: null, error: null };
      }
      if (name === 'admin_set_question_status') {
        if (['draft', 'published', 'archived'].indexOf(args.p_status) < 0) return er('22023', 'invalid_status');
        var sel = d.questions.filter(function (q) { return args.p_ids.indexOf(q.id) > -1; });
        if (args.p_status === 'published' && sel.some(function (q) { var os = d.qopts.filter(function (o) { return o.question_id === q.id; }); return !q.course_id || os.length < 2 || os.filter(function (o) { return o.is_correct; }).length !== 1; })) return er('23514', 'question_not_ready');
        sel.forEach(function (q) { q.status = args.p_status; }); cbtAudit(d, me, 'question_status', 'question', null, { status: args.p_status, count: sel.length }); save(d); return { data: sel.length, error: null };
      }
      // admin_save_question
      var p = args.p || {}, type = p.question_type || 'mcq', st = p.status || 'draft', opts = p.options || [], course = p.course_id || null, dept = p.department_id || null;
      if (['mcq', 'true_false'].indexOf(type) < 0) return er('22023', 'invalid_type');
      if (['draft', 'published', 'archived'].indexOf(st) < 0) return er('22023', 'invalid_status');
      if (type === 'true_false' && opts.length !== 2) return er('22023', 'true_false_needs_two_options');
      if (opts.length < 2 || opts.length > 6) return er('22023', 'options_2_to_6');
      if (opts.filter(function (o) { return o.is_correct; }).length !== 1) return er('22023', 'exactly_one_correct');
      if (opts.some(function (o) { return !String(o.label || '').trim(); })) return er('22023', 'empty_option');
      if (['easy', 'medium', 'hard'].indexOf(p.difficulty || 'medium') < 0) return er('23514', 'q_difficulty');
      if (p.usage != null && ['practice', 'exam', 'both'].indexOf(p.usage) < 0) return er('22023', 'invalid_usage');
      var text = String(p.question_text || '').trim(); if (text.length < 5 || text.length > 2000) return er('23514', 'q_text_len');
      var cr = course && d.courses.filter(function (c) { return c.id === course; })[0]; if (course && !cr) return er('P0002', 'course_not_found', 404);
      if (cr && !dept && !cr.applies_to_all) dept = cr.department_id;
      if (st === 'published' && !course) return er('23514', 'publish_needs_course');
      var row = p.id && d.questions.filter(function (q) { return q.id === p.id; })[0]; if (p.id && !row) return er('P0002', 'question_not_found', 404);
      if (!row) { d.n++; row = { id: 'q-' + d.n, created_by: me, created_at: new Date().toISOString() }; d.questions.push(row); }
      Object.assign(row, { question_type: type, question_text: text, explanation: p.explanation || '', difficulty: p.difficulty || 'medium', topic: String(p.topic || '').trim(), course_id: course, department_id: dept, programme_id: p.programme_id || null, academic_level_id: p.academic_level_id || null, semester_id: p.semester_id || null, status: st, usage: p.usage != null ? p.usage : (row.usage || 'practice'), updated_at: new Date().toISOString() });
      var keep = []; opts.forEach(function (o, i) { var ex = o.id && d.qopts.filter(function (x) { return x.id === o.id && x.question_id === row.id; })[0];
        if (ex) { ex.label = String(o.label).trim(); ex.is_correct = !!o.is_correct; ex.position = i + 1; keep.push(ex.id); } else { d.n++; var no = { id: 'o-' + d.n, question_id: row.id, label: String(o.label).trim(), is_correct: !!o.is_correct, position: i + 1 }; d.qopts.push(no); keep.push(no.id); } });
      d.qopts = d.qopts.filter(function (o) { return o.question_id !== row.id || keep.indexOf(o.id) > -1; });
      cbtAudit(d, me, p.id ? 'question_updated' : 'question_created', 'question', row.id, { status: st }); save(d); return { data: row.id, error: null };
    }
    if (!me || !ap) return nf();
    if (name === 'practice_catalog') {
      var out = d.courses.filter(function (c) { return c.status === 'published' && visibleCourse(d, c, me, false); }).map(function (c) {
        var el = cbtEligible(d, me, c.id, null, null); if (!el.length) return null; var cfg = cbtCfg(d, c.id), mine = d.pattempts.filter(function (a) { return a.student_id === me && a.course_id === c.id; });
        var open = mine.filter(function (a) { return a.status === 'in_progress' && Date.now() < new Date(a.deadline).getTime(); })[0];
        var topics = []; el.forEach(function (q) { if (q.topic && topics.indexOf(q.topic) < 0) topics.push(q.topic); });
        return { course_id: c.id, code: c.code, title: c.title, question_count: el.length, easy: el.filter(function (q) { return q.difficulty === 'easy'; }).length, medium: el.filter(function (q) { return q.difficulty === 'medium'; }).length, hard: el.filter(function (q) { return q.difficulty === 'hard'; }).length, topics: topics, attempts_used: mine.length, open_attempt: open ? open.id : null,
          rules: { enabled: cfg.enabled, max_questions: cfg.max_questions, duration_minutes: cfg.duration_minutes, pass_mark: cfg.pass_mark, max_attempts: cfg.max_attempts, allow_difficulty_choice: cfg.allow_difficulty_choice, show_results: cfg.show_results } };
      }).filter(Boolean).sort(function (a, b) { return a.title > b.title ? 1 : -1; });
      return { data: out, error: null };
    }
    if (name === 'my_practice_history') {
      d.pattempts.forEach(function (a) { if (a.student_id === me) cbtFinalize(d, a); });
      return { data: d.pattempts.filter(function (a) { return a.student_id === me; }).sort(function (a, b) { return a.started_at < b.started_at ? 1 : -1; }).slice(0, 50).map(function (a) { var c = d.courses.filter(function (x) { return x.id === a.course_id; })[0] || {};
        return { id: a.id, course: c.code + ' - ' + c.title, started_at: a.started_at, status: a.status, total: a.total, correct: a.show_results ? a.correct : null, score_pct: a.show_results ? a.score_pct : null, passed: a.show_results ? a.passed : null }; }), error: null };
    }
    if (name === 'start_practice') {
      var c2 = d.courses.filter(function (x) { return x.id === args.p_course && x.status === 'published'; })[0]; if (!c2 || !visibleCourse(d, c2, me, false)) return er('42501', 'course_not_available', 403);
      var cfg2 = cbtCfg(d, args.p_course); if (!cfg2.enabled) return er('55000', 'practice_disabled', 409);
      d.pattempts.forEach(function (a) { if (a.student_id === me && a.course_id === args.p_course) cbtFinalize(d, a); });
      var open2 = d.pattempts.filter(function (a) { return a.student_id === me && a.course_id === args.p_course && a.status === 'in_progress'; })[0];
      if (open2) return { data: Object.assign(cbtView(d, open2), { resumed: true }), error: null };
      var used = d.pattempts.filter(function (a) { return a.student_id === me && a.course_id === args.p_course; }).length;
      if (cfg2.max_attempts != null && used >= cfg2.max_attempts) return er('55000', 'attempt_limit_reached', 409);
      var n = Math.min(args.p_count == null ? cfg2.max_questions : args.p_count, cfg2.max_questions); if (n < 1) return er('22023', 'invalid_count');
      var diff = cfg2.allow_difficulty_choice && ['easy', 'medium', 'hard'].indexOf(args.p_difficulty) > -1 ? args.p_difficulty : null, topic = String(args.p_topic || '').trim() || null;
      var el2 = cbtEligible(d, me, args.p_course, diff, topic); if (!el2.length) return er('P0002', 'no_questions', 404);
      d.n++; var a2 = { id: 'pa-' + d.n, student_id: me, course_id: args.p_course, difficulty: diff, topic: topic, duration_minutes: cfg2.duration_minutes, pass_mark: cfg2.pass_mark, show_results: cfg2.show_results, show_answers: cfg2.show_answers, show_explanations: cfg2.show_explanations, started_at: new Date().toISOString(), deadline: new Date(Date.now() + cfg2.duration_minutes * 60000).toISOString(), submitted_at: null, status: 'in_progress', total: null, correct: null, score_pct: null, passed: null };
      d.pattempts.push(a2); cbtShuffle(el2).slice(0, n).forEach(function (q, i) { d.paq.push({ attempt_id: a2.id, question_id: q.id, position: i + 1, option_order: cbtShuffle(d.qopts.filter(function (o) { return o.question_id === q.id; }).map(function (o) { return o.id; })), snapshot: cbtSnap(d, q), selected_option_id: null, marked_review: false, answered_at: null, is_correct: null }); });
      save(d); return { data: cbtView(d, a2), error: null };
    }
    var a = d.pattempts.filter(function (x) { return x.id === args.p_id || x.id === args.p_attempt; })[0]; if (a && a.student_id !== me) a = null;
    if (a) cbtFinalize(d, a); if (!a) return er('P0002', 'attempt_not_found', 404);
    if (name === 'get_practice_attempt') return { data: cbtView(d, a), error: null };
    if (name === 'submit_practice') { if (a.status === 'in_progress') { cbtGrade(d, a, 'submitted'); save(d); } return { data: cbtView(d, a), error: null }; }
    // save / clear
    if (a.status !== 'in_progress') return { data: { ok: false, closed: true, status: a.status }, error: null };
    var pq = d.paq.filter(function (x) { return x.attempt_id === a.id && x.question_id === args.p_question; })[0]; if (!pq) return er('22023', 'question_not_in_attempt');
    if (name === 'clear_practice_answer') { pq.selected_option_id = null; pq.answered_at = null; save(d); return { data: { ok: true }, error: null }; }
    if (args.p_option && pq.option_order.indexOf(args.p_option) < 0) return er('22023', 'invalid_option');
    if (args.p_option) { pq.selected_option_id = args.p_option; pq.answered_at = new Date().toISOString(); }
    if (args.p_marked != null) pq.marked_review = !!args.p_marked;
    save(d); return { data: { ok: true, server_now: new Date().toISOString(), deadline: a.deadline }, error: null };
  }
  function cbtRun(self, d, me, adm) {
    cbtInit(d); var t = self.t, denied = { data: null, error: err('42501', 'permission denied for table ' + t, 403) };
    var key = { questions: 'questions', question_options: 'qopts', practice_settings: 'psettings', practice_attempts: 'pattempts', practice_attempt_questions: 'paq', cbt_audit_log: 'cbtaudit' }[t];
    if (!me) return denied;
    if (self.op !== 'select') {
      if (t !== 'practice_settings') return denied;
      if (!adm) { if (self.op === 'insert' || self.op === 'upsert') return denied; return { data: [], error: null }; }
      if (self.op === 'insert') { var row = Object.assign({ enabled: true, max_questions: 20, duration_minutes: 30, pass_mark: 50, max_attempts: null, allow_difficulty_choice: true, show_results: true, show_answers: true, show_explanations: true }, self.payload);
        if (!row.course_id) return { data: null, error: err('42501', 'new row violates row-level security policy', 403) }; if (d.psettings.some(function (x) { return x.course_id === row.course_id; })) return { data: null, error: err('23505', 'duplicate key') };
        d.n++; row.id = 'ps-' + d.n; if (!(row.max_questions >= 1 && row.max_questions <= 200 && row.duration_minutes >= 1 && row.duration_minutes <= 300 && row.pass_mark >= 1 && row.pass_mark <= 100 && (row.max_attempts == null || row.max_attempts >= 1))) return { data: null, error: err('23514', 'check constraint violated') };
        d.psettings.push(row); cbtAudit(d, me, 'settings_saved', 'practice_settings', row.id); save(d); return { data: self.ret ? [row] : null, error: null }; }
      var tgt = d.psettings.slice(); self.f.forEach(function (x) { tgt = tgt.filter(function (r) { return r[x[0]] === x[1]; }); });
      if (self.op === 'delete') { tgt = tgt.filter(function (r) { return r.course_id; }); d.psettings = d.psettings.filter(function (r) { return tgt.indexOf(r) < 0; }); save(d); return { data: self.ret ? tgt : null, error: null }; }
      var pl = self.payload; if (('max_questions' in pl && !(pl.max_questions >= 1 && pl.max_questions <= 200)) || ('duration_minutes' in pl && !(pl.duration_minutes >= 1 && pl.duration_minutes <= 300)) || ('pass_mark' in pl && !(pl.pass_mark >= 1 && pl.pass_mark <= 100)) || ('max_attempts' in pl && pl.max_attempts != null && !(pl.max_attempts >= 1))) return { data: null, error: err('23514', 'check constraint violated') };
      tgt.forEach(function (r) { Object.assign(r, pl); cbtAudit(d, me, 'settings_saved', 'practice_settings', r.id); }); save(d); return { data: self.ret ? tgt.map(function (x) { return Object.assign({}, x); }) : null, error: null };
    }
    var rows = adm ? d[key].slice() : [];
    self.f.forEach(function (x) { rows = rows.filter(function (r) { return (x[0] === 'kind' ? (r.kind || 'book') : r[x[0]]) === x[1]; }); });
    self.inf.forEach(function (x) { rows = rows.filter(function (r) { return x[1].indexOf(r[x[0]]) > -1; }); });
    if (self.or_) { var terms = self.or_.split(',').map(function (x) { var m = /^([a-z_]+)\.ilike\.%(.*)%$/.exec(x); return m && [m[1], m[2].toLowerCase()]; }).filter(Boolean); rows = rows.filter(function (r) { return terms.some(function (tm) { return String(r[tm[0]] || '').toLowerCase().indexOf(tm[1]) > -1; }); }); }
    if (self.ord) { var c = self.ord[0], asc = self.ord[1]; rows = rows.slice().sort(function (a, b) { return (a[c] > b[c] ? 1 : a[c] < b[c] ? -1 : 0) * (asc ? 1 : -1); }); }
    var total = rows.length; if (self.rng) rows = rows.slice(self.rng[0], self.rng[1] + 1); if (self.lim != null) rows = rows.slice(0, self.lim);
    if (self.head) return { data: null, count: total, error: null };
    var cols = self.cols || '*';
    var outRows = rows.map(function (r) { var o = Object.assign({}, r);
      if (t === 'practice_attempts') { if (/profiles\(/.test(cols)) { var pr = myProfile(d, r.student_id); o.profiles = pr ? { full_name: pr.full_name, email: pr.email } : null; } if (/courses\(/.test(cols)) { var cc = d.courses.filter(function (x) { return x.id === r.course_id; })[0]; o.courses = cc ? { code: cc.code, title: cc.title } : null; } }
      if (t === 'questions' && /courses\(/.test(cols)) { var cq = d.courses.filter(function (x) { return x.id === r.course_id; })[0]; o.courses = cq ? { code: cq.code, title: cq.title } : null; }
      if (t === 'questions' && /question_options\(/.test(cols)) o.question_options = d.qopts.filter(function (x) { return x.question_id === r.id; }).sort(function (a, b) { return a.position - b.position; }).map(function (x) { return Object.assign({}, x); });
      return o; });
    var out = { count: self.cnt ? total : null, error: null };
    if (self.one) out.data = outRows[0] || null; else out.data = outRows; return out;
  }


  // ===== Stage 2: scheduled examinations + results (mirrors migrations 0016 / 0017) =====
  var EX_T = ['exams', 'exam_courses', 'exam_eligibility', 'exam_extra_attempts', 'exam_attempts', 'exam_attempt_questions', 'exam_audit_log', 'exam_results', 'result_corrections'];
  var EX_RPC = ['my_exams', 'get_exam_attempt', 'start_exam', 'save_exam_answer', 'clear_exam_answer', 'submit_exam', 'exam_focus_lost', 'admin_save_exam', 'admin_exam_question_pool', 'admin_set_exam_status', 'admin_delete_exam', 'admin_grant_extra_attempt',
    'my_exam_results', 'get_exam_review', 'admin_exam_results', 'admin_exam_result_stats', 'admin_exam_attempts', 'admin_correct_result', 'admin_result_corrections'];
  function exInit(d) { cbtInit(d); ['exams', 'examcourses', 'exelig', 'exextra', 'exatt', 'exaq', 'exaudit', 'exres', 'excorr'].forEach(function (k) { d[k] = d[k] || []; }); return d; }
  function exAudit(d, me, action, id, detail) { d.exaudit.push({ id: d.exaudit.length + 1, admin_id: me, action: action, entity: 'exam', entity_id: id, detail: detail || {}, created_at: new Date().toISOString() }); }
  function T(x) { return new Date(x).getTime(); }
  function exPhase(e, n) { n = n == null ? Date.now() : n; var le = T(e.end_at) + (e.late_window_enabled ? e.late_window_hours * 3600000 : 0); return n < T(e.start_at) ? 'before' : n < T(e.end_at) ? 'main' : n < le ? 'late' : 'closed'; }
  function exEligible(d, e, sid, any) {
    var p = myProfile(d, sid); if (!p || p.account_status !== 'active') return false; if (e.status !== 'published' && !(any && e.status === 'cancelled')) return false;
    var list = d.exelig.filter(function (x) { return x.exam_id === e.id; }); if (list.length) return list.some(function (x) { return x.student_id === sid; });
    return (!e.department_id || e.department_id === p.department_id) && (!e.programme_id || e.programme_id === p.programme_id) && (!e.academic_level_id || e.academic_level_id === p.level_id) && (!e.semester_id || e.semester_id === p.semester_id);
  }
  function exReleased(e) { return e.status === 'published' && Date.now() >= T(e.release_at); }
  function exPool(d, courseId, p) { return d.questions.filter(function (q) { var os = d.qopts.filter(function (o) { return o.question_id === q.id; });
    return q.status === 'published' && (q.usage || 'practice') !== 'practice' && q.course_id === courseId && os.length >= 2 && os.filter(function (o) { return o.is_correct; }).length === 1 &&
      (!p || ((!q.department_id || q.department_id === p.department_id) && (!q.programme_id || q.programme_id === p.programme_id) && (!q.academic_level_id || q.academic_level_id === p.level_id) && (!q.semester_id || q.semester_id === p.semester_id))); }); }
  function exRefresh(d, a) {
    var e = d.exams.filter(function (x) { return x.id === a.exam_id; })[0], done = d.exatt.filter(function (x) { return x.exam_id === a.exam_id && x.student_id === a.student_id && x.status !== 'in_progress'; });
    var pick = done.slice().sort(function (x, y) { return e.scoring_rule === 'best' ? (y.percentage - x.percentage) || (y.attempt_no - x.attempt_no) : y.attempt_no - x.attempt_no; })[0];
    var r = d.exres.filter(function (x) { return x.exam_id === a.exam_id && x.student_id === a.student_id; })[0];
    if (!r) { d.exres.push({ exam_id: a.exam_id, student_id: a.student_id, attempt_id: pick.id, attempts_count: done.length, total: pick.total, correct: pick.correct, score: pick.score, percentage: pick.percentage, passed: pick.passed, corrected: false }); return; }
    r.attempts_count = done.length; if (!r.corrected) Object.assign(r, { attempt_id: pick.id, total: pick.total, correct: pick.correct, score: pick.score, percentage: pick.percentage, passed: pick.passed });
  }
  function exGrade(d, a, status) {
    var qs = d.exaq.filter(function (x) { return x.attempt_id === a.id; }); qs.forEach(function (x) { var o = (x.snapshot.options || []).filter(function (y) { return y.id === x.selected_option_id; })[0]; x.is_correct = !!(o && o.is_correct); });
    var e = d.exams.filter(function (x) { return x.id === a.exam_id; })[0], t = qs.length, c = qs.filter(function (x) { return x.is_correct; }).length;
    a.status = status; a.total = t; a.correct = c; a.score = Math.round(100 * c * e.total_marks / Math.max(t, 1)) / 100; a.percentage = Math.round(10000 * c / Math.max(t, 1)) / 100; a.passed = a.percentage >= e.pass_mark;
    a.submitted_at = status === 'auto_submitted' ? new Date(Math.min(T(a.deadline), Date.now())).toISOString() : new Date().toISOString(); exRefresh(d, a);
  }
  function exFinalize(d, a) { if (a && a.status === 'in_progress' && Date.now() >= T(a.deadline)) { exGrade(d, a, 'auto_submitted'); save(d); } }
  function exView(d, a) {
    var e = d.exams.filter(function (x) { return x.id === a.exam_id; })[0], r = { id: a.id, status: a.status, exam: { id: e.id, title: e.title, instructions: e.instructions, total_marks: e.total_marks }, started_at: a.started_at, deadline: a.deadline, server_now: new Date().toISOString(), window: a.window_used,
      question_count: d.exaq.filter(function (x) { return x.attempt_id === a.id; }).length };
    if (a.status === 'in_progress') { r.questions = d.exaq.filter(function (x) { return x.attempt_id === a.id; }).sort(function (x, y) { return x.position - y.position; }).map(function (x) {
      return { id: x.question_id, position: x.position, type: x.snapshot.question_type, text: x.snapshot.question_text, marked: x.marked_review, selected_option_id: x.selected_option_id,
        options: x.option_order.map(function (id) { var o = x.snapshot.options.filter(function (y) { return y.id === id; })[0]; return { id: o.id, label: o.label }; }) }; }); return r; }
    r.submitted_at = a.submitted_at; r.results_pending = true; r.release_at = e.release_at; return r;
  }
  function exRpc(name, args, d, me, er) {
    if (EX_RPC.indexOf(name) < 0) return null;
    exInit(d); var adm = isAdmin(d), ap = activeStudent(d, me), nf = function () { return er('42501', 'not_authorized', 403); };
    function exam(id) { return d.exams.filter(function (x) { return x.id === id; })[0]; }
    function chkExam(e) { // table constraints
      if (String(e.title || '').trim().length < 3 || String(e.title).trim().length > 200) return 'ex_title_len'; if (!(T(e.end_at) > T(e.start_at))) return 'ex_times'; if (!(e.late_window_hours >= 1 && e.late_window_hours <= 168)) return 'ex_late_hours';
      if (!(e.duration_minutes >= 1 && e.duration_minutes <= 600)) return 'ex_duration'; if (!(e.total_marks >= 1 && e.total_marks <= 10000)) return 'ex_marks'; if (!(e.pass_mark >= 1 && e.pass_mark <= 100)) return 'ex_pass';
      if (!(e.max_attempts >= 1 && e.max_attempts <= 10)) return 'ex_attempts'; if (['best', 'latest'].indexOf(e.scoring_rule) < 0) return 'ex_scoring';
      if (T(e.release_at) < T(e.end_at) + (e.late_window_enabled ? e.late_window_hours * 3600000 : 0)) return 'ex_release'; return null; }
    if (name.indexOf('admin_') === 0) {
      if (!adm) return nf();
      if (name === 'admin_exam_question_pool') { var out = {}; d.courses.forEach(function (c) { var n = exPool(d, c.id, null).length; if (n) out[c.id] = n; }); return { data: Object.keys(out).map(function (k) { return { course_id: k, available: out[k] }; }), error: null }; }
      if (name === 'admin_save_exam') {
        var p = args.p || {}, cs = p.courses || [], e0 = p.id && exam(p.id), has = !!(e0 && d.exatt.some(function (x) { return x.exam_id === e0.id; }));
        if (p.id && !e0) return er('P0002', 'exam_not_found', 404);
        if (e0 && (e0.release_locked || e0.status !== 'draft') && p.release_at && T(p.release_at) !== T(e0.release_at)) return er('55000', 'release_locked', 409);
        if (!has) { if (!cs.length) return er('22023', 'exam_needs_courses'); var seen = {}; for (var i = 0; i < cs.length; i++) { var c = cs[i]; if (!c.course_id || !(c.question_count >= 1)) return er('22023', 'invalid_course_row'); if (!d.courses.some(function (x) { return x.id === c.course_id; })) return er('P0002', 'course_not_found', 404); if (seen[c.course_id]) return er('22023', 'duplicate_course'); seen[c.course_id] = 1; } }
        var ids = []; if (!has && p.student_emails) for (var j = 0; j < p.student_emails.length; j++) { var pr = d.profiles.filter(function (x) { return x.email.toLowerCase() === String(p.student_emails[j]).trim().toLowerCase(); })[0]; if (!pr) return er('P0002', 'unknown_student_email: ' + p.student_emails[j], 404); ids.push(pr.id); }
        if (has) { Object.assign(e0, { title: String(p.title == null ? e0.title : p.title).trim(), description: p.description != null ? p.description : e0.description, instructions: p.instructions != null ? p.instructions : e0.instructions, release_at: p.release_at || e0.release_at, show_review: p.show_review != null ? p.show_review : e0.show_review });
          var bad0 = chkExam(e0); if (bad0) return er('23514', bad0); exAudit(d, me, 'exam_updated_limited', e0.id); save(d); return { data: e0.id, error: null }; }
        var n = Object.assign({}, e0 || { id: 'x-' + (++d.n), status: 'draft', results_hold: false, created_by: me, created_at: new Date().toISOString() }, { title: String(p.title || '').trim(), description: p.description || '', instructions: p.instructions || '', department_id: p.department_id || null, programme_id: p.programme_id || null, academic_level_id: p.academic_level_id || null, semester_id: p.semester_id || null, start_at: p.start_at, end_at: p.end_at,
          late_window_enabled: p.late_window_enabled == null ? true : p.late_window_enabled, late_window_hours: p.late_window_hours == null ? 24 : p.late_window_hours, duration_minutes: p.duration_minutes == null ? 60 : p.duration_minutes, total_marks: p.total_marks == null ? 100 : p.total_marks, pass_mark: p.pass_mark == null ? 50 : p.pass_mark,
          release_at: p.release_at, max_attempts: p.max_attempts == null ? 1 : p.max_attempts, scoring_rule: p.scoring_rule || 'best', shuffle_questions: p.shuffle_questions == null ? true : p.shuffle_questions, shuffle_options: p.shuffle_options == null ? true : p.shuffle_options, show_review: !!p.show_review });
        var bad = chkExam(n); if (bad) return er('23514', bad); if (!e0) d.exams.push(n); else Object.assign(e0, n);
        d.examcourses = d.examcourses.filter(function (x) { return x.exam_id !== n.id; }); cs.forEach(function (c) { d.examcourses.push({ exam_id: n.id, course_id: c.course_id, question_count: c.question_count }); });
        if (p.student_emails) { d.exelig = d.exelig.filter(function (x) { return x.exam_id !== n.id; }); ids.forEach(function (id) { d.exelig.push({ exam_id: n.id, student_id: id }); }); }
        exAudit(d, me, p.id ? 'exam_updated' : 'exam_created', n.id, { title: n.title }); save(d); return { data: n.id, error: null }; }
      if (name === 'admin_set_exam_status') {
        var e = exam(args.p_id); if (!e) return er('P0002', 'exam_not_found', 404); if (['draft', 'published', 'cancelled'].indexOf(args.p_status) < 0) return er('22023', 'invalid_status');
        if (args.p_status === 'published') { if (e.status === 'cancelled') return er('55000', 'exam_cancelled', 409); if (exPhase(e) === 'closed') return er('55000', 'exam_already_ended', 409);
          var ecs = d.examcourses.filter(function (x) { return x.exam_id === e.id; }); for (var k = 0; k < ecs.length; k++) if (exPool(d, ecs[k].course_id, null).length < ecs[k].question_count) return er('23514', 'not_enough_questions');
          if (!ecs.length) return er('22023', 'exam_needs_courses'); }
        else if (args.p_status === 'draft' && d.exatt.some(function (x) { return x.exam_id === e.id; })) return er('23503', 'exam_has_attempts', 409);
        e.status = args.p_status; if (args.p_status !== 'draft') e.release_locked = true; if (args.p_status === 'cancelled') d.exatt.forEach(function (a) { if (a.exam_id === e.id && a.status === 'in_progress') exGrade(d, a, 'auto_submitted'); });
        exAudit(d, me, 'exam_status', e.id, { status: args.p_status }); save(d); return { data: null, error: null }; }
      if (name === 'admin_delete_exam') { if (d.exatt.some(function (x) { return x.exam_id === args.p_id; })) return er('23503', 'exam_has_attempts', 409); var had = d.exams.length; d.exams = d.exams.filter(function (x) { return x.id !== args.p_id; }); if (d.exams.length === had) return er('P0002', 'exam_not_found', 404);
        d.examcourses = d.examcourses.filter(function (x) { return x.exam_id !== args.p_id; }); d.exelig = d.exelig.filter(function (x) { return x.exam_id !== args.p_id; }); exAudit(d, me, 'exam_deleted', args.p_id); save(d); return { data: null, error: null }; }
      if (name === 'admin_grant_extra_attempt') { var ex = args.p_extra; if (!(ex >= 1 && ex <= 10)) return er('22023', 'invalid_extra'); if (String(args.p_reason || '').trim().length < 5) return er('22023', 'reason_required'); if (!exam(args.p_exam)) return er('P0002', 'exam_not_found', 404);
        var sp = d.profiles.filter(function (x) { return x.email.toLowerCase() === String(args.p_student_email || '').trim().toLowerCase(); })[0]; if (!sp) return er('P0002', 'unknown_student_email', 404);
        d.exextra = d.exextra.filter(function (x) { return !(x.exam_id === args.p_exam && x.student_id === sp.id); }); d.exextra.push({ exam_id: args.p_exam, student_id: sp.id, extra: ex, reason: args.p_reason, granted_by: me }); exAudit(d, me, 'extra_attempt', args.p_exam, { student: sp.id, extra: ex }); save(d); return { data: null, error: null }; }
      if (name === 'admin_exam_results') {
        var rows = []; d.exams.forEach(function (e) { if (args.p_exam && e.id !== args.p_exam) return; d.profiles.forEach(function (p) {
          var r = d.exres.filter(function (x) { return x.exam_id === e.id && x.student_id === p.id; })[0], att = d.exatt.filter(function (x) { return x.exam_id === e.id && x.student_id === p.id; });
          if (!(r || att.length || exEligible(d, e, p.id))) return;
          if (args.p_department && p.department_id !== args.p_department) return; if (args.p_programme && p.programme_id !== args.p_programme) return; if (args.p_level && p.level_id !== args.p_level) return; if (args.p_semester && p.semester_id !== args.p_semester) return;
          if (args.p_course && !d.examcourses.some(function (x) { return x.exam_id === e.id && x.course_id === args.p_course; })) return;
          var status = r ? (r.passed ? 'pass' : 'fail') : att.some(function (x) { return x.status === 'in_progress'; }) ? 'in_progress' : exPhase(e) === 'closed' ? 'absent' : 'not_started'; if (args.p_status && status !== args.p_status) return;
          rows.push({ exam_id: e.id, exam_title: e.title, student_id: p.id, student_name: p.full_name, email: p.email, department_id: p.department_id, programme_id: p.programme_id, level_id: p.level_id, semester_id: p.semester_id,
            courses: d.examcourses.filter(function (x) { return x.exam_id === e.id; }).map(function (x) { var c = d.courses.filter(function (y) { return y.id === x.course_id; })[0]; return c ? c.code : ''; }).sort(), total_marks: e.total_marks,
            score: r ? r.score : null, percentage: r ? r.percentage : null, correct: r ? r.correct : null, total_questions: r ? r.total : null, attempts_count: r ? r.attempts_count : 0, corrected: !!(r && r.corrected), released: exReleased(e),
            focus_losses: att.reduce(function (m, x) { return Math.max(m, x.focus_losses || 0); }, 0), status: status }); }); });
        return { data: rows, error: null }; }
      if (name === 'admin_exam_result_stats') { var e2 = exam(args.p_exam); if (!e2) return er('P0002', 'exam_not_found', 404); var rs = d.exres.filter(function (x) { return x.exam_id === e2.id; });
        var elig = d.profiles.filter(function (p) { return exEligible(d, e2, p.id) || rs.some(function (x) { return x.student_id === p.id; }); }).length, inp = {}; d.exatt.forEach(function (a) { if (a.exam_id === e2.id && a.status === 'in_progress') inp[a.student_id] = 1; }); var nin = Object.keys(inp).length, pa = rs.filter(function (x) { return x.passed; }).length;
        var pc = rs.map(function (x) { return x.percentage; }); function bk(lo, hi) { return rs.filter(function (x) { return x.percentage >= lo && x.percentage < hi; }).length; }
        return { data: { eligible: elig, completed: rs.length, in_progress: nin, absent: exPhase(e2) === 'closed' ? Math.max(elig - rs.length - nin, 0) : null, passed: pa, failed: rs.length - pa, pass_rate: rs.length ? Math.round(1000 * pa / rs.length) / 10 : null,
          average: rs.length ? Math.round(100 * pc.reduce(function (a, b) { return a + b; }, 0) / rs.length) / 100 : null, highest: rs.length ? Math.max.apply(null, pc) : null, lowest: rs.length ? Math.min.apply(null, pc) : null, released: exReleased(e2), release_at: e2.release_at, results_hold: e2.results_hold, phase: exPhase(e2),
          distribution: { '0-39': bk(0, 40), '40-49': bk(40, 50), '50-59': bk(50, 60), '60-69': bk(60, 70), '70-100': bk(70, 1000) } }, error: null }; }
      if (name === 'admin_exam_attempts') return { data: d.exatt.filter(function (a) { return a.exam_id === args.p_exam; }).map(function (a) { var p = myProfile(d, a.student_id) || {}; return { attempt_id: a.id, student_name: p.full_name, email: p.email, attempt_no: a.attempt_no, window: a.window_used, started_at: a.started_at, submitted_at: a.submitted_at, status: a.status, score: a.score, percentage: a.percentage, passed: a.passed, focus_losses: a.focus_losses || 0 }; }), error: null };
      if (name === 'admin_correct_result') { if (String(args.p_reason || '').trim().length < 5) return er('22023', 'reason_required'); var e3 = exam(args.p_exam); if (!e3) return er('P0002', 'exam_not_found', 404);
        var r3 = d.exres.filter(function (x) { return x.exam_id === args.p_exam && x.student_id === args.p_student; })[0]; if (!r3) return er('P0002', 'result_not_found', 404); var ns = Number(args.p_new_score); if (!(ns >= 0 && ns <= e3.total_marks)) return er('22003', 'score_out_of_range');
        var pct = Math.round(10000 * ns / e3.total_marks) / 100; d.excorr.push({ exam_id: e3.id, student_id: r3.student_id, admin_id: me, reason: String(args.p_reason).trim(), previous_score: r3.score, previous_percentage: r3.percentage, previous_passed: r3.passed, new_score: ns, new_percentage: pct, new_passed: pct >= e3.pass_mark, created_at: new Date().toISOString() });
        Object.assign(r3, { score: ns, percentage: pct, passed: pct >= e3.pass_mark, corrected: true }); exAudit(d, me, 'result_corrected', e3.id, { student: r3.student_id }); save(d); return { data: null, error: null }; }
      if (name === 'admin_result_corrections') return { data: d.excorr.filter(function (c) { return c.exam_id === args.p_exam; }).map(function (c) { var p = myProfile(d, c.student_id) || {}, a = d.admins.filter(function (x) { return x.id === c.admin_id; })[0] || {}; return { student_name: p.full_name, email: p.email, admin: a.full_name || a.email, reason: c.reason, previous_score: c.previous_score, new_score: c.new_score, previous_passed: c.previous_passed, new_passed: c.new_passed, at: c.created_at }; }), error: null };
      return nf();
    }
    if (!me || !ap) return nf();
    d.exatt.forEach(function (a) { if (a.student_id === me) exFinalize(d, a); });
    if (name === 'my_exams') return { data: d.exams.filter(function (e) { return exEligible(d, e, me, true); }).map(function (e) {
      var mine = d.exatt.filter(function (a) { return a.exam_id === e.id && a.student_id === me; }), open = mine.filter(function (a) { return a.status === 'in_progress'; })[0], extra = d.exextra.filter(function (x) { return x.exam_id === e.id && x.student_id === me; })[0];
      return { id: e.id, title: e.title, description: e.description, instructions: e.instructions, status: e.status, start_at: e.start_at, end_at: e.end_at, late_window_enabled: e.late_window_enabled, late_window_hours: e.late_window_hours,
        late_end_at: e.late_window_enabled ? new Date(T(e.end_at) + e.late_window_hours * 3600000).toISOString() : null, duration_minutes: e.duration_minutes, total_marks: e.total_marks, pass_mark: e.pass_mark, release_at: e.release_at,
        question_count: d.examcourses.filter(function (x) { return x.exam_id === e.id; }).reduce(function (m, x) { return m + x.question_count; }, 0), courses: d.examcourses.filter(function (x) { return x.exam_id === e.id; }).map(function (x) { return (d.courses.filter(function (c) { return c.id === x.course_id; })[0] || {}).code; }).sort(),
        server_now: new Date().toISOString(), phase: exPhase(e), attempts_used: mine.length, attempts_allowed: e.max_attempts + (extra ? extra.extra : 0), open_attempt: open ? open.id : null, submitted: mine.some(function (a) { return a.status !== 'in_progress'; }) }; }), error: null };
    if (name === 'my_exam_results') return { data: d.exres.filter(function (r) { return r.student_id === me && exReleased(exam(r.exam_id)); }).map(function (r) { var e = exam(r.exam_id);
      return { exam_id: e.id, title: e.title, exam_date: e.start_at, released_at: e.release_at, courses: d.examcourses.filter(function (x) { return x.exam_id === e.id; }).map(function (x) { return (d.courses.filter(function (c) { return c.id === x.course_id; })[0] || {}).code; }).sort(), total_marks: e.total_marks, pass_mark: e.pass_mark,
        score: r.score, percentage: r.percentage, correct: r.correct, total_questions: r.total, passed: r.passed, status: r.passed ? 'PASS' : 'FAIL', scoring_rule: e.scoring_rule, attempts_count: r.attempts_count, review_enabled: e.show_review,
        history: d.exatt.filter(function (a) { return a.exam_id === e.id && a.student_id === me && a.status !== 'in_progress'; }).sort(function (x, y) { return x.attempt_no - y.attempt_no; }).map(function (a) { return { attempt_id: a.id, attempt_no: a.attempt_no, submitted_at: a.submitted_at, score: a.score, percentage: a.percentage, passed: a.passed }; }) }; }), error: null };
    if (name === 'start_exam') {
      var e6 = exam(args.p_exam); if (!e6 || !exEligible(d, e6, me)) return er('42501', 'exam_not_available', 403);
      var open6 = d.exatt.filter(function (a) { return a.exam_id === e6.id && a.student_id === me && a.status === 'in_progress'; })[0]; if (open6) return { data: Object.assign(exView(d, open6), { resumed: true }), error: null };
      var ph = exPhase(e6); if (ph === 'before') return er('55000', 'exam_not_started', 409); if (ph === 'closed') return er('55000', 'exam_closed', 409);
      var used = d.exatt.filter(function (a) { return a.exam_id === e6.id && a.student_id === me; }).length, ex6 = d.exextra.filter(function (x) { return x.exam_id === e6.id && x.student_id === me; })[0]; if (used >= e6.max_attempts + (ex6 ? ex6.extra : 0)) return er('55000', 'attempts_exhausted', 409);
      var dl = Math.min(Date.now() + e6.duration_minutes * 60000, ph === 'main' ? T(e6.end_at) : T(e6.end_at) + e6.late_window_hours * 3600000), prof = myProfile(d, me), picked = [];
      d.examcourses.filter(function (x) { return x.exam_id === e6.id; }).forEach(function (ec) { picked = picked.concat(cbtShuffle(exPool(d, ec.course_id, prof)).slice(0, ec.question_count)); });
      if (!picked.length) return er('P0002', 'no_questions', 404); if (e6.shuffle_questions) picked = cbtShuffle(picked);
      d.n++; var a6 = { id: 'ea-' + d.n, exam_id: e6.id, student_id: me, attempt_no: used + 1, window_used: ph, started_at: new Date().toISOString(), deadline: new Date(dl).toISOString(), submitted_at: null, status: 'in_progress', total: null, correct: null, score: null, percentage: null, passed: null, focus_losses: 0 }; d.exatt.push(a6);
      picked.forEach(function (q, i) { var os = d.qopts.filter(function (o) { return o.question_id === q.id; }).sort(function (x, y) { return x.position - y.position; }).map(function (o) { return o.id; });
        d.exaq.push({ attempt_id: a6.id, question_id: q.id, position: i + 1, option_order: e6.shuffle_options ? cbtShuffle(os) : os, snapshot: cbtSnap(d, q), selected_option_id: null, marked_review: false, answered_at: null, is_correct: null }); });
      save(d); return { data: exView(d, a6), error: null }; }
    if (name === 'exam_focus_lost') { var af = d.exatt.filter(function (a) { return a.id === args.p_attempt && a.student_id === me && a.status === 'in_progress'; })[0]; if (af) { af.focus_losses = (af.focus_losses || 0) + 1; save(d); } return { data: null, error: null }; }
    var key = name === 'get_exam_review' ? args.p_attempt : (args.p_attempt || args.p_id), a = d.exatt.filter(function (x) { return x.id === key && x.student_id === me; })[0]; if (!a) return er('P0002', 'attempt_not_found', 404);
    if (name === 'get_exam_attempt') return { data: exView(d, a), error: null };
    if (name === 'get_exam_review') { var e7 = exam(a.exam_id); if (a.status === 'in_progress' || !exReleased(e7)) return er('55000', 'results_not_released', 409); if (!e7.show_review) return er('42501', 'review_not_enabled', 403);
      return { data: { attempt_id: a.id, title: e7.title, score: a.score, percentage: a.percentage, questions: d.exaq.filter(function (x) { return x.attempt_id === a.id; }).sort(function (x, y) { return x.position - y.position; }).map(function (x) { return { position: x.position, text: x.snapshot.question_text, explanation: x.snapshot.explanation, selected_option_id: x.selected_option_id, is_correct: x.is_correct,
        options: x.option_order.map(function (id) { var o = x.snapshot.options.filter(function (y) { return y.id === id; })[0]; return { id: o.id, label: o.label, is_correct: o.is_correct }; }) }; }) }, error: null }; }
    if (name === 'submit_exam') { if (a.status === 'in_progress') { exGrade(d, a, 'submitted'); save(d); } return { data: exView(d, a), error: null }; }
    if (a.status !== 'in_progress') return { data: { ok: false, closed: true, status: a.status }, error: null };
    var qrow = d.exaq.filter(function (x) { return x.attempt_id === a.id && x.question_id === args.p_question; })[0]; if (!qrow) return er('22023', 'question_not_in_attempt');
    if (name === 'clear_exam_answer') { qrow.selected_option_id = null; qrow.answered_at = null; save(d); return { data: { ok: true }, error: null }; }
    if (args.p_option && qrow.option_order.indexOf(args.p_option) < 0) return er('22023', 'invalid_option');
    if (args.p_option) { qrow.selected_option_id = args.p_option; qrow.answered_at = new Date().toISOString(); } if (args.p_marked != null) qrow.marked_review = args.p_marked; save(d);
    return { data: { ok: true, server_now: new Date().toISOString(), deadline: a.deadline }, error: null };
  }
  function exRun(self, d, me, adm) {
    exInit(d); var t = self.t, denied = { data: null, error: err('42501', 'permission denied for table ' + t, 403) };
    var key = { exams: 'exams', exam_courses: 'examcourses', exam_eligibility: 'exelig', exam_extra_attempts: 'exextra', exam_attempts: 'exatt', exam_attempt_questions: 'exaq', exam_audit_log: 'exaudit', exam_results: 'exres', result_corrections: 'excorr' }[t];
    if (!me) return denied; if (self.op !== 'select') return denied;
    var rows = adm ? d[key].slice() : [];
    self.f.forEach(function (x) { rows = rows.filter(function (r) { return r[x[0]] === x[1]; }); }); self.inf.forEach(function (x) { rows = rows.filter(function (r) { return x[1].indexOf(r[x[0]]) > -1; }); });
    if (self.ord) { var c = self.ord[0], asc = self.ord[1]; rows = rows.slice().sort(function (a, b) { return (a[c] > b[c] ? 1 : a[c] < b[c] ? -1 : 0) * (asc ? 1 : -1); }); }
    var total = rows.length; if (self.rng) rows = rows.slice(self.rng[0], self.rng[1] + 1); if (self.head) return { data: null, count: total, error: null };
    var out = { count: self.cnt ? total : null, error: null, data: rows.map(function (r) { return Object.assign({}, r); }) }; if (self.one) out.data = out.data[0] || null; return out;
  }

  var P6T = ['programmes', 'academic_levels', 'semesters', 'programme_attachments', 'academic_audit_log'];
  function seed6(d) {
    if (d.programmes) return d;
    d.programmes = []; d.levels = []; d.semesters = []; d.attachments = []; d.audit6 = [];
    function dep(slug) { return d.depts.filter(function (x) { return x.slug === slug; })[0].id; }
    function prog(id, dslug, slug, name, so, verified, src) { d.programmes.push({ id: id, department_id: dep(dslug), slug: slug, name: name, description: null, duration_years: verified ? 2 : null, verification_status: verified ? 'verified' : 'pending', source_name: src || null, source_url: null, verification_notes: verified ? null : 'Official structure still to be verified.', verified_at: verified ? '2026-01-01T00:00:00Z' : null, status: 'published', sort_order: so }); }
    prog('pr-nd', 'general-nursing', 'nd-nursing', 'ND Nursing', 10, true, 'NBTE ND curriculum 2018');
    prog('pr-hnd', 'general-nursing', 'hnd-nursing', 'HND Nursing', 20, true, 'NBTE HND curriculum 2018');
    prog('pr-cn', 'community-nursing', 'community-nursing', 'Community Nursing', 10, false);
    prog('pr-bm', 'midwifery', 'basic-midwifery', 'Basic Midwifery', 10, false);
    prog('pr-ncm', 'midwifery', 'nd-community-midwifery', 'ND Community Midwifery', 20, false);
    [['pr-nd', 'ND'], ['pr-hnd', 'HND']].forEach(function (x) { ['I', 'II'].forEach(function (r, i) {
      var lid = 'lv-' + x[0].slice(3) + '-' + r; d.levels.push({ id: lid, programme_id: x[0], code: x[1] + ' ' + r, name: x[1] + ' ' + r, sort_order: i + 1 });
      [1, 2].forEach(function (n) { d.semesters.push({ id: 'sm-' + lid.slice(3) + '-' + n, level_id: lid, number: n, name: n === 1 ? 'First Semester' : 'Second Semester' }); }); }); });
    d.attachments.push({ id: 'at1', programme_id: 'pr-hnd', after_level_id: 'lv-hnd-II', name: 'Supervised clinical attachment', duration_text: 'One year (per NBTE HND Nursing curriculum 2018)', source_note: null });
    return d;
  }
  function progOf(d, id) { return d.programmes.filter(function (p) { return p.id === id; })[0]; }
  function lvlsOf(d, pid) { return d.levels.filter(function (l) { return l.programme_id === pid; }); }
  function semsOf(d, lid) { return d.semesters.filter(function (x) { return x.level_id === lid; }); }
  /* mirrors private.resolve_placement: returns {programme_id, level_id, semester_id} or an error code string */
  function resolve6(d, dept, pid, lid, sid) {
    if (!pid) return (lid || sid) ? 'invalid_academic_selection' : { programme_id: null, level_id: null, semester_id: null };
    var pr = progOf(d, pid);
    if (!pr || pr.department_id !== dept || pr.status !== 'published') return 'invalid_programme';
    if (pr.verification_status === 'pending') return (lid || sid) ? 'programme_pending_no_structure' : { programme_id: pid, level_id: null, semester_id: null };
    var l = lid && lvlsOf(d, pid).filter(function (x) { return x.id === lid; })[0], sm = l && sid && semsOf(d, lid).filter(function (x) { return x.id === sid; })[0];
    if (!l || !sm) return 'invalid_academic_selection';
    return { programme_id: pid, level_id: lid, semester_id: sid };
  }
  function structOf(d, p, hidePending) {
    var verified = p.verification_status === 'verified';
    return (verified || !hidePending) ? lvlsOf(d, p.id).sort(function (a, b) { return a.sort_order - b.sort_order; }).map(function (l) { return { id: l.id, code: l.code, name: l.name, sort_order: l.sort_order, semesters: semsOf(d, l.id).sort(function (a, b) { return a.number - b.number; }).map(function (x) { return { id: x.id, number: x.number, name: x.name }; }) }; }) : [];
  }
  function audit6(d, table, action, id) { d.audit6.push({ id: d.audit6.length + 1, table_name: table, action: action, row_id: id, created_at: new Date().toISOString() }); }
  function p6Run(self, d, me, adm) {
    var t = self.t, denied = { data: null, error: err('42501', 'permission denied for table ' + t, 403) }, key = { programmes: 'programmes', academic_levels: 'levels', semesters: 'semesters', programme_attachments: 'attachments', academic_audit_log: 'audit6' }[t];
    if (!me) return denied;
    if (t === 'academic_audit_log' && self.op !== 'select') return denied;
    var rows = adm ? d[key].slice() : [];
    self.f.forEach(function (x) { rows = rows.filter(function (r) { if (x[0] === 'books.kind') { var bb = d.books.filter(function (y) { return y.id === r.book_id; })[0]; return bb && (bb.kind || 'book') === x[1]; } return (x[0] === 'kind' ? (r.kind || 'book') : r[x[0]]) === x[1]; }); });
    if (self.op === 'insert') {
      if (!adm) return { data: null, error: err('42501', 'new row violates row-level security policy for table "' + t + '"', 403) };
      var row = Object.assign({}, self.payload); d.n++; row.id = 'p6-' + d.n;
      if (t === 'programmes') {
        if (d.programmes.some(function (x) { return x.slug === row.slug; }) || d.programmes.some(function (x) { return x.department_id === row.department_id && x.name.toLowerCase() === String(row.name).toLowerCase(); })) return { data: null, error: err('23505', 'duplicate key value', 409) };
        if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(row.slug || '')) return { data: null, error: err('23514', 'check constraint') };
        if (row.verification_status === 'verified') return { data: null, error: err('23514', 'verified_needs_levels') };
        row = Object.assign({ description: null, duration_years: null, verification_status: 'pending', source_name: null, source_url: null, verification_notes: null, verified_at: null, status: 'draft', sort_order: 0 }, row);
      } else if (t === 'academic_levels') {
        var pr = progOf(d, row.programme_id); if (pr && pr.verification_status === 'verified') return { data: null, error: err('55000', 'programme_verified_locked', 409) };
        if (lvlsOf(d, row.programme_id).some(function (l) { return l.code.toLowerCase() === String(row.code).toLowerCase(); })) return { data: null, error: err('23505', 'duplicate key value', 409) };
      } else if (t === 'semesters') {
        var lv = d.levels.filter(function (l) { return l.id === row.level_id; })[0], pr2 = lv && progOf(d, lv.programme_id);
        if (!lv) return { data: null, error: err('23503', 'foreign key', 409) };
        if (pr2.verification_status === 'verified') return { data: null, error: err('55000', 'programme_verified_locked', 409) };
        if (semsOf(d, lv.id).some(function (x) { return x.number === row.number; })) return { data: null, error: err('23505', 'duplicate key value', 409) };
      }
      d[key].push(row); audit6(d, t, 'INSERT', row.id); save(d); rows = [row];
    } else if (self.op === 'update') {
      var bad = { programmes: ['verified_at', 'verified_by', 'department_id', 'slug', 'id'], academic_levels: ['programme_id', 'id'], semesters: ['level_id', 'id'], programme_attachments: ['programme_id', 'id'] }[t] || [];
      if (Object.keys(self.payload).some(function (k) { return bad.indexOf(k) > -1; })) return denied;
      rows.forEach(function (r) {
        if (t === 'programmes' && self.payload.verification_status === 'verified') {
          var L = lvlsOf(d, r.id); if (!L.length) { self._e = err('23514', 'verified_needs_levels'); return; }
          if (L.some(function (l) { return !semsOf(d, l.id).length; })) { self._e = err('23514', 'verified_needs_semesters'); return; }
        }
        Object.assign(r, self.payload);
        if (t === 'programmes') r.verified_at = r.verification_status === 'verified' ? (r.verified_at || new Date().toISOString()) : null;
        audit6(d, t, 'UPDATE', r.id);
      });
      if (self._e) return { data: null, error: self._e };
      save(d);
    } else if (self.op === 'delete') {
      var gone = [];
      for (var i = 0; i < rows.length; i++) {
        var r = rows[i];
        if (t === 'programmes' && (lvlsOf(d, r.id).length || d.profiles.some(function (x) { return x.programme_id === r.id; }) || d.courses.some(function (x) { return x.programme_id === r.id; }))) return { data: null, error: err('23503', 'violates foreign key constraint', 409) };
        if (t === 'academic_levels') { var pp = progOf(d, r.programme_id); if (pp.verification_status === 'verified') return { data: null, error: err('55000', 'programme_verified_locked', 409) }; if (semsOf(d, r.id).length || d.profiles.some(function (x) { return x.level_id === r.id; })) return { data: null, error: err('23503', 'violates foreign key constraint', 409) }; }
        if (t === 'semesters') { var lv3 = d.levels.filter(function (l) { return l.id === r.level_id; })[0]; if (progOf(d, lv3.programme_id).verification_status === 'verified') return { data: null, error: err('55000', 'programme_verified_locked', 409) }; if (d.profiles.some(function (x) { return x.semester_id === r.id; })) return { data: null, error: err('23503', 'violates foreign key constraint', 409) }; }
        gone.push(r);
      }
      d[key] = d[key].filter(function (x) { return gone.indexOf(x) < 0; }); gone.forEach(function (g) { audit6(d, t, 'DELETE', g.id); }); save(d);
      if (!self.ret) return { data: null, error: null };
    }
    if (self.ord) { var c = self.ord[0], asc = self.ord[1]; rows = rows.slice().sort(function (a, b) { return (a[c] > b[c] ? 1 : a[c] < b[c] ? -1 : 0) * (asc ? 1 : -1); }); }
    if (self.lim != null) rows = rows.slice(0, self.lim);
    if (self.head) return { data: null, count: rows.length, error: null };
    var out = { count: null, error: null };
    if (self.one) out.data = rows[0] || null; else out.data = rows.map(function (x) { return Object.assign({}, x); });
    return out;
  }
  function placementRpc(name, args, d, me, er) {
    var prof = me && myProfile(d, me);
    if (name === 'programme_catalog') {
      var cat = d.programmes.filter(function (p) { return p.status === 'published'; }).map(function (p) { var dp = d.depts.filter(function (x) { return x.id === p.department_id; })[0]; return { id: p.id, slug: p.slug, name: p.name, department: dp.slug, verification_status: p.verification_status, duration_years: p.duration_years, levels: structOf(d, p, true) }; });
      return { data: cat, error: null };
    }
    if (!me) return er('42501', 'not_authenticated', 403);
    if (name === 'my_academic_profile') {
      var pr = prof && prof.programme_id && progOf(d, prof.programme_id), l = prof && prof.level_id && d.levels.filter(function (x) { return x.id === prof.level_id; })[0], sm = prof && prof.semester_id && d.semesters.filter(function (x) { return x.id === prof.semester_id; })[0];
      return { data: { programme_id: prof ? prof.programme_id || null : null, level_id: prof ? prof.level_id || null : null, semester_id: prof ? prof.semester_id || null : null, programme: pr ? pr.name : null, verification_status: pr ? pr.verification_status : null, level: l ? l.name : null, semester: sm ? sm.name : null, complete: !!(pr && (pr.verification_status === 'pending' || sm)) }, error: null };
    }
    if (name === 'set_my_academic_profile') {
      if (!activeStudent(d, me)) return er('42501', 'not_authorized', 403);
      if (prof.programme_id && args.p_programme !== prof.programme_id) return er('42501', 'programme_change_admin_only', 403);
      if (!args.p_programme) return er('22023', 'invalid_programme', 400);
      var rs = resolve6(d, prof.department_id, args.p_programme, args.p_level, args.p_semester); if (typeof rs === 'string') return er('22023', rs, 400);
      Object.assign(prof, rs); prof.academic_updated_at = new Date().toISOString(); save(d); return placementRpc('my_academic_profile', {}, d, me, er);
    }
    if (name === 'admin_set_student_academic') {
      if (!isAdmin(d)) return er('42501', 'not_authorized', 403);
      var st = d.profiles.filter(function (x) { return x.id === args.p_student; })[0]; if (!st) return er('P0002', 'student_not_found', 404);
      if (!d.depts.some(function (x) { return x.id === args.p_department && x.is_active; })) return er('22023', 'invalid_department', 400);
      var r2 = resolve6(d, args.p_department, args.p_programme, args.p_level, args.p_semester); if (typeof r2 === 'string') return er('22023', r2, 400);
      st.department_id = args.p_department; Object.assign(st, r2); audit6(d, 'profiles', 'ADMIN_SET_PLACEMENT', st.id); save(d); return { data: { ok: true }, error: null };
    }
    if (name === 'admin_programme_catalog') {
      if (!isAdmin(d)) return er('42501', 'not_authorized', 403);
      return { data: d.programmes.map(function (p) { var dp = d.depts.filter(function (x) { return x.id === p.department_id; })[0]; return Object.assign({}, p, { department: dp.name, department_slug: dp.slug, student_count: d.profiles.filter(function (x) { return x.programme_id === p.id; }).length, course_count: d.courses.filter(function (x) { return x.programme_id === p.id; }).length, attachments: d.attachments.filter(function (a) { return a.programme_id === p.id; }), levels: structOf(d, p, false) }); }), error: null };
    }
    return null;
  }
  // ===== Event Center E1 (mirrors migration 0023) =====
  var EC_RPC = ['admin_save_event', 'admin_set_event_host', 'admin_start_event', 'admin_end_event', 'admin_cancel_event', 'admin_set_event_history', 'admin_events', 'admin_event_overview', 'admin_event_hosts', 'admin_event_audit', 'my_events', 'my_event', 'event_history'];
  function ecRpc(name, args, d, me, er) {
    if (EC_RPC.indexOf(name) < 0) return null;
    d.events = d.events || []; d.evaudit = d.evaudit || []; var adm = isAdmin(d), stu = activeStudent(d, me), nf = function () { return er('42501', 'not_authorized', 403); };
    function audit(a, id, det) { d.evaudit.push({ id: d.evaudit.length + 1, admin_id: me, action: a, event_id: id, detail: det || {}, created_at: new Date().toISOString() }); }
    function adminName(id) { var a = d.admins.filter(function (x) { return x.id === id; })[0]; return a ? a.full_name : null; }
    function elig(e, uid) { var p = d.profiles.filter(function (x) { return x.id === uid; })[0]; return !!p && p.account_status === 'active' && (!e.department_id || e.department_id === p.department_id) && (!e.programme_id || e.programme_id === p.programme_id) && (!e.level_id || e.level_id === p.level_id); }
    function nm(list, id) { var x = (list || []).filter(function (y) { return y.id === id; })[0]; return x ? x.name : null; }
    function js(e, isAdm) {
      var o = { id: e.id, title: e.title, description: e.description, starts_at: e.starts_at, expected_end_at: e.expected_end_at, banner_theme: e.banner_theme, status: e.status, started_at: e.started_at, ended_at: e.ended_at, host_name: adminName(e.host_id), department_id: e.department_id, programme_id: e.programme_id, level_id: e.level_id, department_name: nm(d.depts, e.department_id), programme_name: nm(d.programmes, e.programme_id), level_name: nm(d.levels, e.level_id), participant_cap: e.participant_cap, chat_enabled: e.chat_enabled };
      if (isAdm) Object.assign(o, { host_id: e.host_id, created_by: e.created_by, created_by_name: adminName(e.created_by), chat_retention_days: e.chat_retention_days, cancelled_at: e.cancelled_at, cancel_reason: e.cancel_reason, history_published: e.history_published, history_note: e.history_note, updated_at: e.updated_at, eligible_count: d.profiles.filter(function (p) { return elig(e, p.id); }).length });
      else if (e.status === 'cancelled') o.cancelled_at = e.cancelled_at; else if (e.status === 'ended') o.history_note = e.history_note;
      return o;
    }
    function find(id) { return d.events.filter(function (x) { return x.id === id; })[0]; }
    function done(v) { save(d); return { data: v === undefined ? null : v, error: null }; }
    if (name.indexOf('admin_') === 0 && !adm) return nf();
    if (name === 'admin_save_event') {
      var p = args.p || {}, e = p.id ? find(p.id) : null; if (p.id && !e) return er('P0002', 'event_not_found', 404); if (e && (e.status === 'ended' || e.status === 'cancelled')) return er('55000', 'event_not_editable', 409);
      var has = function (k) { return Object.prototype.hasOwnProperty.call(p, k); }, g = function (k, dflt) { return has(k) ? p[k] : (e ? e[k] : dflt); };
      var v = { title: has('title') ? String(p.title || '').trim() : (e ? e.title : ''), description: has('description') ? (p.description || '') : (e ? e.description : ''), starts_at: g('starts_at', null), expected_end_at: g('expected_end_at', null) || null, banner_theme: g('banner_theme', 'navy'),
        department_id: g('department_id', null) || null, programme_id: g('programme_id', null) || null, level_id: g('level_id', null) || null, host_id: has('host_id') ? p.host_id : (e ? e.host_id : me), chat_enabled: g('chat_enabled', false), participant_cap: g('participant_cap', 150), chat_retention_days: g('chat_retention_days', 90) };
      if (!v.starts_at) return er('22023', 'ev_start_required', 400);
      if (v.host_id && !d.admins.some(function (a) { return a.id === v.host_id && a.is_active; })) return er('22023', 'invalid_host', 400);
      if (v.programme_id && !d.programmes.some(function (x) { return x.id === v.programme_id && x.department_id === v.department_id; })) return er('22023', 'invalid_restriction', 400);
      if (v.level_id && !d.levels.some(function (x) { return x.id === v.level_id && x.programme_id === v.programme_id; })) return er('22023', 'invalid_restriction', 400);
      if (e && e.status === 'live') ['title', 'starts_at', 'banner_theme', 'department_id', 'programme_id', 'level_id'].forEach(function (k) { v[k] = e[k]; });
      if (v.title.length < 3 || v.title.length > 150) return er('23514', 'ev_title_len', 400);
      if (v.expected_end_at && T(v.expected_end_at) <= T(v.starts_at)) return er('23514', 'ev_end_after', 400);
      if (v.participant_cap < 1 || v.participant_cap > 200) return er('23514', 'ev_cap', 400);
      if (['navy', 'gold', 'emerald', 'royal'].indexOf(v.banner_theme) < 0) return er('23514', 'ev_theme', 400);
      if (!e) { e = Object.assign({ id: 'ev' + (d.events.length + 1) + '-' + Date.now(), status: 'scheduled', started_at: null, ended_at: null, cancelled_at: null, cancel_reason: null, history_published: false, history_note: null, created_by: me, created_at: new Date().toISOString() }, v); d.events.push(e); audit('event_created', e.id, { title: v.title }); }
      else { Object.assign(e, v, { updated_at: new Date().toISOString() }); audit('event_updated', e.id, { status: e.status }); }
      return done(e.id);
    }
    if (name === 'admin_set_event_host') {
      var h = find(args.p_event); if (!h) return er('P0002', 'event_not_found', 404); if (h.status === 'ended' || h.status === 'cancelled') return er('55000', 'event_not_editable', 409);
      if (!args.p_host || !d.admins.some(function (a) { return a.id === args.p_host && a.is_active; })) return er('22023', 'invalid_host', 400);
      audit('event_host_set', h.id, { previous_host: h.host_id, host: args.p_host }); h.host_id = args.p_host; return done();
    }
    if (name === 'admin_start_event' || name === 'admin_end_event') {
      var s = find(args.p_event); if (!s) return er('P0002', 'event_not_found', 404); var from = name === 'admin_start_event' ? 'scheduled' : 'live'; if (s.status !== from) return er('55000', 'event_bad_state', 409);
      if (from === 'scheduled') { s.status = 'live'; s.started_at = new Date().toISOString(); audit('event_started', s.id); } else { s.status = 'ended'; s.ended_at = new Date().toISOString(); s.chat_enabled = false; audit('event_ended', s.id); } return done();
    }
    if (name === 'admin_cancel_event') {
      var r = String(args.p_reason || '').trim(); if (r.length < 5 || r.length > 500) return er('22023', 'reason_required', 400);
      var c = find(args.p_event); if (!c) return er('P0002', 'event_not_found', 404); if (c.status !== 'scheduled') return er('55000', 'event_bad_state', 409);
      c.status = 'cancelled'; c.cancelled_at = new Date().toISOString(); c.cancel_reason = r; c.chat_enabled = false; audit('event_cancelled', c.id, { reason: r }); return done();
    }
    if (name === 'admin_set_event_history') {
      var q = find(args.p_event); if (!q) return er('P0002', 'event_not_found', 404); if (q.status !== 'ended') return er('55000', 'event_not_ended', 409);
      var note = String(args.p_note || '').trim() || null; if (note && note.length > 2000) return er('22023', 'ev_note_len', 400);
      q.history_published = !!args.p_published; q.history_note = note; audit(q.history_published ? 'history_published' : 'history_hidden', q.id); return done();
    }
    if (name === 'admin_events') return { data: d.events.filter(function (x) { return !args.p_status || x.status === args.p_status; }).sort(function (a, b) { var o = { live: 0, scheduled: 1 }; var oa = o[a.status] != null ? o[a.status] : 2, ob = o[b.status] != null ? o[b.status] : 2; return oa - ob || (oa < 2 ? T(a.starts_at) - T(b.starts_at) : T(b.starts_at) - T(a.starts_at)); }).map(function (x) { return js(x, true); }), error: null };
    if (name === 'admin_event_overview') { var cnt = function (s) { return d.events.filter(function (x) { return x.status === s; }).length; }; return { data: { scheduled: cnt('scheduled'), live: cnt('live'), ended: cnt('ended'), cancelled: cnt('cancelled'), active_students: d.profiles.filter(function (p) { return p.account_status === 'active'; }).length }, error: null }; }
    if (name === 'admin_event_hosts') return { data: d.admins.filter(function (a) { return a.is_active; }).map(function (a) { return { id: a.id, full_name: a.full_name }; }), error: null };
    if (name === 'admin_event_audit') return { data: d.evaudit.slice().reverse().filter(function (l) { return !args.p_event || l.event_id === args.p_event; }).slice(0, args.p_limit || 100).map(function (l) { var ev = find(l.event_id); return Object.assign({}, l, { admin_name: adminName(l.admin_id), event_title: ev ? ev.title : null }); }), error: null };
    if (!stu) return nf();
    var mine = function (e) { return elig(e, me); };
    if (name === 'my_events') {
      var by = function (s, f) { return d.events.filter(function (x) { return x.status === s && mine(x) && (!f || f(x)); }).map(function (x) { return js(x, false); }); };
      return { data: { live: by('live'), upcoming: by('scheduled').sort(function (a, b) { return T(a.starts_at) - T(b.starts_at); }), cancelled: by('cancelled', function (x) { return Date.now() - T(x.cancelled_at) < 30 * 86400000; }), server_time: new Date().toISOString() }, error: null };
    }
    if (name === 'my_event') { var m1 = find(args.p_event); if (!m1 || !mine(m1) || (m1.status === 'ended' && !m1.history_published)) return er('P0002', 'event_not_found', 404); return { data: Object.assign(js(m1, false), { server_time: new Date().toISOString() }), error: null }; }
    if (name === 'event_history') return { data: d.events.filter(function (x) { return x.status === 'ended' && x.history_published && mine(x); }).sort(function (a, b) { return T(b.ended_at) - T(a.ended_at); }).map(function (x) { return js(x, false); }), error: null };
    return null;
  }
  // ===== Stage 3: certificates, verification, Hall of Fame (mirrors migrations 0019 / 0020) =====
  var C3_RPC = ['admin_set_exam_certificate', 'admin_issue_certificates', 'admin_revoke_certificate', 'admin_reissue_certificate', 'admin_certificates', 'admin_get_certificate', 'admin_certificate_overview', 'admin_certificate_audit', 'admin_verification_records',
    'my_certificates', 'get_my_certificate', 'verify_certificate', 'hall_of_fame', 'admin_set_exam_hof', 'admin_hall_of_fame_preview', 'admin_set_hof_profile', 'admin_hof_overview'];
  function hex(n) { var s = ''; while (s.length < n) s += Math.floor(Math.random() * 16).toString(16); return s; }
  function c3Check(d, e, sid) {
    if (!e) return 'exam_not_found'; if (!e.certificate_enabled) return 'certificates_disabled'; if (!exReleased(e)) return 'results_not_released';
    var r = d.exres.filter(function (x) { return x.exam_id === e.id && x.student_id === sid; })[0]; if (!r || !r.attempt_id) return 'not_completed'; if (!r.passed) return 'not_passed';
    if (r.percentage < (e.certificate_min_percentage == null ? e.pass_mark : e.certificate_min_percentage)) return 'below_minimum';
    var p = myProfile(d, sid); if (!p || p.account_status !== 'active') return 'student_inactive'; return 'ok';
  }
  function c3Audit(d, me, action, cert, exam, student, detail) { d.certaudit.push({ id: d.certaudit.length + 1, admin_id: me, action: action, certificate_id: cert, exam_id: exam, student_id: student, detail: detail || {}, created_at: new Date().toISOString() }); }
  function c3Issue(d, me, e, sid, ver, from) {
    var p = myProfile(d, sid), r = d.exres.filter(function (x) { return x.exam_id === e.id && x.student_id === sid; })[0], pg = (d.programmes || []).filter(function (x) { return x.id === (p.programme_id || e.programme_id); })[0], dp = d.depts.filter(function (x) { return x.id === p.department_id; })[0];
    d.n++; var no = 'NPA-' + new Date().getFullYear() + '-' + hex(10).toUpperCase(), c = { id: 'c3-' + d.n, certificate_no: no, verification_token: hex(64), exam_id: e.id, student_id: sid, version: ver, status: 'valid', student_name: p.full_name, exam_title: e.title,
      programme_name: pg ? pg.name : null, department_name: dp ? dp.name : null, exam_date: e.start_at, score: r.score, total_marks: e.total_marks, percentage: r.percentage, result_label: 'PASSED', issued_at: new Date().toISOString(), issued_by: me, revoked_at: null, revoked_by: null, revoke_reason: null, reissued_from: from || null };
    d.certs.push(c); return c;
  }
  function adminName(d, id) { var a = d.admins.filter(function (x) { return x.id === id; })[0]; return a ? (a.full_name || a.email) : null; }
  function hofRank(d, e) {
    var rows = d.exres.filter(function (r) { var p = myProfile(d, r.student_id), h = d.hofprof.filter(function (x) { return x.student_id === r.student_id; })[0]; return r.exam_id === e.id && r.passed && r.attempt_id && p && p.account_status === 'active' && !(h && h.hidden); })
      .sort(function (a, b) { return b.score - a.score; });
    return rows.map(function (r) { var p = myProfile(d, r.student_id), h = d.hofprof.filter(function (x) { return x.student_id === r.student_id; })[0], pg = (d.programmes || []).filter(function (x) { return x.id === (p.programme_id || e.programme_id); })[0], dp = d.depts.filter(function (x) { return x.id === p.department_id; })[0], lv = (d.levels || []).filter(function (x) { return x.id === p.level_id; })[0];
      return { pos: 1 + rows.filter(function (o) { return o.score > r.score; }).length, student_id: r.student_id, score: r.score, percentage: r.percentage, full_name: p.full_name, display_name: h ? h.display_name : null, programme_name: pg ? pg.name : null, department_name: dp ? dp.name : null, level_name: lv ? lv.name : null,
        level_id: p.level_id, programme_id: p.programme_id || e.programme_id, department_id: p.department_id, anon_id: 'Student ' + (r.student_id + e.id).split('').reduce(function (a, c) { return (a * 31 + c.charCodeAt(0)) >>> 0; }, 7).toString(16).toUpperCase().padStart(8, '0').slice(0, 8) }; })
      .filter(function (x) { return x.pos <= e.hof_top_n; });
  }
  function hofName(e, q) { return e.hof_name_mode === 'full' ? q.full_name : e.hof_name_mode === 'display' ? (q.display_name || q.anon_id) : q.anon_id; }
  function c3Rpc(name, args, d, me, er) {
    if (C3_RPC.indexOf(name) < 0) return null;
    exInit(d); ['certs', 'certaudit', 'certvlog', 'hofprof'].forEach(function (k) { d[k] = d[k] || []; }); var adm = isAdmin(d), nf = function () { return er('42501', 'not_authorized', 403); }, e;
    function exam(id) { return d.exams.filter(function (x) { return x.id === id; })[0]; }
    if (name === 'verify_certificate') {
      var tok = String(args.p_token == null ? '' : args.p_token).trim().toLowerCase(); if (!/^[0-9a-f]{64}$/.test(tok)) return { data: { status: 'invalid' }, error: null };
      var c = d.certs.filter(function (x) { return x.verification_token === tok; })[0]; if (!c) return { data: { status: 'invalid' }, error: null };
      if (!d.certvlog.some(function (l) { return l.certificate_id === c.id && Date.now() - T(l.checked_at) < 60000; })) { d.certvlog.push({ id: d.certvlog.length + 1, certificate_id: c.id, outcome: c.status, checked_at: new Date().toISOString() }); save(d); }
      return { data: c.status !== 'valid' ? { status: 'revoked', certificate_no: c.certificate_no } : { status: 'valid', certificate_no: c.certificate_no, student_name: c.student_name, exam_title: c.exam_title, programme_name: c.programme_name, issued_at: c.issued_at }, error: null };
    }
    if (name === 'hall_of_fame') {
      var out = [], f = { dep: {}, prog: {}, lvl: {}, ex: [] };
      d.exams.filter(function (x) { return x.hof_enabled && x.hof_published && exReleased(x); }).sort(function (a, b) { return T(b.start_at) - T(a.start_at); }).forEach(function (x) {
        f.ex.push({ id: x.id, title: x.title }); var all = hofRank(d, x);
        all.forEach(function (q) { f.dep[q.department_id] = q.department_name; if (q.programme_id) f.prog[q.programme_id] = { name: q.programme_name, department_id: q.department_id }; if (q.level_id) f.lvl[q.level_id] = { name: q.level_name, programme_id: q.programme_id }; });
        if (args.p_exam && args.p_exam !== x.id) return;
        var en = all.filter(function (q) { return (!args.p_department || q.department_id === args.p_department) && (!args.p_programme || q.programme_id === args.p_programme) && (!args.p_level || q.level_id === args.p_level); })
          .map(function (q) { return { rank: q.pos, name: hofName(x, q), programme: q.programme_name, department: q.department_name, level: q.level_name, score: q.score, total_marks: x.total_marks, percentage: q.percentage }; });
        if (en.length) out.push({ exam_id: x.id, title: x.title, exam_date: x.start_at, top_n: x.hof_top_n, entries: en });
      });
      return { data: { exams: out, filters: { departments: Object.keys(f.dep).map(function (k) { return { id: k, name: f.dep[k] }; }), programmes: Object.keys(f.prog).map(function (k) { return { id: k, name: f.prog[k].name, department_id: f.prog[k].department_id }; }),
        levels: Object.keys(f.lvl).map(function (k) { return { id: k, name: f.lvl[k].name, programme_id: f.lvl[k].programme_id }; }), exams: f.ex } }, error: null };
    }
    if (name.indexOf('admin_') === 0) {
      if (!adm) return nf();
      if (name === 'admin_set_exam_certificate') { e = exam(args.p_exam); if (!e) return er('P0002', 'exam_not_found', 404); var m = args.p_min_percentage; if (m != null && (m < 1 || m > 100)) return er('22023', 'invalid_input'); e.certificate_enabled = args.p_enabled; e.certificate_min_percentage = m == null ? null : m; c3Audit(d, me, 'certificate_settings', null, e.id, null, { enabled: args.p_enabled, min_percentage: m }); save(d); return { data: null, error: null }; }
      if (name === 'admin_issue_certificates') {
        e = exam(args.p_exam); if (!e) return er('P0002', 'exam_not_found', 404); var n = 0, sk = 0, last = null;
        var ids = d.exres.filter(function (r) { return r.exam_id === e.id && (!args.p_student || r.student_id === args.p_student); }).map(function (r) { return r.student_id; });
        for (var i = 0; i < ids.length; i++) { var why = c3Check(d, e, ids[i]); if (why !== 'ok') { if (args.p_student) return er('55000', why, 409); sk++; continue; }
          if (d.certs.some(function (x) { return x.exam_id === e.id && x.student_id === ids[i]; })) { if (args.p_student) return er('23505', 'already_issued_use_reissue', 409); sk++; continue; }
          var c2 = c3Issue(d, me, e, ids[i], 1, null); c3Audit(d, me, 'issued', c2.id, e.id, ids[i]); n++; last = c2.id; }
        if (args.p_student && !last) return er('55000', 'not_completed', 409); save(d); return { data: { issued: n, skipped: sk, certificate_id: last }, error: null };
      }
      if (name === 'admin_revoke_certificate' || name === 'admin_reissue_certificate') {
        if (String(args.p_reason || '').trim().length < 5) return er('22023', 'reason_required'); var o = d.certs.filter(function (x) { return x.id === args.p_id; })[0]; if (!o) return er('P0002', 'certificate_not_found', 404); var ex2 = exam(o.exam_id);
        if (name === 'admin_revoke_certificate') { if (o.status === 'revoked') return er('55000', 'already_revoked', 409); o.status = 'revoked'; o.revoked_at = new Date().toISOString(); o.revoked_by = me; o.revoke_reason = String(args.p_reason).trim(); c3Audit(d, me, 'revoked', o.id, o.exam_id, o.student_id, { reason: o.revoke_reason, certificate_no: o.certificate_no }); save(d); return { data: null, error: null }; }
        var w = c3Check(d, ex2, o.student_id); if (w !== 'ok') return er('55000', w, 409);
        if (o.status === 'valid') { o.status = 'revoked'; o.revoked_at = new Date().toISOString(); o.revoked_by = me; o.revoke_reason = 'Reissued: ' + String(args.p_reason).trim(); c3Audit(d, me, 'revoked', o.id, o.exam_id, o.student_id, { reason: o.revoke_reason }); }
        var ver = Math.max.apply(null, d.certs.filter(function (x) { return x.exam_id === o.exam_id && x.student_id === o.student_id; }).map(function (x) { return x.version; })) + 1, nc = c3Issue(d, me, ex2, o.student_id, ver, o.id);
        c3Audit(d, me, 'reissued', nc.id, o.exam_id, o.student_id, { reason: String(args.p_reason).trim(), replaces: o.id, version: ver }); save(d); return { data: { certificate_id: nc.id, version: ver }, error: null };
      }
      if (name === 'admin_certificates') {
        var q = String(args.p_search || '').toLowerCase();
        return { data: d.certs.filter(function (x) { var p = myProfile(d, x.student_id) || {}; return (!args.p_exam || x.exam_id === args.p_exam) && (!args.p_status || x.status === args.p_status) && (!q || x.student_name.toLowerCase().indexOf(q) > -1 || x.certificate_no.toLowerCase().indexOf(q) > -1 || String(p.email || '').toLowerCase().indexOf(q) > -1); })
          .sort(function (a, b) { return T(b.issued_at) - T(a.issued_at); }).map(function (x) { var p = myProfile(d, x.student_id) || {};
            return { id: x.id, certificate_no: x.certificate_no, version: x.version, status: x.status, student_id: x.student_id, student_name: x.student_name, email: p.email, exam_id: x.exam_id, exam_title: x.exam_title, programme_name: x.programme_name, department_name: x.department_name, percentage: x.percentage, issued_at: x.issued_at,
              issued_by: adminName(d, x.issued_by), revoked_at: x.revoked_at, revoked_by: adminName(d, x.revoked_by), revoke_reason: x.revoke_reason, reissued_from: x.reissued_from, still_eligible: x.status === 'valid' ? c3Check(d, exam(x.exam_id), x.student_id) === 'ok' : null,
              verification_checks: d.certvlog.filter(function (l) { return l.certificate_id === x.id; }).length }; }), error: null };
      }
      if (name === 'admin_get_certificate') { var g = d.certs.filter(function (x) { return x.id === args.p_id; })[0]; if (!g) return er('P0002', 'certificate_not_found', 404); return { data: Object.assign({}, g), error: null }; }
      if (name === 'admin_certificate_overview') return { data: d.exams.filter(function (x) { return x.status === 'published'; }).map(function (x) {
        var res = d.exres.filter(function (r) { return r.exam_id === x.id; }), el2 = res.filter(function (r) { return c3Check(d, x, r.student_id) === 'ok'; });
        return { exam_id: x.id, title: x.title, exam_date: x.start_at, status: x.status, released: exReleased(x), pass_mark: x.pass_mark, certificate_enabled: !!x.certificate_enabled, certificate_min_percentage: x.certificate_min_percentage == null ? null : x.certificate_min_percentage, completed: res.length, eligible: el2.length,
          issued_valid: d.certs.filter(function (c) { return c.exam_id === x.id && c.status === 'valid'; }).length, revoked: d.certs.filter(function (c) { return c.exam_id === x.id && c.status === 'revoked'; }).length,
          awaiting: el2.filter(function (r) { return !d.certs.some(function (c) { return c.exam_id === x.id && c.student_id === r.student_id; }); }).length }; }), error: null };
      if (name === 'admin_certificate_audit') return { data: d.certaudit.slice().reverse().map(function (l) { var c = d.certs.filter(function (x) { return x.id === l.certificate_id; })[0], ex3 = exam(l.exam_id), p = myProfile(d, l.student_id);
        return { id: l.id, action: l.action, at: l.created_at, admin: adminName(d, l.admin_id), certificate_no: c ? c.certificate_no : null, exam_title: ex3 ? ex3.title : null, student_name: c ? c.student_name : (p ? p.full_name : null), detail: l.detail }; }), error: null };
      if (name === 'admin_verification_records') return { data: { totals: { checks: d.certvlog.length, valid: d.certvlog.filter(function (l) { return l.outcome === 'valid'; }).length, revoked: d.certvlog.filter(function (l) { return l.outcome === 'revoked'; }).length },
        recent: d.certvlog.slice().reverse().map(function (l) { var c = d.certs.filter(function (x) { return x.id === l.certificate_id; })[0]; return { at: l.checked_at, outcome: l.outcome, certificate_no: c.certificate_no, student_name: c.student_name, exam_title: c.exam_title }; }) }, error: null };
      if (name === 'admin_set_exam_hof') {
        e = exam(args.p_exam); if (!e) return er('P0002', 'exam_not_found', 404); if (args.p_top_n < 1 || args.p_top_n > 100 || ['full', 'display', 'anonymous'].indexOf(args.p_name_mode) < 0) return er('22023', 'invalid_input');
        if (args.p_published && !args.p_enabled) return er('55000', 'hall_of_fame_not_enabled', 409); if (args.p_published && e.status !== 'published') return er('55000', 'exam_not_published', 409);
        e.hof_enabled = args.p_enabled; e.hof_top_n = args.p_top_n; e.hof_name_mode = args.p_name_mode; e.hof_published = !!(args.p_enabled && args.p_published); c3Audit(d, me, 'hof_settings', null, e.id, null, { enabled: e.hof_enabled, published: e.hof_published }); save(d); return { data: null, error: null };
      }
      if (name === 'admin_hall_of_fame_preview') { e = exam(args.p_exam); if (!e) return er('P0002', 'exam_not_found', 404);
        return { data: { exam_id: e.id, title: e.title, exam_date: e.start_at, enabled: !!e.hof_enabled, published: !!e.hof_published, top_n: e.hof_top_n || 10, name_mode: e.hof_name_mode || 'anonymous', released: exReleased(e), total_marks: e.total_marks,
          entries: hofRank(d, Object.assign({ hof_top_n: 10, hof_name_mode: 'anonymous' }, e)).map(function (q) { return { rank: q.pos, student_id: q.student_id, full_name: q.full_name, display_name: q.display_name, public_name: hofName(Object.assign({ hof_name_mode: 'anonymous' }, e), q), programme: q.programme_name, department: q.department_name, score: q.score, percentage: q.percentage }; }) }, error: null }; }
      if (name === 'admin_set_hof_profile') { var nm = String(args.p_display_name || '').trim() || null; if (!myProfile(d, args.p_student)) return er('P0002', 'student_not_found', 404); if (nm && (nm.length < 2 || nm.length > 60 || /@/.test(nm) || /[0-9]{5,}/.test(nm))) return er('22023', 'invalid_display_name');
        var hp = d.hofprof.filter(function (x) { return x.student_id === args.p_student; })[0]; if (!hp) { hp = { student_id: args.p_student }; d.hofprof.push(hp); } hp.display_name = nm; hp.hidden = !!args.p_hidden; c3Audit(d, me, 'hof_profile', null, null, args.p_student, { display_name: nm, hidden: !!args.p_hidden }); save(d); return { data: null, error: null }; }
      if (name === 'admin_hof_overview') return { data: d.exams.filter(function (x) { return x.status === 'published'; }).map(function (x) { return { exam_id: x.id, title: x.title, exam_date: x.start_at, released: exReleased(x), enabled: !!x.hof_enabled, published: !!x.hof_published, top_n: x.hof_top_n || 10, name_mode: x.hof_name_mode || 'anonymous', passed: d.exres.filter(function (r) { return r.exam_id === x.id && r.passed; }).length }; }), error: null };
      return nf();
    }
    if (!me || !activeStudent(d, me)) return nf();
    if (name === 'my_certificates') return { data: d.certs.filter(function (x) { return x.student_id === me; }).sort(function (a, b) { return T(b.issued_at) - T(a.issued_at); }).map(function (x) { return { id: x.id, certificate_no: x.certificate_no, exam_title: x.exam_title, programme_name: x.programme_name, percentage: x.percentage, issued_at: x.issued_at, status: x.status, version: x.version }; }), error: null };
    if (name === 'get_my_certificate') { var mc = d.certs.filter(function (x) { return x.id === args.p_id && x.student_id === me; })[0]; if (!mc) return er('P0002', 'certificate_not_found', 404); var o2 = Object.assign({}, mc); delete o2.student_id; delete o2.exam_id; delete o2.issued_by; delete o2.revoked_by; delete o2.revoke_reason; delete o2.reissued_from; if (mc.status !== 'valid') o2.verification_token = null; return { data: o2, error: null }; }
    return nf();
  }

  function ensure(d) { d.payment_settings = d.payment_settings || [{ id: true, fee_mode: 'customer', fee_percent: 0.015, fee_flat: 100, fee_flat_waived_below: 2500, fee_cap: 2000, currency: 'NGN', payments_enabled: false, live_mode_approved: false }]; d.refunds = d.refunds || []; d.pay_audit = d.pay_audit || []; d.pay_events = d.pay_events || []; d.fn_calls = d.fn_calls || []; d.paystack_outcome = d.paystack_outcome || {}; d.courses = d.courses || []; d.enrollments = d.enrollments || []; d.storage = d.storage || []; d.books = d.books || []; d.book_access = d.book_access || []; d.book_purchases = d.book_purchases || []; d.reading_history = d.reading_history || []; d.sgc = d.sgc || []; d.bookmarks = d.bookmarks || []; return seed6(d); }
  function myProfile(d, me) { return d.profiles.filter(function (p) { return p.id === me; })[0]; }
  function activeStudent(d, me) { var p = me && myProfile(d, me); return !!p && p.account_status === 'active'; }
  function visibleCourse(d, c, me, adm) {
    if (adm) return true;
    var p = activeStudent(d, me) && myProfile(d, me);
    return !!p && c.status === 'published' && (c.applies_to_all || c.department_id === p.department_id) && (!c.programme_id || c.programme_id === p.programme_id) && (!c.academic_level_id || c.academic_level_id === p.level_id) && (!c.semester_id || c.semester_id === p.semester_id);
  }
  function courseCheck(d, row, selfId) { // returns an error object or null; normalises the row like the database trigger
    row.code = String(row.code == null ? '' : row.code).trim().toUpperCase(); row.title = String(row.title == null ? '' : row.title).trim(); row.description = String(row.description || '').trim();
    var objs = [];
    for (var i = 0; i < (row.learning_objectives || []).length; i++) { var o = String(row.learning_objectives[i]).trim(); if (o) { if (o.length > 300) return err('23514', 'objective_too_long'); objs.push(o); } }
    row.learning_objectives = objs;
    if (!/^[A-Z0-9][A-Z0-9 ._-]{1,19}$/.test(row.code)) return err('23514', 'courses_code_format');
    if (row.title.length < 3 || row.title.length > 150) return err('23514', 'courses_title_len');
    if (row.description.length > 5000) return err('23514', 'courses_description_len');
    if (!((row.applies_to_all && !row.department_id) || (!row.applies_to_all && row.department_id && d.depts.some(function (x) { return x.id === row.department_id; })))) return err('23514', 'courses_dept_scope');
    if (COURSE_LEVELS.indexOf(row.level) < 0) return err('23514', 'courses_level_allowed');
    if (row.duration_weeks != null && !(Number.isInteger(row.duration_weeks) && row.duration_weeks >= 1 && row.duration_weeks <= 260)) return err('23514', 'courses_duration_range');
    if (COURSE_STATUS.indexOf(row.status) < 0) return err('23514', 'courses_status_allowed');
    if (objs.length > 20) return err('23514', 'courses_objectives_max');
    if (row.cover_image_path != null && !/^[A-Za-z0-9_-]+(\/[A-Za-z0-9_-]+)*\.(jpg|jpeg|png|webp)$/.test(row.cover_image_path)) return err('23514', 'courses_cover_path');
    if (d.courses.some(function (c) { return c.id !== selfId && c.code === row.code; })) return err('23505', 'duplicate key value violates unique constraint "courses_code_key"');
    return null;
  }
  function embed(d, t, r, cols, me, adm) {
    var o = Object.assign({}, r);
    if (/departments\(/.test(cols) && (t === 'profiles' || t === 'courses')) { var dp = d.depts.filter(function (x) { return x.id === r.department_id; })[0]; o.departments = dp ? { name: dp.name, slug: dp.slug } : null; }
    if (t === 'course_enrollments') {
      if (/courses\(/.test(cols)) { var c = d.courses.filter(function (x) { return x.id === r.course_id; })[0]; o.courses = c && visibleCourse(d, c, me, adm) ? { id: c.id, code: c.code, title: c.title } : null; }
      if (/profiles\(/.test(cols)) { var p = myProfile(d, r.student_id), dd = p && d.depts.filter(function (x) { return x.id === p.department_id; })[0]; o.profiles = p && (adm || p.id === me) ? { full_name: p.full_name, email: p.email, departments: dd ? { name: dd.name } : null } : null; }
    }
    return o;
  }

  /* ---------- Phase 4 emulation of books / access / purchases / reading history / private PDFs (mirrors migrations 0009-0011; still NOT Supabase) ---------- */
  var BOOK_WRITE = ['title', 'author', 'description', 'table_of_contents', 'department_id', 'applies_to_all', 'subject', 'publication_year', 'isbn', 'read_enabled', 'read_price', 'download_enabled', 'download_price', 'cover_image_path', 'pdf_size_bytes', 'status', 'featured', 'kind', 'topic', 'programme_id', 'academic_level_id', 'semester_id', 'course_id'];
  function bookVisible(d, b, me, adm) { if (adm) return true; var p = activeStudent(d, me) && myProfile(d, me); return !!p && b.status === 'published' && (b.applies_to_all || b.department_id === p.department_id); }
  function entitled(d, me, bookId, type) { return d.book_access.some(function (a) { return a.book_id === bookId && a.student_id === me && a.access_type === type && a.status === 'active' && (!a.expires_at || new Date(a.expires_at) > new Date()); }); }
  function accessAllowed(d, me, bookId, mode) {
    var b = d.books.filter(function (x) { return x.id === bookId; })[0]; if (!b) return false; if (isAdmin(d)) return true;
    if (!bookVisible(d, b, me, false)) return false;
    if (mode === 'read_online') return !!b.read_enabled && (Number(b.read_price) === 0 || entitled(d, me, bookId, 'read_online'));
    if (mode === 'download') return !!b.download_enabled && (Number(b.download_price) === 0 || entitled(d, me, bookId, 'download'));
    return false;
  }
  function bookCheck(d, row, selfId) {
    row.title = String(row.title == null ? '' : row.title).trim(); row.author = String(row.author == null ? '' : row.author).trim(); row.description = String(row.description || '').trim();
    row.table_of_contents = String(row.table_of_contents || '').trim(); row.subject = String(row.subject || '').trim();
    if (row.isbn != null) { row.isbn = String(row.isbn).replace(/[\s-]/g, '').toUpperCase() || null; }
    if (row.title.length < 2 || row.title.length > 200) return err('23514', 'books_title_len');
    if (row.author.length < 2 || row.author.length > 150) return err('23514', 'books_author_len');
    if (row.description.length > 5000 || row.table_of_contents.length > 10000 || row.subject.length > 80) return err('23514', 'books_text_len');
    if (!((row.applies_to_all && !row.department_id) || (!row.applies_to_all && row.department_id && d.depts.some(function (x) { return x.id === row.department_id; })))) return err('23514', 'books_dept_scope');
    if (row.publication_year != null && !(Number.isInteger(row.publication_year) && row.publication_year >= 1900 && row.publication_year <= 2100)) return err('23514', 'books_year_range');
    if (row.isbn != null && !/^([0-9]{9}[0-9X]|[0-9]{13})$/.test(row.isbn)) return err('23514', 'books_isbn_format');
    if (!(Number(row.read_price) >= 0 && Number(row.read_price) <= 10000000) || !(Number(row.download_price) >= 0 && Number(row.download_price) <= 10000000)) return err('23514', 'books_price');
    if (['draft', 'published'].indexOf(row.status) < 0) return err('23514', 'books_status_allowed');
    if (row.pdf_size_bytes != null && !(row.pdf_size_bytes >= 1 && row.pdf_size_bytes <= 26214400)) return err('23514', 'books_pdf_size');
    if (row.cover_image_path != null && !/^[A-Za-z0-9_-]+(\/[A-Za-z0-9_-]+)*\.(jpg|jpeg|png|webp)$/.test(row.cover_image_path)) return err('23514', 'books_cover_path');
    if (['book', 'lecture_note', 'study_guide'].indexOf(row.kind) < 0) return err('23514', 'books_kind_allowed');
    row.topic = String(row.topic || '').trim(); if (row.topic.length > 120) return err('23514', 'books_topic_len');
    if (row.status === 'published' && !((row.pdf_size_bytes != null || row.kind === 'study_guide') && (row.read_enabled || row.download_enabled))) return err('23514', 'books_publish_ready');
    if (row.kind === 'study_guide' && row.status === 'published' && row.pdf_size_bytes == null) {
      if (row.download_enabled) return err('23514', 'guide_no_pdf_download');
      if (!selfId || !d.sgc.some(function (c) { return c.book_id === selfId; })) return err('23514', 'guide_needs_content');
    }
    if (row.isbn && d.books.some(function (b) { return b.id !== selfId && b.isbn === row.isbn; })) return err('23505', 'duplicate key value violates unique constraint "books_isbn_key"');
    return null;
  }
  function bookEmbed(d, t, r, cols, me, adm) {
    var o = Object.assign({}, r);
    if (t === 'books' && /departments\(/.test(cols)) { var dp = d.depts.filter(function (x) { return x.id === r.department_id; })[0]; o.departments = dp ? { name: dp.name, slug: dp.slug } : null; }
    if ((t === 'book_access' || t === 'book_purchases') && /books\(/.test(cols)) {
      var b = d.books.filter(function (x) { return x.id === r.book_id; })[0];
      o.books = b && bookVisible(d, b, me, adm) ? (function () { var x = { id: b.id, title: b.title, author: b.author, cover_image_path: b.cover_image_path, applies_to_all: b.applies_to_all, department_id: b.department_id }; var dd = d.depts.filter(function (y) { return y.id === b.department_id; })[0]; x.departments = dd ? { name: dd.name, slug: dd.slug } : null; return x; })() : null;
    }
    if ((t === 'reading_history' || t === 'resource_bookmarks') && /books\(/.test(cols)) { var bq = d.books.filter(function (x) { return x.id === r.book_id; })[0]; o.books = bq && bookVisible(d, bq, me, adm) ? { id: bq.id, title: bq.title, kind: bq.kind } : null; }
    if (t === 'book_access' && /profiles\(/.test(cols)) { var p = myProfile(d, r.student_id); o.profiles = p && adm ? { full_name: p.full_name, email: p.email } : null; }
    return o;
  }
  function bookRun(self, d, me, adm) {
    var t = self.t, denied = { data: null, error: err('42501', 'permission denied for table ' + t, 403) }, rows;
    if (!me) return denied;
    if (t === 'study_guide_content') {
      if (self.op === 'select') rows = d.sgc.filter(function (c) { return accessAllowed(d, me, c.book_id, 'read_online'); });
      else {
        if (!adm) return { data: null, error: err('42501', 'new row violates row-level security policy for table "study_guide_content"', 403) };
        var bk = d.books.filter(function (x) { return x.id === self.payload.book_id; })[0]; if (!bk || bk.kind !== 'study_guide') return { data: null, error: err('23514', 'not_a_study_guide') };
        var ex = d.sgc.filter(function (c) { return c.book_id === self.payload.book_id; })[0]; if (!ex) { ex = {}; d.sgc.push(ex); } Object.assign(ex, self.payload, { updated_at: new Date().toISOString() }); save(d);
        return { data: self.ret ? [Object.assign({}, ex)] : null, error: null };
      }
    }
    else if (t === 'resource_bookmarks') { if (self.op !== 'select') return denied; rows = d.bookmarks.filter(function (x) { return x.student_id === me; }); }
    else if (t === 'books') rows = d.books.filter(function (b) { return bookVisible(d, b, me, adm); });
    else if (t === 'book_access') { if (self.op !== 'select') return denied; rows = d.book_access.filter(function (a) { return adm || a.student_id === me; }); }
    else if (t === 'book_purchases') { if (self.op !== 'select') return denied; rows = d.book_purchases.filter(function (a) { return adm || a.student_id === me; }); }
    else { if (self.op !== 'select') return denied; rows = d.reading_history.filter(function (a) { return a.student_id === me; }); }
    if (self.op === 'upsert' && t !== 'study_guide_content') return denied;
    var written = false, now = new Date().toISOString();
    if (t === 'books' && self.op === 'insert') {
      if (!adm) return { data: null, error: err('42501', 'new row violates row-level security policy for table "books"', 403) };
      if (Object.keys(self.payload).some(function (k) { return BOOK_WRITE.indexOf(k) < 0; })) return denied;
      var row = Object.assign({ kind: 'book', topic: '', programme_id: null, academic_level_id: null, semester_id: null, course_id: null, description: '', table_of_contents: '', department_id: null, applies_to_all: false, subject: '', publication_year: null, isbn: null, read_enabled: true, read_price: 0, download_enabled: true, download_price: 0, cover_image_path: null, pdf_size_bytes: null, status: 'draft', featured: false }, self.payload);
      var ce = bookCheck(d, row, null); if (ce) return { data: null, error: ce };
      d.n++; row.id = '30000000-0000-4000-8000-' + String(1e11 + d.n).slice(1); row.created_by = me; row.created_at = now; row.updated_at = now; row.published_at = row.status === 'published' ? now : null; row.pdf_updated_at = row.pdf_size_bytes ? now : null;
      d.books.push(row); save(d); rows = [row]; written = true;
    }
    if (!written) {
      self.f.forEach(function (x) { rows = rows.filter(function (r) { if (x[0] === 'books.kind') { var bb = d.books.filter(function (y) { return y.id === r.book_id; })[0]; return !!bb && (bb.kind || 'book') === x[1]; } return (x[0] === 'kind' ? (r.kind || 'book') : r[x[0]]) === x[1]; }); });
      self.inf.forEach(function (x) { rows = rows.filter(function (r) { return x[1].indexOf(r[x[0]]) > -1; }); });
      if (self.or_) { var conds = self.or_.split(',').map(function (c) { var p = c.split('.'); return { col: p[0], pat: p.slice(2).join('.') }; });
        rows = rows.filter(function (r) { return conds.some(function (c) { var re = new RegExp('^' + c.pat.replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/%/g, '.*') + '$', 'i'); return re.test(String(r[c.col] || '')); }); }); }
    }
    if (self.op === 'update') {
      if (t !== 'books') return denied; if (!adm && self.payload.kind !== undefined) return denied; if (!adm) rows = [];
      if (Object.keys(self.payload).some(function (k) { return BOOK_WRITE.indexOf(k) < 0; })) return denied;
      for (var k = 0; k < rows.length; k++) { if (self.payload.kind !== undefined && self.payload.kind !== rows[k].kind) return { data: null, error: err('55000', 'kind_immutable', 409) };
        var m = Object.assign({}, rows[k], self.payload), ce2 = bookCheck(d, m, rows[k].id); if (ce2) return { data: null, error: ce2 };
        m.updated_at = now; if (m.status === 'published' && !m.published_at) m.published_at = now; if (m.pdf_size_bytes !== rows[k].pdf_size_bytes) m.pdf_updated_at = m.pdf_size_bytes ? now : null; Object.assign(rows[k], m); }
      save(d); if (!self.ret) return { data: null, error: null };
    }
    if (self.op === 'delete') {
      if (t !== 'books') return denied; if (!adm) rows = [];
      for (var q = 0; q < rows.length; q++) if (d.book_access.some(function (a) { return a.book_id === rows[q].id; }) || d.book_purchases.some(function (a) { return a.book_id === rows[q].id; })) return { data: null, error: err('23503', 'update or delete on table "books" violates foreign key constraint', 409) };
      var gone = rows.slice(); d.books = d.books.filter(function (b) { return gone.indexOf(b) < 0; }); d.reading_history = d.reading_history.filter(function (h) { return !gone.some(function (g) { return g.id === h.book_id; }); }); save(d);
      if (!self.ret) return { data: null, error: null };
    }
    var total = rows.length;
    if (self.ord) { var c = self.ord[0], asc = self.ord[1]; rows = rows.slice().sort(function (a, b) { return (a[c] > b[c] ? 1 : a[c] < b[c] ? -1 : 0) * (asc ? 1 : -1); }); }
    if (self.rng) rows = rows.slice(self.rng[0], self.rng[1] + 1); if (self.lim != null) rows = rows.slice(0, self.lim);
    rows = rows.map(function (r) { return bookEmbed(d, t, r, self.cols, me, adm); });
    if (self.head) return { data: null, count: total, error: null };
    var out = { count: self.cnt ? total : null, error: null };
    if (self.one) { if (rows.length > 1 || (self.one === 'single' && rows.length === 0)) return { data: null, error: err('PGRST116', 'single row expected', 406) }; out.data = rows[0] || null; } else out.data = rows;
    return out;
  }
  function fileNameOk(path) { return /^[0-9a-f-]{36}\/(read|download)\.pdf$/.test(path) || /^[0-9a-f-]{8,}\/(read|download)\.pdf$/.test(path); }
  function Q(table) { this.t = table; this.op = 'select'; this.f = []; this.inf = []; this.or_ = null; this.ord = null; this.rng = null; this.lim = null; this.cnt = null; this.head = false; this.one = null; this.payload = null; this.ret = false; this.cols = '*'; }
  Q.prototype.select = function (c, o) { this.cols = c || '*'; if (this.op !== 'select') this.ret = true; o = o || {}; this.cnt = o.count || null; this.head = !!o.head; return this; };
  Q.prototype.eq = function (c, v) { this.f.push([c, v]); return this; };
  Q.prototype.in = function (c, v) { this.inf.push([c, v]); return this; };
  Q.prototype.limit = function (n) { this.lim = n; return this; };
  Q.prototype.or = function (s) { this.or_ = s; return this; };
  Q.prototype.order = function (c, o) { this.ord = [c, !(o && o.ascending === false)]; return this; };
  Q.prototype.range = function (a, b) { this.rng = [a, b]; return this; };
  Q.prototype.maybeSingle = function () { this.one = 'maybe'; return this; };
  Q.prototype.single = function () { this.one = 'single'; return this; };
  Q.prototype.update = function (p) { this.op = 'update'; this.payload = p; return this; };
  Q.prototype.upsert = function (p) { this.op = 'upsert'; this.payload = p; return this; };
  Q.prototype.insert = function (p) { this.op = 'insert'; this.payload = p; return this; };
  Q.prototype.delete = function () { this.op = 'delete'; return this; };
  Q.prototype.then = function (res, rej) { return Promise.resolve(this.run()).then(res, rej); };
  Q.prototype.run = function () {
    var d = ensure(db()), me = uid(), adm = isAdmin(d), t = this.t, self = this;
    var denied = { data: null, error: err('42501', 'permission denied for table ' + t, 403) };
    if (P6T.indexOf(t) > -1) return p6Run(this, ensure(d), me, adm);
    if (CBT_T.indexOf(t) > -1) return cbtRun(this, ensure(d), me, adm);
    if (EX_T.indexOf(t) > -1) return exRun(this, ensure(d), me, adm);
    if (t === 'books' || t === 'book_access' || t === 'book_purchases' || t === 'reading_history' || t === 'study_guide_content' || t === 'resource_bookmarks') return bookRun(this, d, me, adm);
    var rows, written = null;
    if (t === 'departments') { if (this.op !== 'select') return denied; rows = d.depts.filter(function (x) { return x.is_active || adm; }); }
    else if (!me) return denied;
    else if (t === 'profiles') { if (this.op === 'insert' || this.op === 'delete') return denied; rows = d.profiles.filter(function (p) { return adm || p.id === me; }); }
    else if (t === 'admins') { if (this.op !== 'select') return denied; rows = d.admins.filter(function (a) { return adm || a.id === me; }); }
    else if (t === 'courses') {
      rows = d.courses.filter(function (c) { return visibleCourse(d, c, me, adm); });
      if (this.op === 'insert') {
        if (!adm) return { data: null, error: err('42501', 'new row violates row-level security policy for table "courses"', 403) };
        var row = Object.assign({ description: '', department_id: null, applies_to_all: false, level: 'all', duration_weeks: null, cover_image_path: null, learning_objectives: [], status: 'draft', enrollment_enabled: true, requires_approval: false }, this.payload);
        if (Object.keys(this.payload).some(function (k) { return COURSE_WRITE.indexOf(k) < 0; })) return { data: null, error: err('42501', 'permission denied for table courses', 403) };
        var ce = courseCheck(d, row, null); if (ce) return { data: null, error: ce };
        d.n++; row.id = 'c' + d.n; row.created_by = me; row.created_at = new Date().toISOString(); row.updated_at = row.created_at; row.published_at = row.status === 'published' ? row.created_at : null;
        d.courses.push(row); save(d); rows = [row]; written = true;
      }
    }
    else if (t === 'course_enrollments') {
      if (this.op !== 'select') return denied;
      rows = d.enrollments.filter(function (e) { return adm || e.student_id === me; });
    }
    else if (t === 'payment_settings' || t === 'refunds') { if (this.op !== 'select') return denied; rows = adm ? d[t].slice() : []; }
    else return denied;
    if (!written) {
      this.f.forEach(function (x) { rows = rows.filter(function (r) { return (x[0] === 'kind' ? (r.kind || 'book') : r[x[0]]) === x[1]; }); });
      this.inf.forEach(function (x) { rows = rows.filter(function (r) { return x[1].indexOf(r[x[0]]) > -1; }); });
      if (this.or_) {
        var conds = this.or_.split(',').map(function (c) { var p = c.split('.'); return { col: p[0], pat: p.slice(2).join('.') }; });
        rows = rows.filter(function (r) { return conds.some(function (c) { var re = new RegExp('^' + c.pat.replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/%/g, '.*') + '$', 'i'); return re.test(String(r[c.col] || '')); }); });
      }
    }
    if (this.op === 'update') {
      if (t === 'courses') {
        if (!adm) rows = [];
        var bad = Object.keys(this.payload).filter(function (k) { return COURSE_WRITE.indexOf(k) < 0; });
        if (bad.length) return { data: null, error: err('42501', 'permission denied for table courses', 403) };
        for (var k = 0; k < rows.length; k++) { var m = Object.assign({}, rows[k], this.payload), ce2 = courseCheck(d, m, rows[k].id); if (ce2) return { data: null, error: ce2 }; m.updated_at = new Date().toISOString(); if (m.status === 'published' && !m.published_at) m.published_at = m.updated_at; Object.assign(rows[k], m); }
        save(d);
      } else if (t === 'profiles') {
        var allowed = ['full_name', 'phone', 'institution', 'level_of_study'];
        if (Object.keys(this.payload).some(function (k2) { return allowed.indexOf(k2) < 0; })) return { data: null, error: err('42501', 'permission denied for table profiles', 403) };
        rows = rows.filter(function (r) { return r.id === me && r.account_status === 'active'; });
        var merged = rows.map(function (r) { return Object.assign({}, r, self.payload); });
        for (var i = 0; i < merged.length; i++) if (checks(merged[i])) return { data: null, error: err(checks(merged[i]), 'check constraint', 400) };
        rows.forEach(function (r) { Object.assign(r, self.payload); }); save(d);
      } else return denied;
      if (!this.ret) return { data: null, error: null };
    }
    if (this.op === 'delete') {
      if (t !== 'courses') return denied;
      if (!adm) rows = [];
      for (var q = 0; q < rows.length; q++) if (d.enrollments.some(function (e) { return e.course_id === rows[q].id; })) return { data: null, error: err('23503', 'update or delete on table "courses" violates foreign key constraint', 409) };
      var gone = rows.slice(); d.courses = d.courses.filter(function (c) { return gone.indexOf(c) < 0; }); save(d);
      if (!this.ret) return { data: null, error: null };
    }
    var total = rows.length;
    if (this.ord) { var c = this.ord[0], asc = this.ord[1]; rows = rows.slice().sort(function (a, b) { return (a[c] > b[c] ? 1 : a[c] < b[c] ? -1 : 0) * (asc ? 1 : -1); }); }
    if (this.rng) rows = rows.slice(this.rng[0], this.rng[1] + 1);
    if (this.lim != null) rows = rows.slice(0, this.lim);
    rows = rows.map(function (r) { return embed(d, t, r, self.cols, me, adm); });
    if (this.head) return { data: null, count: total, error: null };
    var out = { count: this.cnt ? total : null, error: null };
    if (this.one) { if (rows.length > 1 || (this.one === 'single' && rows.length === 0)) return { data: null, error: err('PGRST116', 'single row expected', 406) }; out.data = rows[0] || null; }
    else out.data = rows;
    return out;
  };


  /* ---- Payments phase (SIMULATION of the Paystack Edge Functions and payment RPCs; NOT Supabase, NOT Paystack) ---- */
  function calcFee(price, s) {
    function ceil2(x) { return Math.ceil(Number((x * 100).toFixed(6))) / 100; }
    var t = ceil2(price / (1 - s.fee_percent)) + 0.01;
    if (!(s.fee_flat_waived_below > 0 && t < s.fee_flat_waived_below)) t = ceil2((price + s.fee_flat) / (1 - s.fee_percent)) + 0.01;
    var f = t - price; if (f > s.fee_cap) f = s.fee_cap; return Math.round(f * 100) / 100;
  }
  function quoteFor(d, me, bookId, type) {
    if (['read_online', 'download'].indexOf(type) < 0) return { e: ['22023', 'invalid_type'] };
    var pr = myProfile(d, me); if (!pr || pr.account_status !== 'active') return { e: ['42501', 'student_not_active'] };
    var b = d.books.filter(function (x) { return x.id === bookId && x.status === 'published' && (x.applies_to_all || x.department_id === pr.department_id); })[0];
    if (!b) return { e: ['P0002', 'book_not_available'] };
    var on = type === 'read_online' ? b.read_enabled : b.download_enabled, price = Number(type === 'read_online' ? b.read_price : b.download_price);
    if (!on) return { e: ['55000', 'product_not_offered'] }; if (price <= 0) return { e: ['22023', 'free_product'] };
    if (entitled(d, me, bookId, type)) return { e: ['23505', 'already_owned'] };
    var s = d.payment_settings[0], fee = s.fee_mode === 'customer' ? calcFee(price, s) : 0;
    return { q: { book_id: b.id, title: b.title, purchase_type: type, price: price, fee: fee, total: Math.round((price + fee) * 100) / 100, currency: s.currency, fee_mode: s.fee_mode, payments_enabled: s.payments_enabled, student_name: pr.full_name, student_email: pr.email } };
  }
  function payView(d, p) { var b = d.books.filter(function (x) { return x.id === p.book_id; })[0]; return { purchase_id: p.id, reference: p.transaction_reference, payment_status: p.payment_status, verification_status: p.verification_status, purchase_type: p.purchase_type, book_id: p.book_id, title: b ? b.title : '', amount: p.amount, currency: p.currency, access_status: p.access_status }; }
  function httpErr(status, body) { return { data: null, error: { message: 'Edge Function returned a non-2xx status code', context: { status: status, json: async function () { return body; } } } }; }
  var FN_ERR = { payments_disabled: [503, 'Online payments are not open yet.'], student_not_active: [403, 'Your account is not active.'], book_not_available: [404, 'This book is not available to you.'], product_not_offered: [409, 'This option is not offered for this book.'], free_product: [409, 'This option is free. No payment is needed.'], already_owned: [409, 'You already have this access.'], invalid_type: [400, 'Invalid purchase type.'] };
  async function invoke(name, opts) {
    var d = ensure(db()), me = uid(), b = (opts && opts.body) || {}; d.fn_calls.push({ name: name, body: b }); save(d);
    if (!me) return httpErr(401, { ok: false, error: 'not_authenticated', message: 'Please log in again.' });
    if (name === 'paystack-initialize') {
      var UU = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
      if (!UU.test(b.book_id || '') || ['read_online', 'download'].indexOf(b.purchase_type) < 0) return httpErr(400, { ok: false, error: 'invalid_request', message: 'Invalid request.' });
      if (!d.payment_settings[0].payments_enabled) return httpErr(503, { ok: false, message: FN_ERR.payments_disabled[1] });
      var qq = quoteFor(d, me, b.book_id, b.purchase_type); if (qq.e) { var m = FN_ERR[qq.e[1]] || [500, 'Something went wrong.']; return httpErr(m[0], { ok: false, error: 'not_allowed', message: m[1] }); }
      if (d.fn_fail_init) return httpErr(502, { ok: false, error: 'gateway_error', message: 'We could not start the payment. Please try again.' });
      var ex = d.book_purchases.filter(function (x) { return x.student_id === me && x.book_id === b.book_id && x.purchase_type === b.purchase_type && x.payment_status === 'pending'; })[0];
      if (!ex) { d.n++; var ref = 'NPA-' + ('MOCK' + d.n + 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789').slice(0, 28).padEnd(28, 'X'); ref = ref.slice(0, 32).padEnd(32, '0');
        ex = { id: 'bp' + d.n, student_id: me, book_id: b.book_id, purchase_type: b.purchase_type, amount: qq.q.total, price_amount: qq.q.price, fee_amount: qq.q.fee, fee_mode: qq.q.fee_mode, currency: 'NGN', payment_status: 'pending', verification_status: 'unverified', access_status: 'pending', transaction_reference: ref, created_at: new Date().toISOString(), purchased_at: new Date().toISOString(), paid_at: null, refunded_amount: 0 };
        d.book_purchases.push(ex); }
      save(d); return { data: { ok: true, reference: ex.transaction_reference, authorization_url: 'https://checkout.paystack.com/mock_' + ex.transaction_reference }, error: null };
    }
    if (name === 'paystack-verify') {
      if (!/^NPA-[A-Z0-9]{32}$/.test(b.reference || '')) return httpErr(400, { ok: false, error: 'invalid_reference', message: 'Invalid payment reference.' });
      var p = d.book_purchases.filter(function (x) { return x.transaction_reference === b.reference && x.student_id === me; })[0]; if (!p) return httpErr(404, { ok: false, error: 'not_found', message: 'Payment not found.' });
      if (d.fn_verify_down) return httpErr(502, { ok: false, error: 'gateway_error', message: 'We could not reach Paystack. Please check again in a moment.' });
      if (p.payment_status === 'successful' || p.payment_status === 'refunded') return { data: { ok: true, result: 'already_processed', payment: payView(d, p) }, error: null };
      var out = d.paystack_outcome[p.transaction_reference] || 'abandoned', result = 'pending';
      if (out === 'success') {
        p.payment_status = 'successful'; p.verification_status = 'verified'; p.access_status = 'granted'; p.paid_at = new Date().toISOString(); result = 'granted';
        var ac = d.book_access.filter(function (x) { return x.student_id === me && x.book_id === p.book_id && x.access_type === p.purchase_type; })[0];
        if (!ac) { ac = { id: 'a' + (++d.n), student_id: me, book_id: p.book_id, access_type: p.purchase_type }; d.book_access.push(ac); }
        Object.assign(ac, { status: 'active', source: 'purchase', purchase_id: p.id, granted_at: new Date().toISOString(), expires_at: null });
      } else if (out === 'mismatch') { p.verification_status = 'mismatch'; result = 'mismatch'; }
      else if (out === 'failed') { p.payment_status = 'failed'; result = 'failed'; }
      else if (out === 'abandoned') { p.payment_status = 'abandoned'; result = 'abandoned'; }
      save(d); return { data: { ok: true, result: result, payment: payView(d, p) }, error: null };
    }
    return httpErr(404, { ok: false });
  }
  function myPaymentsRows(d, me) {
    return d.book_purchases.filter(function (p) { return p.student_id === me; }).map(function (p) { var b = d.books.filter(function (x) { return x.id === p.book_id; })[0] || {}; return { id: p.id, reference: p.transaction_reference, book_id: p.book_id, title: b.title, purchase_type: p.purchase_type, price: p.price_amount, fee: p.fee_amount, amount: p.amount, currency: p.currency, payment_status: p.payment_status, access_status: p.access_status, created_at: p.created_at, paid_at: p.paid_at, refunded_amount: p.refunded_amount || 0 }; }).sort(function (a, b) { return a.created_at < b.created_at ? 1 : -1; });
  }
  function adminPayRow(d, p) { var st = d.profiles.filter(function (x) { return x.id === p.student_id; })[0] || {}, b = d.books.filter(function (x) { return x.id === p.book_id; })[0] || {}; return { id: p.id, reference: p.transaction_reference, student_name: st.full_name, student_email: st.email, book_id: p.book_id, title: b.title, purchase_type: p.purchase_type, price: p.price_amount, fee: p.fee_amount, amount: p.amount, currency: p.currency, fee_mode: p.fee_mode, gateway_fee_actual: p.gateway_fee_actual == null ? null : p.gateway_fee_actual, channel: p.gateway_channel || null, payment_status: p.payment_status, verification_status: p.verification_status, access_status: p.access_status, created_at: p.created_at, paid_at: p.paid_at, refunded_amount: p.refunded_amount || 0 }; }
  function payRpc(d, me, name, args, adm) {
    var ok = function (x) { return { data: x, error: null }; }, bad = function (c, m, st) { return { data: null, error: err(c, m, st || 400) }; };
    if (name === 'quote_book_payment') { if (!me) return bad('42501', 'not_authenticated', 403); var r = quoteFor(d, me, args.p_book_id, args.p_type); return r.e ? bad(r.e[0], r.e[1]) : ok(r.q); }
    if (name === 'my_payments') { if (!me) return bad('42501', 'not_authenticated', 403); return ok(myPaymentsRows(d, me)); }
    if (name.indexOf('admin_') === 0 && !adm) return bad('42501', 'not_authorized', 403);
    if (name === 'admin_payment_stats') {
      var P = d.book_purchases, n = function (st) { return P.filter(function (x) { return x.payment_status === st; }).length; }, fin = P.filter(function (x) { return (x.payment_status === 'successful' || x.payment_status === 'refunded') && x.verification_status === 'verified'; });
      var sum = function (a, k) { return a.reduce(function (t, x) { return t + Number(x[k] || 0); }, 0); };
      return ok({ successful: fin.filter(function (x) { return x.payment_status === 'successful'; }).length, pending: n('pending'), failed: n('failed'), abandoned: n('abandoned'), refunded: n('refunded'), mismatch: P.filter(function (x) { return x.verification_status === 'mismatch'; }).length,
        collected_total: sum(fin, 'amount'), book_revenue: sum(fin, 'price_amount'), fees_charged_to_students: sum(fin, 'fee_amount'), paystack_fees_reported: sum(fin, 'gateway_fee_actual'),
        refunded_total: d.refunds.filter(function (x) { return x.status === 'completed'; }).reduce(function (t, x) { return t + Number(x.amount); }, 0), refund_requests_open: d.refunds.filter(function (x) { return x.status === 'requested' || x.status === 'processing'; }).length, currency: 'NGN' });
    }
    if (name === 'admin_payments_search') {
      var term = String(args.p_search || '').trim().toLowerCase(), rows = d.book_purchases.map(function (p) { return adminPayRow(d, p); }).filter(function (r2) {
        if (term && [r2.student_name, r2.student_email, r2.reference].join('|').toLowerCase().indexOf(term) < 0) return false;
        if (args.p_status && r2.payment_status !== args.p_status) return false;
        if (args.p_from && r2.created_at.slice(0, 10) < args.p_from) return false; if (args.p_to && r2.created_at.slice(0, 10) > args.p_to) return false; return true; }).sort(function (a, b) { return a.created_at < b.created_at ? 1 : -1; });
      var lim = Math.min(Math.max(args.p_limit || 25, 1), 100), off = Math.max(args.p_offset || 0, 0); return ok({ total: rows.length, rows: rows.slice(off, off + lim) });
    }
    if (name === 'admin_payment_detail') {
      var pp = d.book_purchases.filter(function (x) { return x.id === args.p_purchase_id; })[0]; if (!pp) return bad('P0002', 'not_found', 404);
      return ok({ audit: d.pay_audit.filter(function (a) { return a.purchase_id === pp.id; }), events: d.pay_events.filter(function (e) { return e.reference === pp.transaction_reference; }), refunds: d.refunds.filter(function (r3) { return r3.purchase_id === pp.id; }) });
    }
    if (name === 'admin_update_payment_settings') {
      if (['customer', 'owner'].indexOf(args.p_fee_mode) < 0 || !(args.p_fee_percent >= 0 && args.p_fee_percent < 0.2) || !(args.p_fee_flat >= 0) || !(args.p_waived_below >= 0) || !(args.p_fee_cap > 0)) return bad('23514', 'check constraint');
      Object.assign(d.payment_settings[0], { fee_mode: args.p_fee_mode, fee_percent: args.p_fee_percent, fee_flat: args.p_fee_flat, fee_flat_waived_below: args.p_waived_below, fee_cap: args.p_fee_cap, payments_enabled: !!args.p_payments_enabled, live_mode_approved: !!args.p_live_mode_approved });
      d.pay_audit.push({ at: new Date().toISOString(), role: 'admin', action: 'settings_updated', purchase_id: null, details: {} }); return ok(Object.assign({}, d.payment_settings[0]));
    }
    if (name === 'admin_request_refund') {
      var p2 = d.book_purchases.filter(function (x) { return x.id === args.p_purchase_id; })[0]; if (!p2) return bad('P0002', 'not_found', 404);
      if (p2.payment_status !== 'successful' || p2.verification_status !== 'verified') return bad('55000', 'not_refundable', 409);
      if (!(args.p_amount > 0)) return bad('22023', 'invalid_amount');
      var used = d.refunds.filter(function (x) { return x.purchase_id === p2.id && ['requested', 'processing', 'completed'].indexOf(x.status) > -1; }).reduce(function (t, x) { return t + Number(x.amount); }, 0);
      if (used + args.p_amount > p2.amount) return bad('22023', 'refund_exceeds_payment');
      var rf = { id: 'rf' + (++d.n), purchase_id: p2.id, transaction_reference: p2.transaction_reference, amount: args.p_amount, reason: args.p_reason || null, status: 'requested', gateway_refund_ref: null, source: 'admin', created_at: new Date().toISOString() };
      d.refunds.push(rf); d.pay_audit.push({ at: rf.created_at, role: 'admin', action: 'refund_requested', purchase_id: p2.id, details: {} }); return ok(Object.assign({}, rf));
    }
    if (name === 'admin_update_refund') {
      var r4 = d.refunds.filter(function (x) { return x.id === args.p_refund_id; })[0]; if (!r4) return bad('P0002', 'not_found', 404);
      if (['processing', 'completed', 'failed', 'rejected'].indexOf(args.p_status) < 0) return bad('22023', 'invalid_status');
      if (['completed', 'failed', 'rejected'].indexOf(r4.status) > -1) return bad('55000', 'refund_closed', 409);
      if (args.p_status === 'completed' && String(args.p_gateway_refund_ref || '').trim().length < 3) return bad('22023', 'gateway_reference_required');
      r4.status = args.p_status; r4.gateway_refund_ref = args.p_gateway_refund_ref || null; var p3 = d.book_purchases.filter(function (x) { return x.id === r4.purchase_id; })[0];
      d.pay_audit.push({ at: new Date().toISOString(), role: 'admin', action: 'refund_' + args.p_status, purchase_id: p3.id, details: {} });
      if (args.p_status === 'completed') {
        var tot = d.refunds.filter(function (x) { return x.purchase_id === p3.id && x.status === 'completed'; }).reduce(function (t, x) { return t + Number(x.amount); }, 0); p3.refunded_amount = Math.min(tot, p3.amount);
        if (tot >= p3.price_amount) { p3.payment_status = 'refunded'; p3.access_status = 'revoked'; d.book_access.forEach(function (a) { if (a.purchase_id === p3.id && a.source === 'purchase') a.status = 'revoked'; }); }
      }
      return ok(Object.assign({}, r4));
    }
    return null;
  }

  var client = {
    auth: auth,
    functions: { invoke: invoke },
    from: function (t) { return new Q(t); },
    storage: { from: function (bucket) {
      var K = function (p) { return bucket === 'course-covers' ? p : bucket + ':' + p; };
      return {
      upload: async function (path, blob, opts) {
        if (bucket === 'discussion-attachments') { var ct0 = opts && opts.contentType; if (['image/jpeg', 'image/png', 'image/webp'].indexOf(ct0) < 0 || blob.size > 2097152) return { data: null, error: { message: 'invalid file', statusCode: '400' } };
          var pr0 = await window.__pgRpc('__storage_put', { path: path, mime: ct0, size: blob.size }, uid()); return pr0.error ? { data: null, error: { message: 'new row violates row-level security policy', statusCode: '403' } } : { data: { path: path }, error: null }; }
        var d = ensure(db()); if (!isAdmin(d)) return { data: null, error: { message: 'new row violates row-level security policy', statusCode: '403' } };
        var ct = opts && opts.contentType;
        if (bucket === 'course-covers' || bucket === 'book-covers') { if (['image/jpeg', 'image/png', 'image/webp'].indexOf(ct) < 0 || blob.size > 1048576) return { data: null, error: { message: 'invalid file', statusCode: '400' } }; }
        else if (bucket === 'book-files') { if (ct !== 'application/pdf' || blob.size > 26214400) return { data: null, error: { message: 'invalid file', statusCode: '400' } }; if (d.storage.indexOf(K(path)) > -1 && !(opts && opts.upsert)) return { data: null, error: { message: 'exists', statusCode: '409' } }; }
        else return { data: null, error: { message: 'bucket not found', statusCode: '404' } };
        if (d.storage.indexOf(K(path)) < 0) d.storage.push(K(path)); save(d); return { data: { path: path }, error: null };
      },
      copy: async function (from, to) { var d = ensure(db()); if (!isAdmin(d) || d.storage.indexOf(K(from)) < 0 || d.storage.indexOf(K(to)) > -1) return { data: null, error: { message: 'copy failed', statusCode: '400' } }; d.storage.push(K(to)); save(d); return { data: { path: to }, error: null }; },
      remove: async function (paths) {
        if (bucket === 'discussion-attachments') { var out = []; for (var i = 0; i < paths.length; i++) { var r0 = await window.__pgRpc('__storage_remove', { path: paths[i] }, uid()); if (!r0.error && r0.data) out.push({ name: paths[i] }); } return { data: out, error: null }; }
        var d = ensure(db()); if (!isAdmin(d)) return { data: [], error: null }; var ks = paths.map(K); d.storage = d.storage.filter(function (p) { return ks.indexOf(p) < 0; }); save(d); return { data: paths.map(function (p) { return { name: p }; }), error: null }; },
      createSignedUrl: async function (path, secs, opts) {
        if (bucket === 'discussion-attachments') { var r1 = await window.__pgRpc('__storage_can_read', { path: path }, uid()); if (r1.error || r1.data !== true) return { data: null, error: { message: 'Object not found', statusCode: '404' } }; return { data: { signedUrl: 'https://mock.supabase.co/storage/v1/object/sign/discussion-attachments/' + path + '?token=mock' }, error: null }; }
        var d = ensure(db()), me = uid(); if (bucket !== 'book-files' || !me) return { data: null, error: { message: 'Object not found', statusCode: '404' } };
        var m = /^([0-9a-f-]{8,})\/(read|download)\.pdf$/.exec(path); if (!m || d.storage.indexOf(K(path)) < 0) return { data: null, error: { message: 'Object not found', statusCode: '404' } };
        if (!accessAllowed(d, me, m[1], m[2] === 'read' ? 'read_online' : 'download')) return { data: null, error: { message: 'Object not found', statusCode: '404' } };
        d.signed = d.signed || []; d.signed.push({ path: path, secs: secs, download: opts && opts.download || null }); save(d);
        return { data: { signedUrl: 'https://mock.supabase.co/storage/v1/object/sign/book-files/' + path + '?token=mock&exp=' + secs + (opts && opts.download ? '&download=' + encodeURIComponent(opts.download) : '') }, error: null };
      },
      getPublicUrl: function (path) { return { data: { publicUrl: 'https://mock.supabase.co/storage/v1/object/public/' + bucket + '/' + path } }; }
    }; } },
    realtime: { setAuth: async function () { if (window.__mockRt && window.__mockRt.authFails) throw new Error('auth'); } },
    channel: function (name, cfg) {
      var R = window.__mockRt = window.__mockRt || { channels: [], disabled: false, tracked: 0, log: [] };
      var ch = { name: name, cfg: cfg, handlers: [], cb: null, _presence: 0,
        on: function (type, filter, fn) { ch.handlers.push({ type: type, ev: filter && filter.event, fn: fn }); return ch; },
        subscribe: function (cb) { ch.cb = cb; R.channels.push(ch); R.log.push('subscribe ' + name); setTimeout(function () { cb(R.disabled ? 'CHANNEL_ERROR' : 'SUBSCRIBED'); }, 20); return ch; },
        track: function () { R.tracked++; return Promise.resolve('ok'); },
        presenceState: function () { var o = {}; for (var i = 0; i < ch._presence; i++) o['k' + i] = [{}]; return o; } };
      R.emit = function (ev, payload) { R.channels.forEach(function (c) { c.handlers.forEach(function (h) { if (h.type === 'broadcast' && h.ev === ev) h.fn({ payload: payload }); }); }); };
      R.presence = function (n) { R.channels.forEach(function (c) { c._presence = n; c.handlers.forEach(function (h) { if (h.type === 'presence') h.fn({}); }); }); };
      R.fail = function (st) { R.channels.forEach(function (c) { if (c.cb) c.cb(st || 'CHANNEL_ERROR'); }); };
      R.recover = function () { R.channels.forEach(function (c) { if (c.cb) c.cb('SUBSCRIBED'); }); };
      return ch;
    },
    removeChannel: function (ch) { var R = window.__mockRt; if (R) { R.channels = R.channels.filter(function (c) { return c !== ch; }); R.log.push('remove ' + ch.name); } },
    rpc: async function (name, args) {
      var d = db(), me = uid();
      if (name === 'is_admin') return me ? { data: isAdmin(d), error: null } : { data: null, error: err('42501', 'permission denied', 403) };
      if (name === 'admin_set_student_status') {
        if (!isAdmin(d)) return { data: null, error: err('42501', 'not_authorized', 403) };
        if (['active', 'deactivated'].indexOf(args.p_status) < 0) return { data: null, error: err('22023', 'invalid_status') };
        if (d.admins.some(function (a) { return a.id === args.p_student_id; })) return { data: null, error: err('42501', 'cannot_change_admin_account', 403) };
        var p = d.profiles.filter(function (x) { return x.id === args.p_student_id; })[0];
        if (!p) return { data: null, error: err('P0002', 'student_not_found', 404) };
        p.account_status = args.p_status; d.users.forEach(function (u) { if (u.id === p.id) u.banned = args.p_status === 'deactivated'; }); save(d);
        return { data: Object.assign({}, p), error: null };
      }
      ensure(d);
      var ap = activeStudent(d, me), prof = me && myProfile(d, me), nowIso = new Date().toISOString();
      function er(code, m, st) { return { data: null, error: err(code, m, st || 400) }; }
      if (window.__pgRpc && /event|^admin_stage_|^admin_speaking_|^speaking_|^my_speaking_|^discussion_|^admin_discussion_/.test(name) && name !== 'admin_programme_catalog') { var pr = await window.__pgRpc(name, args || {}, me); return pr; }
      var ev1 = ecRpc(name, args || {}, d, me, er); if (ev1) return ev1;
      var c3 = c3Rpc(name, args || {}, d, me, er); if (c3) return c3;
      var p6 = placementRpc(name, args || {}, d, me, er); if (p6) return p6;
      var cb = cbtRpc(name, args || {}, d, me, er); if (cb) return cb;
      var xb = exRpc(name, args || {}, d, me, er); if (xb) return xb;
      if (name === 'enroll_in_course') {
        if (!me || !ap) return er('42501', 'not_authorized', 403);
        var c = d.courses.filter(function (x) { return x.id === args.p_course_id && x.status === 'published'; })[0];
        if (!c) return er('P0002', 'course_not_available', 404);
        if (!visibleCourse(d, c, me, false)) return er('42501', 'wrong_department', 403);
        if (!c.enrollment_enabled) return er('55000', 'enrollment_closed', 409);
        var nw = c.requires_approval ? 'pending' : 'active', ex = d.enrollments.filter(function (e) { return e.course_id === c.id && e.student_id === me; })[0];
        if (ex) { if (ex.status !== 'cancelled') return er('23505', 'already_enrolled', 409); ex.status = nw; ex.status_changed_at = nowIso; save(d); return { data: Object.assign({}, ex), error: null }; }
        d.n++; var en = { id: 'e' + d.n, course_id: c.id, student_id: me, status: nw, enrolled_at: nowIso, status_changed_at: nowIso, updated_at: nowIso }; d.enrollments.push(en); save(d); return { data: Object.assign({}, en), error: null };
      }
      if (name === 'cancel_my_enrollment') {
        if (!me || !ap) return er('42501', 'not_authorized', 403);
        var e2 = d.enrollments.filter(function (e) { return e.course_id === args.p_course_id && e.student_id === me && (e.status === 'pending' || e.status === 'active'); })[0];
        if (!e2) return er('P0002', 'enrollment_not_found', 404);
        e2.status = 'cancelled'; e2.status_changed_at = nowIso; save(d); return { data: Object.assign({}, e2), error: null };
      }
      if (name === 'admin_set_enrollment_status') {
        if (!isAdmin(d)) return er('42501', 'not_authorized', 403);
        if (['pending', 'active', 'completed', 'cancelled'].indexOf(args.p_status) < 0) return er('22023', 'invalid_status');
        var e3 = d.enrollments.filter(function (e) { return e.id === args.p_enrollment_id; })[0];
        if (!e3) return er('P0002', 'enrollment_not_found', 404);
        e3.status = args.p_status; e3.status_changed_at = nowIso; save(d); return { data: Object.assign({}, e3), error: null };
      }
      if (name === 'admin_course_stats') {
        if (!isAdmin(d)) return er('42501', 'not_authorized', 403);
        var cnt = function (f) { return d.courses.filter(f).length; }, ec = function (s2) { return d.enrollments.filter(function (e) { return e.status === s2; }).length; };
        return { data: { total: d.courses.length, published: cnt(function (x) { return x.status === 'published'; }), unpublished: cnt(function (x) { return x.status === 'draft'; }), archived: cnt(function (x) { return x.status === 'archived'; }),
          all_departments: cnt(function (x) { return x.applies_to_all; }),
          by_department: d.depts.slice().sort(function (a, b) { return a.name < b.name ? -1 : 1; }).map(function (dp) { return { department_id: dp.id, name: dp.name, slug: dp.slug, courses: cnt(function (x) { return x.department_id === dp.id; }) }; }),
          enrollments: { total: d.enrollments.length, pending: ec('pending'), active: ec('active'), completed: ec('completed'), cancelled: ec('cancelled') } }, error: null };
      }
      if (name === 'book_access_allowed') { if (!me) return er('42501', 'permission denied', 403); return { data: accessAllowed(d, me, args.p_book_id, args.p_mode), error: null }; }
      if (name === 'save_reading_progress') {
        if (!me || !ap) return er('42501', 'not_authorized', 403);
        if (!accessAllowed(d, me, args.p_book_id, 'read_online')) return er('42501', 'no_access', 403);
        if (!(args.p_page >= 1 && args.p_page <= 100000)) return er('22023', 'invalid_page');
        var h = d.reading_history.filter(function (x) { return x.student_id === me && x.book_id === args.p_book_id; })[0];
        if (!h) { h = { id: 'h' + (++d.n), student_id: me, book_id: args.p_book_id }; d.reading_history.push(h); }
        h.last_page = args.p_page; h.page_count = args.p_page_count || h.page_count || null; h.last_read_at = nowIso; save(d); return { data: Object.assign({}, h), error: null };
      }
      if (name === 'admin_grant_book_access' || name === 'admin_revoke_book_access') {
        if (!isAdmin(d)) return er('42501', 'not_authorized', 403);
        if (['read_online', 'download'].indexOf(args.p_type) < 0) return er('22023', 'invalid_type');
        var st = d.profiles.filter(function (x) { return String(x.email).toLowerCase() === String(args.p_email || '').trim().toLowerCase(); })[0];
        if (name === 'admin_grant_book_access') {
          if (!st) return er('P0002', 'student_not_found', 404); if (!d.books.some(function (b) { return b.id === args.p_book_id; })) return er('P0002', 'book_not_found', 404);
          var ac = d.book_access.filter(function (x) { return x.student_id === st.id && x.book_id === args.p_book_id && x.access_type === args.p_type; })[0];
          if (!ac) { ac = { id: 'a' + (++d.n), student_id: st.id, book_id: args.p_book_id, access_type: args.p_type }; d.book_access.push(ac); }
          Object.assign(ac, { status: 'active', source: 'admin_grant', granted_at: nowIso, expires_at: args.p_expires_at || null }); save(d); return { data: Object.assign({}, ac), error: null };
        }
        var ac2 = st && d.book_access.filter(function (x) { return x.student_id === st.id && x.book_id === args.p_book_id && x.access_type === args.p_type; })[0];
        if (!ac2) return er('P0002', 'access_not_found', 404); ac2.status = 'revoked'; save(d); return { data: Object.assign({}, ac2), error: null };
      }
      if (name === 'toggle_resource_bookmark') {
        if (!me || !ap) return er('42501', 'not_authorized', 403);
        var ex2 = d.bookmarks.filter(function (x) { return x.student_id === me && x.book_id === args.p_book_id; })[0];
        if (ex2) { d.bookmarks = d.bookmarks.filter(function (x) { return x !== ex2; }); save(d); return { data: false, error: null }; }
        var tb = d.books.filter(function (x) { return x.id === args.p_book_id; })[0]; if (!tb || !bookVisible(d, tb, me, false)) return er('42501', 'not_available', 403);
        d.bookmarks.push({ student_id: me, book_id: args.p_book_id, created_at: nowIso }); save(d); return { data: true, error: null };
      }
      if (name === 'record_guide_view') {
        if (!me || !ap) return er('42501', 'not_authorized', 403);
        if (!accessAllowed(d, me, args.p_book_id, 'read_online')) return er('42501', 'no_access', 403);
        var hv = d.reading_history.filter(function (x) { return x.student_id === me && x.book_id === args.p_book_id; })[0];
        if (!hv) { hv = { id: 'h' + (++d.n), student_id: me, book_id: args.p_book_id, last_page: 1 }; d.reading_history.push(hv); } hv.last_read_at = nowIso; save(d); return { data: null, error: null };
      }
      if (name === 'admin_resource_stats') {
        if (!isAdmin(d)) return er('42501', 'not_authorized', 403);
        var kc = function (f) { return d.books.filter(function (x) { return x.kind === args.p_kind && f(x); }).length; };
        return { data: { total: kc(function () { return true; }), published: kc(function (x) { return x.status === 'published'; }), unpublished: kc(function (x) { return x.status === 'draft'; }), featured: kc(function (x) { return x.featured; }) }, error: null };
      }
      if (name === 'admin_book_stats') {
        if (!isAdmin(d)) return er('42501', 'not_authorized', 403);
        var bc = function (f) { return d.books.filter(function (x) { return (x.kind || 'book') === 'book' && f(x); }).length; };
        return { data: { total: bc(function () { return true; }), published: bc(function (x) { return x.status === 'published'; }), unpublished: bc(function (x) { return x.status === 'draft'; }), featured: bc(function (x) { return x.featured; }), all_departments: bc(function (x) { return x.applies_to_all; }),
          by_department: d.depts.map(function (dp) { return { name: dp.name, slug: dp.slug, books: bc(function (x) { return x.department_id === dp.id; }) }; }), paid_purchases: d.book_purchases.filter(function (p) { return p.payment_status === 'successful' && p.verification_status === 'verified'; }).length }, error: null };
      }
      var pr2 = payRpc(d, me, name, args, isAdmin(d)); if (pr2) { if (!pr2.error) save(d); return pr2; }
      return { data: null, error: err('404', 'unknown function') };
    }
  };
  window.supabase = { createClient: function () { return client; } };
})();
