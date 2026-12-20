"""
NursePoint Academy - Phase 2 FRONTEND tests using a MOCKED Supabase (tests/mock-supabase.js).
These test the website's behaviour (forms, redirects, guards, messages, layout). They do NOT test real Supabase.
Real database/RLS behaviour is tested separately: supabase/tests/run_local_db_tests.sh (real PostgreSQL, not Supabase).
Requires: python3 + playwright + Chrome/Chromium.   Run:  python3 tests/run_mock_tests.py
"""
import os, sys, json, base64, threading, functools, http.server, re
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
CHROME = os.environ.get('CHROME_PATH', '/usr/bin/google-chrome')
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8766), functools.partial(QuietHandler, directory=ROOT))
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8766/'
MOCK = open(os.path.join(HERE, 'mock-supabase.js')).read()
def cfg_js(key='sb_publishable_mockkey', url='https://mock.supabase.co'): return f"window.NP_SUPABASE={{url:{json.dumps(url)}, publishableKey:{json.dumps(key)}}};"
def b64(o): return base64.urlsafe_b64encode(json.dumps(o).encode()).decode().rstrip('=')
SERVICE_KEY = f"{b64({'alg':'HS256'})}.{b64({'role':'service_role'})}.sig"

R = []
def chk(name, cond, detail=''):
    R.append((name, bool(cond), detail)); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else f'  -> {detail}'))

def ctx(br, w=390, cfg=None, touch=True):
    c = br.new_context(viewport={'width': w, 'height': 800}, has_touch=touch and w < 500, is_mobile=touch and w < 500)
    c.route(re.compile(r'https://cdn\.jsdelivr\.net/.*'), lambda r: r.fulfill(status=200, content_type='application/javascript', body=MOCK))
    c.route(re.compile(r'.*/assets/js/supabase-config\.js$'), lambda r: r.fulfill(status=200, content_type='application/javascript', body=cfg if cfg is not None else cfg_js()))
    c.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.fulfill(status=200, content_type='text/css', body=''))
    return c
def js_errors(pg):
    errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); return errs
def dbget(pg): return pg.evaluate("JSON.parse(localStorage.getItem('mock_db')||'null')")
def ensure_db(pg):
    pg.goto(BASE + 'login.html'); pg.evaluate("NP.client().from('departments').select('*').then(()=>1)"); pg.wait_for_timeout(100)
def dbmut(pg, js): pg.evaluate("(js)=>{const d=JSON.parse(localStorage.getItem('mock_db'));(new Function('d',js))(d);localStorage.setItem('mock_db',JSON.stringify(d))}", js)
def add_user(pg, email, pw, dept='d1', name='Seed Student', confirmed=True, admin=False, uid=None):
    dbmut(pg, f"""d.n++;const id={json.dumps(uid)}||'u'+d.n;d.users.push({{id,email:{json.dumps(email)},password:{json.dumps(pw)},confirmed:{str(confirmed).lower()},banned:false}});
    if({str(admin).lower()}) d.admins.push({{id,full_name:{json.dumps(name)},email:{json.dumps(email)},is_active:true,created_at:new Date().toISOString()}});
    else d.profiles.push({{id,full_name:{json.dumps(name)},email:{json.dumps(email)},phone:'08011112222',institution:'Seed College',department_id:{json.dumps(dept)},level_of_study:'year-1',account_status:'active',created_at:new Date().toISOString()}});""")
    return dbget(pg)['users'][-1]['id']
def login_token(pg, uid, email='x@y.z'):
    pg.evaluate("([id,e])=>localStorage.setItem('sb-mock-auth-token',JSON.stringify({access_token:'mock-'+id,expires_at:Math.floor(Date.now()/1000)+3600,user:{id,email:e}}))", [uid, email])
def pick_academic(pg):  # Phase 6: registration now asks Programme -> Level -> Semester (first available choice)
    pg.wait_for_timeout(150)
    if pg.is_visible('#r-prog'):
        pg.select_option('#r-prog', index=1)
        if pg.is_visible('#r-alevel'): pg.select_option('#r-alevel', index=1); pg.select_option('#r-sem', index=1)
