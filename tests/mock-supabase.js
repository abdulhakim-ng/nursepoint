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
    if (LEVELS.indexOf(p.level_of_study) < 0) return '23514';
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
      if (hasMeta && (!dept || checks(m))) return { data: {}, error: err('unexpected_failure', 'Database error saving new user', 500) };
      d.n++; var u = { id: 'u' + d.n, email: email, password: a.password, confirmed: !d.confirmRequired, banned: false };
      d.users.push(u);
      if (hasMeta) d.profiles.push({ id: u.id, full_name: m.full_name.trim(), email: email, phone: m.phone.trim(), institution: m.institution.trim(), department_id: dept.id, level_of_study: m.level_of_study, account_status: 'active', created_at: new Date().toISOString() });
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

  function Q(table) { this.t = table; this.op = 'select'; this.f = []; this.or_ = null; this.ord = null; this.rng = null; this.cnt = null; this.head = false; this.one = null; this.payload = null; this.ret = false; this.cols = '*'; }
  Q.prototype.select = function (c, o) { if (this.op === 'select' || this.op === 'update') { this.cols = c || '*'; if (this.op === 'update') this.ret = true; } o = o || {}; this.cnt = o.count || null; this.head = !!o.head; return this; };
  Q.prototype.eq = function (c, v) { this.f.push([c, v]); return this; };
  Q.prototype.or = function (s) { this.or_ = s; return this; };
  Q.prototype.order = function (c, o) { this.ord = [c, !(o && o.ascending === false)]; return this; };
  Q.prototype.range = function (a, b) { this.rng = [a, b]; return this; };
  Q.prototype.maybeSingle = function () { this.one = 'maybe'; return this; };
  Q.prototype.single = function () { this.one = 'single'; return this; };
  Q.prototype.update = function (p) { this.op = 'update'; this.payload = p; return this; };
  Q.prototype.insert = function (p) { this.op = 'insert'; this.payload = p; return this; };
  Q.prototype.delete = function () { this.op = 'delete'; return this; };
  Q.prototype.then = function (res, rej) { return Promise.resolve(this.run()).then(res, rej); };
  Q.prototype.run = function () {
    var d = db(), me = uid(), adm = isAdmin(d), t = this.t, self = this;
    var denied = { data: null, error: err('42501', 'permission denied for table ' + t, 403) };
    if (this.op === 'insert' || this.op === 'delete') return denied;           // no client may insert/delete (profiles, admins)
    var rows;
    if (t === 'departments') { rows = d.depts.filter(function (x) { return x.is_active || adm; }); if (this.op === 'update') return denied; }
    else if (!me) return denied;
    else if (t === 'profiles') rows = d.profiles.filter(function (p) { return adm || p.id === me; });
    else if (t === 'admins') rows = d.admins.filter(function (a) { return adm || a.id === me; });
    else return denied;
    this.f.forEach(function (x) { rows = rows.filter(function (r) { return r[x[0]] === x[1]; }); });
    if (this.or_) {
      var conds = this.or_.split(',').map(function (c) { var p = c.split('.'); return { col: p[0], pat: p.slice(2).join('.') }; });
      rows = rows.filter(function (r) { return conds.some(function (c) { var re = new RegExp('^' + c.pat.replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/%/g, '.*') + '$', 'i'); return re.test(String(r[c.col] || '')); }); });
    }
    if (this.op === 'update') {
      if (t !== 'profiles') return denied;
      var allowed = ['full_name', 'phone', 'institution', 'level_of_study'];
      if (Object.keys(this.payload).some(function (k) { return allowed.indexOf(k) < 0; })) return { data: null, error: err('42501', 'permission denied for table profiles', 403) };
      rows = rows.filter(function (r) { return r.id === me && r.account_status === 'active'; });
      var merged = rows.map(function (r) { return Object.assign({}, r, self.payload); });
      for (var i = 0; i < merged.length; i++) if (checks(merged[i])) return { data: null, error: err(checks(merged[i]), 'check constraint', 400) };
      rows.forEach(function (r) { Object.assign(r, self.payload); }); save(d);
      if (!this.ret) return { data: null, error: null };
    }
    var total = rows.length;
    if (this.ord) { var c = this.ord[0], asc = this.ord[1]; rows = rows.slice().sort(function (a, b) { return (a[c] > b[c] ? 1 : a[c] < b[c] ? -1 : 0) * (asc ? 1 : -1); }); }
    if (this.rng) rows = rows.slice(this.rng[0], this.rng[1] + 1);
    rows = rows.map(function (r) { var o = Object.assign({}, r); if (t === 'profiles' && /departments\(/.test(self.cols)) { var dp = d.depts.filter(function (x) { return x.id === r.department_id; })[0]; o.departments = dp ? { name: dp.name, slug: dp.slug } : null; } return o; });
    if (this.head) return { data: null, count: total, error: null };
    var out = { count: this.cnt ? total : null, error: null };
    if (this.one) { if (rows.length > 1 || (this.one === 'single' && rows.length === 0)) return { data: null, error: err('PGRST116', 'single row expected', 406) }; out.data = rows[0] || null; }
    else out.data = rows;
    return out;
  };

  var client = {
    auth: auth,
    from: function (t) { return new Q(t); },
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
      return { data: null, error: err('404', 'unknown function') };
    }
  };
  window.supabase = { createClient: function () { return client; } };
})();
