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
        (!topic || String(q.topic).toLowerCase() === String(topic).toLowerCase()) && d.qopts.filter(function (o) { return o.question_id === q.id; }).length >= 2;
    });
  }
  function cbtSnap(d, q) { var os = d.qopts.filter(function (o) { return o.question_id === q.id; }).sort(function (x, y) { return x.position - y.position; });
    return { question_type: q.question_type, question_text: q.question_text, explanation: q.explanation, difficulty: q.difficulty, topic: q.topic, options: os.map(function (o) { return { id: o.id, label: o.label, is_correct: !!o.is_correct }; }) }; }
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
      var text = String(p.question_text || '').trim(); if (text.length < 5 || text.length > 2000) return er('23514', 'q_text_len');
      var cr = course && d.courses.filter(function (c) { return c.id === course; })[0]; if (course && !cr) return er('P0002', 'course_not_found', 404);
      if (cr && !dept && !cr.applies_to_all) dept = cr.department_id;
      if (st === 'published' && !course) return er('23514', 'publish_needs_course');
      var row = p.id && d.questions.filter(function (q) { return q.id === p.id; })[0]; if (p.id && !row) return er('P0002', 'question_not_found', 404);
      if (!row) { d.n++; row = { id: 'q-' + d.n, created_by: me, created_at: new Date().toISOString() }; d.questions.push(row); }
      Object.assign(row, { question_type: type, question_text: text, explanation: p.explanation || '', difficulty: p.difficulty || 'medium', topic: String(p.topic || '').trim(), course_id: course, department_id: dept, programme_id: p.programme_id || null, academic_level_id: p.academic_level_id || null, semester_id: p.semester_id || null, status: st, updated_at: new Date().toISOString() });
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
        var d = ensure(db()); if (!isAdmin(d)) return { data: null, error: { message: 'new row violates row-level security policy', statusCode: '403' } };
        var ct = opts && opts.contentType;
        if (bucket === 'course-covers' || bucket === 'book-covers') { if (['image/jpeg', 'image/png', 'image/webp'].indexOf(ct) < 0 || blob.size > 1048576) return { data: null, error: { message: 'invalid file', statusCode: '400' } }; }
        else if (bucket === 'book-files') { if (ct !== 'application/pdf' || blob.size > 26214400) return { data: null, error: { message: 'invalid file', statusCode: '400' } }; if (d.storage.indexOf(K(path)) > -1 && !(opts && opts.upsert)) return { data: null, error: { message: 'exists', statusCode: '409' } }; }
        else return { data: null, error: { message: 'bucket not found', statusCode: '404' } };
        if (d.storage.indexOf(K(path)) < 0) d.storage.push(K(path)); save(d); return { data: { path: path }, error: null };
      },
      copy: async function (from, to) { var d = ensure(db()); if (!isAdmin(d) || d.storage.indexOf(K(from)) < 0 || d.storage.indexOf(K(to)) > -1) return { data: null, error: { message: 'copy failed', statusCode: '400' } }; d.storage.push(K(to)); save(d); return { data: { path: to }, error: null }; },
      remove: async function (paths) { var d = ensure(db()); if (!isAdmin(d)) return { data: [], error: null }; var ks = paths.map(K); d.storage = d.storage.filter(function (p) { return ks.indexOf(p) < 0; }); save(d); return { data: paths.map(function (p) { return { name: p }; }), error: null }; },
      createSignedUrl: async function (path, secs, opts) {
        var d = ensure(db()), me = uid(); if (bucket !== 'book-files' || !me) return { data: null, error: { message: 'Object not found', statusCode: '404' } };
        var m = /^([0-9a-f-]{8,})\/(read|download)\.pdf$/.exec(path); if (!m || d.storage.indexOf(K(path)) < 0) return { data: null, error: { message: 'Object not found', statusCode: '404' } };
        if (!accessAllowed(d, me, m[1], m[2] === 'read' ? 'read_online' : 'download')) return { data: null, error: { message: 'Object not found', statusCode: '404' } };
        d.signed = d.signed || []; d.signed.push({ path: path, secs: secs, download: opts && opts.download || null }); save(d);
        return { data: { signedUrl: 'https://mock.supabase.co/storage/v1/object/sign/book-files/' + path + '?token=mock&exp=' + secs + (opts && opts.download ? '&download=' + encodeURIComponent(opts.download) : '') }, error: null };
      },
      getPublicUrl: function (path) { return { data: { publicUrl: 'https://mock.supabase.co/storage/v1/object/public/' + bucket + '/' + path } }; }
    }; } },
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
      var p6 = placementRpc(name, args || {}, d, me, er); if (p6) return p6;
      var cb = cbtRpc(name, args || {}, d, me, er); if (cb) return cb;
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