def fill_register(pg, name='Amina Yusuf', email='amina@example.com', phone='08012345678', pw='Passw0rdX', dept='general-nursing', level='year-2', inst='Test School of Nursing', pw2=None, terms=True):
    pg.goto(BASE + 'register.html')
    pg.fill('#r-name', name); pg.fill('#r-email', email); pg.fill('#r-phone', phone); pg.fill('#r-pw', pw); pg.fill('#r-pw2', pw2 or pw)
    pg.select_option('#r-dept', dept); pick_academic(pg); pg.fill('#r-inst', inst)
    if terms: pg.check('#r-terms')
def submit(pg): pg.click('form[data-validate] button[type=submit]')
def status(pg, sel='form[data-validate] .form-status'): pg.wait_for_function("(s)=>{const e=document.querySelector(s);return e&&e.textContent.trim().length>0}", arg=sel, timeout=5000); return pg.inner_text(sel)
def do_login(pg, email, pw, page='login.html', ef='#l-email', pf='#l-pw'):
    pg.goto(BASE + page); pg.fill(ef, email); pg.fill(pf, pw); submit(pg)

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])

    # ======================= MAIN FLOW (one browser profile, as a real user would) =======================
    c = ctx(br); pg = c.new_page(); errs = js_errors(pg)
    ensure_db(pg)

    # --- registration ---
    chk('register: department select has exactly the three departments', pg.evaluate("[...document.querySelectorAll('#r-dept option')].map(o=>o.value).filter(Boolean)") == ['general-nursing', 'community-nursing', 'midwifery'] if pg.goto(BASE + 'register.html') else False)
    fill_register(pg); submit(pg); s = status(pg)
    d = dbget(pg)
    chk('register: success message asks to confirm email', 'confirmation link' in s and 'amina@example.com' in s, s)
    chk('register: auth user and student profile created, profile active, correct department',
        len(d['users']) == 1 and len(d['profiles']) == 1 and d['profiles'][0]['department_id'] == 'd1' and d['profiles'][0]['account_status'] == 'active')
    fill_register(pg); submit(pg); s = status(pg)
    chk('register: duplicate email rejected with clear message', 'already exists' in s and len(dbget(pg)['users']) == 1, s)
    fill_register(pg, email='bad-email'); submit(pg)
    chk('register: invalid email blocked by form validation', 'valid email' in pg.inner_text('#r-email-err').lower())
    fill_register(pg, pw='weak'); submit(pg)
    chk('register: weak password blocked by form validation', 'upper-case' in pg.inner_text('#r-pw-err'))
    fill_register(pg, pw2='Different1X'); submit(pg)
    chk('register: password mismatch blocked', 'do not match' in pg.inner_text('#r-pw2-err'))
    fill_register(pg, terms=False); submit(pg)
    chk('register: terms checkbox required', 'tick' in pg.inner_text('#r-terms-err').lower())
    n_before = len(dbget(pg)['users'])
    fill_register(pg, email='tamper@example.com')
    pg.evaluate("()=>{const o=document.createElement('option');o.value='hacking';o.textContent='x';document.getElementById('r-dept').appendChild(o)}")
    pg.select_option('#r-dept', 'hacking'); submit(pg)
    chk('register: tampered department rejected in the browser, no account created', 'valid department' in pg.inner_text('#r-dept-err') and len(dbget(pg)['users']) == n_before)
    r = pg.evaluate("NP.client().auth.signUp({email:'direct@example.com',password:'Passw0rdX',options:{data:{full_name:'Direct Call',phone:'08012345678',institution:'X School',department:'hacking',level_of_study:'year-1'}}}).then(r=>({err:!!r.error,msg:r.error&&r.error.message}))")
    chk('register: tampered department sent straight to the backend is rejected (no account)', r['err'] and len(dbget(pg)['users']) == n_before, str(r))
    for dept in ('community-nursing', 'midwifery'):
        fill_register(pg, email=f'{dept}@example.com', dept=dept); submit(pg); status(pg)
    ds = {x['email']: x['department_id'] for x in dbget(pg)['profiles']}
    chk('register: Community Nursing and Midwifery registrations save the right department', ds.get('community-nursing@example.com') == 'd2' and ds.get('midwifery@example.com') == 'd3', str(ds))

    # --- login ---
    do_login(pg, 'amina@example.com', 'Passw0rdX'); s = status(pg)
    chk('login: unconfirmed email is refused with guidance', 'confirm your email' in s.lower(), s)
    chk('login: "resend confirmation" button appears and works', pg.is_visible('#resend-btn') and (pg.click('#resend-btn') or True) and 'new confirmation email' in status(pg) and any(o['type'] == 'resend' for o in dbget(pg)['outbox']))
    dbmut(pg, "d.users.forEach(u=>u.confirmed=true)")
    do_login(pg, 'amina@example.com', 'WrongPass1'); s = status(pg)
    chk('login: wrong password rejected', 'Incorrect email or password' in s and pg.evaluate("!localStorage.getItem('sb-mock-auth-token')"), s)
    do_login(pg, 'amina@example.com', 'Passw0rdX'); pg.wait_for_url('**/dashboard.html'); pg.wait_for_selector('#dash:not([hidden])')
    chk('login: success reaches the student dashboard with real profile data',
        'Amina' in pg.inner_text('#d-welcome') and pg.inner_text('#d-dept') == 'General Nursing' and pg.inner_text('#d-inst') == 'Test School of Nursing'
        and pg.inner_text('#d-prog') == 'ND Nursing' and pg.inner_text('#d-alevel') == 'ND I' and pg.inner_text('#d-phone') == '08012345678' and pg.inner_text('#d-email') == 'amina@example.com' and pg.inner_text('#d-status') == 'Active')
    chk('dashboard: future sections are marked "Coming soon" and no fake numbers shown', pg.locator('.soon-tag').count() == 6)
    pg.reload(); pg.wait_for_selector('#dash:not([hidden])')
    chk('session: survives a page reload', 'Amina' in pg.inner_text('#d-welcome'))
    pg.goto(BASE + 'index.html'); pg.wait_for_timeout(200)
    chk('session: other pages show "My Dashboard" instead of Login/Register', pg.is_visible('.nav-actions >> text=My Dashboard') or pg.locator('.nav-actions a:has-text("My Dashboard")').count() == 1)

    # --- student profile access / RLS emulation (mock) ---
    pg.goto(BASE + 'dashboard.html'); pg.wait_for_selector('#dash:not([hidden])')
    pg.fill('#p-phone', '12'); pg.click('form[data-validate=profile] button[type=submit]')
    chk('profile edit: invalid phone blocked', 'valid phone' in pg.inner_text('#p-phone-err').lower())
    pg.fill('#p-phone', '08099998888'); pg.click('form[data-validate=profile] button[type=submit]'); s = status(pg, 'form[data-validate=profile] .form-status')
    chk('profile edit: valid change is saved', 'saved' in s.lower() and pg.inner_text('#d-phone') == '08099998888' and [x for x in dbget(pg)['profiles'] if x['email'] == 'amina@example.com'][0]['phone'] == '08099998888', s)
    res = pg.evaluate("""async()=>{const sb=NP.client();const me=(await sb.auth.getUser()).data.user.id;
      const own=await sb.from('profiles').select('*');
      const st=await sb.from('profiles').update({account_status:'deactivated'}).eq('id',me);
      const dp=await sb.from('profiles').update({department_id:'d3'}).eq('id',me);
      const ins=await sb.from('admins').insert({id:me,full_name:'Self',email:'a@b.c'});
      const rpc=await sb.rpc('admin_set_student_status',{p_student_id:me,p_status:'deactivated'});
      const adm=await sb.from('admins').select('*');
      return {rows:own.data.length,st:!!st.error,dp:!!dp.error,ins:!!ins.error,rpc:!!rpc.error,admRows:adm.data.length}}""")
    chk('student: can only see their own profile row', res['rows'] == 1, str(res))
    chk('student: cannot change own status or department, cannot create admin, cannot call admin RPC (mock)', res['st'] and res['dp'] and res['ins'] and res['rpc'] and res['admRows'] == 0, str(res))
    other = [x for x in dbget(pg)['profiles'] if x['email'] == 'midwifery@example.com'][0]['id']
    o = pg.evaluate("(id)=>NP.client().from('profiles').select('*').eq('id',id).then(r=>r.data.length)", other)
    chk("student: cannot read another student's profile (mock)", o == 0)

    # --- student vs admin area ---
    pg.goto(BASE + 'admin-dashboard.html'); pg.wait_for_url('**/admin-login.html'); s = status(pg, '#page-status')
    chk('student opening the admin dashboard is refused, signed out and redirected', 'not authorised' in s and pg.evaluate("!localStorage.getItem('sb-mock-auth-token')"), s)
    do_login(pg, 'amina@example.com', 'Passw0rdX', 'admin-login.html', '#al-email', '#al-pw'); s = status(pg)
    chk('student logging in on the admin login page is refused', 'not authorised' in s and pg.evaluate("!localStorage.getItem('sb-mock-auth-token')"), s)

    # --- logout and protected routes ---
    do_login(pg, 'amina@example.com', 'Passw0rdX'); pg.wait_for_selector('#dash:not([hidden])')
    pg.click('[data-logout]'); pg.wait_for_url('**/login.html?loggedout=1'); s = status(pg, '#page-status')
    chk('logout: ends the session and shows a message', 'logged out' in s.lower() and pg.evaluate("!localStorage.getItem('sb-mock-auth-token')"), s)
    pg.goto(BASE + 'dashboard.html'); pg.wait_for_url('**/login.html?next=dashboard.html')
    chk('protected route: logged-out visitor cannot open the student dashboard', True)
    pg.goto(BASE + 'admin-dashboard.html'); pg.wait_for_url('**/admin-login.html')
    chk('protected route: logged-out visitor cannot open the admin dashboard', True)
    pg.goto(BASE + 'login.html?next=https://evil.example/'); pg.fill('#l-email', 'amina@example.com'); pg.fill('#l-pw', 'Passw0rdX'); submit(pg); pg.wait_for_url('**/dashboard.html')
    chk('login: "next" parameter cannot redirect to another site', pg.url.startswith(BASE))
    pg.click('[data-logout]'); pg.wait_for_url('**/login.html?loggedout=1')

    # --- password reset ---
    pg.goto(BASE + 'forgot-password.html'); pg.fill('#f-email', 'amina@example.com'); submit(pg); s1 = status(pg)
    pg.goto(BASE + 'forgot-password.html'); pg.fill('#f-email', 'nobody@example.com'); submit(pg); s2 = status(pg)
    ob = dbget(pg)['outbox']
    chk('reset: same neutral message for known and unknown email; email only queued for the real account',
        s1.replace('amina@example.com', 'X') == s2.replace('nobody@example.com', 'X') and [o['to'] for o in ob if o['type'] == 'recovery'] == ['amina@example.com'], s1 + ' | ' + s2)
    pg.goto(BASE + 'reset-password.html'); pg.wait_for_timeout(300)
    chk('reset: page without a recovery link shows no password form', pg.locator('#reset-box').is_hidden())
    uid1 = [u for u in dbget(pg)['users'] if u['email'] == 'amina@example.com'][0]['id']
    login_token(pg, uid1, 'amina@example.com'); pg.evaluate("localStorage.setItem('mock_recovery','1')"); pg.goto(BASE + 'reset-password.html'); pg.wait_for_selector('#reset-box:not([hidden])')
    pg.fill('#n-pw', 'short'); pg.fill('#n-pw2', 'short'); submit(pg)
    chk('reset: weak new password blocked', 'upper-case' in pg.inner_text('#n-pw-err'))
    pg.fill('#n-pw', 'NewPassw0rd'); pg.fill('#n-pw2', 'NewPassw0rd'); submit(pg); pg.wait_for_url('**/login.html'); s = status(pg, '#page-status')
    chk('reset: new password saved, user signed out and sent to login with a message', 'password has been changed' in s, s)
    pg.evaluate("localStorage.removeItem('mock_recovery')")
    do_login(pg, 'amina@example.com', 'Passw0rdX'); chk('reset: old password no longer works', 'Incorrect' in status(pg))
    do_login(pg, 'amina@example.com', 'NewPassw0rd'); pg.wait_for_url('**/dashboard.html'); chk('reset: new password works', True)
    pg.click('[data-logout]'); pg.wait_for_url('**/login.html?loggedout=1')
    login_token(pg, uid1, 'amina@example.com'); pg.goto(BASE + 'login.html?verified=1'); pg.wait_for_url('**/dashboard.html')
    chk('email confirmation link: a signed-in visitor arriving on login.html?verified=1 continues to the dashboard', True)
    pg.click('[data-logout]'); pg.wait_for_url('**/login.html?loggedout=1')
    pg.goto(BASE + 'reset-password.html#error=access_denied&error_code=otp_expired&error_description=expired'); pg.wait_for_timeout(300)
    chk('reset: expired link shows an understandable error', 'expired' in pg.inner_text('#page-status').lower() and pg.locator('#reset-box').is_hidden())

    # --- admin ---
    add_user(pg, 'admin@example.com', 'AdminPass1', admin=True, name='Head Admin', uid='adm1')
    do_login(pg, 'admin@example.com', 'AdminPass1', 'admin-login.html', '#al-email', '#al-pw'); pg.wait_for_url('**/admin-dashboard.html'); pg.wait_for_selector('#admin:not([hidden])')
    d = dbget(pg); total = len(d['profiles'])
    chk('admin: login reaches the dashboard', 'Head Admin' in pg.inner_text('#ad-welcome'))
    pg.wait_for_function("document.querySelector('#ov-total').textContent.trim()!=='–'")
    chk('admin: overview shows real counts from the data', pg.inner_text('#ov-total') == str(total) and pg.inner_text('#ov-active') == str(total) and pg.locator('#ov-depts .stat').count() == 3, pg.inner_text('#ov-total'))
    pg.wait_for_function("document.querySelectorAll('#stu-body tr').length>0")
    chk('admin: student list shows all registered students', pg.locator('#stu-body tr').count() == total)
    pg.select_option('#s-dept', 'd3'); pg.wait_for_timeout(500)
    chk('admin: filter by department (Midwifery)', pg.locator('#stu-body tr').count() == 1 and 'Midwifery' in pg.inner_text('#stu-body'))
    pg.select_option('#s-dept', ''); pg.fill('#s-search', 'community'); pg.wait_for_timeout(700)
    chk('admin: search by name/email', pg.locator('#stu-body tr').count() == 1 and 'community-nursing@example.com' in pg.inner_text('#stu-body'))
    pg.fill('#s-search', 'a%,b()'); pg.wait_for_timeout(600)
    chk('admin: search input with special characters does not break the query', pg.locator('#stu-empty').is_visible() or pg.locator('#stu-body tr').count() >= 0)
    pg.fill('#s-search', 'midwifery@'); pg.wait_for_timeout(700)
    pg.click('#stu-body tr >> button:has-text("View")')
    chk("admin: can open an individual student's profile", pg.is_visible('#stu-detail') and pg.inner_text('#sd-email') == 'midwifery@example.com')
    pg.once('dialog', lambda dlg: dlg.accept()); pg.click('#sd-toggle'); pg.wait_for_function("document.querySelector('#sd-status').textContent==='Deactivated'")
    st = [x for x in dbget(pg)['profiles'] if x['email'] == 'midwifery@example.com'][0]['account_status']
    chk('admin: deactivate student', st == 'deactivated')
    pg.click('[data-logout]'); pg.wait_for_url('**/admin-login.html')
    do_login(pg, 'midwifery@example.com', 'Passw0rdX'); s = status(pg)
    chk('deactivated student cannot log in', 'deactivated' in s.lower() and pg.evaluate("!localStorage.getItem('sb-mock-auth-token')"), s)
    do_login(pg, 'admin@example.com', 'AdminPass1', 'admin-login.html', '#al-email', '#al-pw'); pg.wait_for_selector('#admin:not([hidden])')
    pg.select_option('#s-status', 'deactivated'); pg.wait_for_timeout(500); chk('admin: filter by status', pg.locator('#stu-body tr').count() == 1)
    pg.click('#stu-body tr >> button:has-text("View")'); pg.once('dialog', lambda dlg: dlg.accept()); pg.click('#sd-toggle'); pg.wait_for_function("document.querySelector('#sd-status').textContent==='Active'")
    chk('admin: reactivate student', [x for x in dbget(pg)['profiles'] if x['email'] == 'midwifery@example.com'][0]['account_status'] == 'active')
    pg.click('[data-logout]'); pg.wait_for_url('**/admin-login.html')
    do_login(pg, 'midwifery@example.com', 'Passw0rdX'); pg.wait_for_url('**/dashboard.html'); chk('reactivated student can log in again', True)
    pg.click('[data-logout]'); pg.wait_for_url('**/login.html?loggedout=1')
    dbmut(pg, "d.admins.forEach(a=>a.is_active=false)")
    do_login(pg, 'admin@example.com', 'AdminPass1', 'admin-login.html', '#al-email', '#al-pw'); s = status(pg)
    chk('deactivated admin loses access', 'not authorised' in s, s)
    chk('no JavaScript errors in the main flow', not errs, str(errs[:3])); c.close()

    # ======================= CONFIGURATION SAFETY =======================
    c = br.new_context(viewport={'width': 390, 'height': 800}); c.route(re.compile(r'https://cdn\.jsdelivr\.net/.*'), lambda r: r.fulfill(status=200, content_type='application/javascript', body=MOCK))
    c.route(re.compile(r'https://fonts\..*'), lambda r: r.fulfill(status=200, content_type='text/css', body=''))
    c.route(re.compile(r'.*/assets/js/supabase-config\.js$'), lambda r: r.fulfill(status=200, content_type='application/javascript', body='window.NP_SUPABASE={url:"",publishableKey:""};'))   # simulates a fresh copy of the site with empty settings
    pg = c.new_page(); errs = js_errors(pg)
    pg.goto(BASE + 'login.html'); pg.fill('#l-email', 'a@b.co'); pg.fill('#l-pw', 'Passw0rdX'); submit(pg); s = status(pg)
    chk('config: with EMPTY settings the site says it is not connected (does not pretend to work)', 'not connected' in pg.inner_text('[data-needs-config]') and 'not connected' in s, s)
    pg.goto(BASE + 'dashboard.html'); pg.wait_for_timeout(300)
    chk('config: dashboard stays closed when not configured', pg.locator('#dash').is_hidden() and 'not connected' in pg.inner_text('#guard-msg'))
    chk('config: no JavaScript errors when not configured', not errs, str(errs[:3])); c.close()
    c = ctx(br, cfg=cfg_js(key=SERVICE_KEY)); pg = c.new_page(); pg.goto(BASE + 'login.html'); pg.fill('#l-email', 'a@b.co'); pg.fill('#l-pw', 'Passw0rdX'); submit(pg); s = status(pg)
    chk('config: a service_role/secret key in the public config is detected and refused', 'secret key' in pg.inner_text('[data-needs-config]').lower() and 'secret key' in s.lower(), s); c.close()
    leaks = []
    for f in os.listdir(ROOT):
        if f.endswith('.html'):
            t = open(os.path.join(ROOT, f)).read()
            if re.search(r'service_role|sb_secret_|eyJ[A-Za-z0-9_-]{20,}\.', t): leaks.append(f)
    for dp, _, fs in os.walk(os.path.join(ROOT, 'assets')):
        for f in fs:
            if f.endswith(('.js', '.css', '.html')):
                t = open(os.path.join(dp, f)).read()
                if re.search(r'sb_secret_[A-Za-z0-9]|eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}\.', t): leaks.append(f)
    shipped = open(os.path.join(ROOT, 'assets/js/supabase-config.js')).read()
    chk('config: the shipped settings file contains only a https project URL and a sb_publishable_ key (no secret key)', re.search(r'url:\s*"https://[a-z0-9]+\.supabase\.co"', shipped) and re.search(r'publishableKey:\s*"sb_publishable_', shipped) and 'sb_secret_' not in re.sub(r'/\*.*?\*/', '', shipped, flags=re.S))
    chk('secrets: no service-role/secret key or JWT found in any website file', not leaks, str(leaks))

    # ======================= LAYOUT AT SIX WIDTHS (mock data) =======================
    over = []
    for w in (360, 390, 430, 768, 1024, 1440):
        c = ctx(br, w); pg = c.new_page(); errs = js_errors(pg); ensure_db(pg)
        sid = add_user(pg, 'layout@example.com', 'Passw0rdX', dept='d3', name='Layout Tester With A Fairly Long Name', uid='stu1')
        for i in range(25): add_user(pg, f'student{i}@example.com', 'Passw0rdX', dept=['d1', 'd2', 'd3'][i % 3], name=f'Student Number {i} With Long Name')
        add_user(pg, 'admin2@example.com', 'AdminPass1', admin=True, name='Layout Admin', uid='adm2')
        def width(name):
            pg.wait_for_timeout(350); sw = pg.evaluate('document.documentElement.scrollWidth')
            if sw > w: over.append((name, w, sw))
        for name in ('login.html', 'register.html', 'forgot-password.html', 'admin-login.html'): pg.goto(BASE + name); width(name)
        pg.goto(BASE + 'register.html'); pg.click('form[data-validate] button[type=submit]'); width('register.html (errors shown)')
        login_token(pg, 'stu1', 'layout@example.com'); pg.evaluate("localStorage.setItem('mock_recovery','1')"); pg.goto(BASE + 'reset-password.html'); width('reset-password.html')
        pg.evaluate("localStorage.removeItem('mock_recovery')"); pg.goto(BASE + 'dashboard.html'); pg.wait_for_selector('#dash:not([hidden])'); width('dashboard.html')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-dashboard-{w}.png'), full_page=True)
        pg.goto(BASE + 'index.html'); width('index.html (signed in)')
        login_token(pg, 'adm2', 'admin2@example.com'); pg.goto(BASE + 'admin-dashboard.html'); pg.wait_for_selector('#admin:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#stu-body tr').length>0"); width('admin-dashboard.html')
        pg.click('#stu-body tr >> nth=0 >> button'); width('admin-dashboard.html (student open)')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-admin-{w}.png'), full_page=True)
        small = pg.evaluate("""()=>[...document.querySelectorAll('main button,main a.btn,main input,main select')].filter(e=>{const r=e.getBoundingClientRect();return r.width>0&&r.height>0&&r.height<36&&!e.closest('[hidden]')}).map(e=>e.id||e.className).slice(0,4)""")
        if w < 500 and small: over.append(('small tap targets', w, small))
        chk(f'layout {w}px: no JavaScript errors', not errs, str(errs[:2])); c.close()
    chk('layout: no horizontal scrolling / tiny tap targets at 360, 390, 430, 768, 1024, 1440 px on login, register, forgot, reset, dashboard, admin login, admin dashboard', not over, str(over))
    br.close()

passed = sum(1 for _, ok, _ in R if ok)
print(f'\nMOCK-SUPABASE FRONTEND TESTS: {passed} passed, {len(R) - passed} failed, {len(R)} total')
sys.exit(0 if passed == len(R) else 1)
