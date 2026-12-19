"""
NursePoint Academy - Phase 6 FRONTEND tests (programmes, levels, semesters, registration, profile, admin) using a MOCKED Supabase
(tests/mock-supabase.js) that SIMULATES migration 0013. Tests website behaviour only; NOT real Supabase.
Database/RLS rules: supabase/tests/run_local_db_tests.sh (local PostgreSQL, not Supabase).
Run:  python3 tests/run_mock_tests_phase6.py
"""
import os, sys, json, base64, threading, functools, http.server, re
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
CHROME = os.environ.get('CHROME_PATH', '/usr/bin/google-chrome')
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8768), functools.partial(QuietHandler, directory=ROOT))
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8768/'
MOCK = open(os.path.join(HERE, 'mock-supabase.js')).read()
def cfg_js(key='sb_publishable_mockkey', url='https://mock.supabase.co'): return f"window.NP_SUPABASE={{url:{json.dumps(url)}, publishableKey:{json.dumps(key)}}};"
def b64(o): return base64.urlsafe_b64encode(json.dumps(o).encode()).decode().rstrip('=')
SERVICE_KEY = f"{b64({'alg':'HS256'})}.{b64({'role':'service_role'})}.sig"

PNG = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==')
R = []
def chk(name, cond, detail=''):
    R.append((name, bool(cond), detail)); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else f'  -> {detail}'))

def ctx(br, w=390, cfg=None, touch=True):
    c = br.new_context(viewport={'width': w, 'height': 800}, has_touch=touch and w < 500, is_mobile=touch and w < 500)
    c.route(re.compile(r'https://cdn\.jsdelivr\.net/.*'), lambda r: r.fulfill(status=200, content_type='application/javascript', body=MOCK))
    c.route(re.compile(r'.*/assets/js/supabase-config\.js$'), lambda r: r.fulfill(status=200, content_type='application/javascript', body=cfg if cfg is not None else cfg_js()))
    c.route(re.compile(r'https://mock\.supabase\.co/storage/.*'), lambda r: r.fulfill(status=200, content_type='image/png', body=PNG))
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
def fill_register(pg, name='Amina Yusuf', email='amina@example.com', phone='08012345678', pw='Passw0rdX', dept='general-nursing', level='year-2', inst='Test School of Nursing', pw2=None, terms=True):
    pg.goto(BASE + 'register.html')
    pg.fill('#r-name', name); pg.fill('#r-email', email); pg.fill('#r-phone', phone); pg.fill('#r-pw', pw); pg.fill('#r-pw2', pw2 or pw)
    pg.select_option('#r-dept', dept); pg.select_option('#r-level', level); pg.fill('#r-inst', inst)
    if terms: pg.check('#r-terms')
def submit(pg): pg.click('form[data-validate] button[type=submit]')
def status(pg, sel='form[data-validate] .form-status'): pg.wait_for_function("(s)=>{const e=document.querySelector(s);return e&&e.textContent.trim().length>0}", arg=sel, timeout=5000); return pg.inner_text(sel)
def do_login(pg, email, pw, page='login.html', ef='#l-email', pf='#l-pw'):
    pg.goto(BASE + page); pg.fill(ef, email); pg.fill(pf, pw); submit(pg)

def fill_reg(pg, dept, prog=None, level=None, sem=None, email='amina@example.com', name='Amina Yusuf'):
    pg.goto(BASE + 'register.html'); pg.wait_for_timeout(300)
    pg.fill('#r-name', name); pg.fill('#r-email', email); pg.fill('#r-phone', '08012345678'); pg.fill('#r-pw', 'Passw0rdX'); pg.fill('#r-pw2', 'Passw0rdX')
    pg.select_option('#r-dept', dept); pg.fill('#r-inst', 'Test School of Nursing')
    if prog: pg.select_option('#r-prog', value=pg.evaluate("(n)=>[...document.querySelectorAll('#r-prog option')].filter(o=>o.textContent.startsWith(n))[0].value", prog))
    if level: pg.select_option('#r-alevel', label=level)
    if sem: pg.select_option('#r-sem', label=sem)
    pg.check('#r-terms')
def opts(pg, sel): return pg.eval_on_selector_all(sel + ' option', 'e=>e.map(x=>x.textContent)')
def vis(pg, sel): return pg.is_visible(sel)
def seed_admin(pg):
    ensure_db(pg); a = add_user(pg, 'admin@t.test', 'Passw0rdX', admin=True, name='Admin One'); return a
def overflow(pg): return pg.evaluate("document.documentElement.scrollWidth > document.documentElement.clientWidth + 1")

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])

    # ---------- registration UI ----------
    c = ctx(br); pg = c.new_page(); errs = js_errors(pg)
    pg.goto(BASE + 'register.html'); pg.wait_for_timeout(300)
    chk('register: academic fields hidden before a department is chosen', not vis(pg, '#r-prog') and not vis(pg, '#r-alevel') and not vis(pg, '#r-sem'))
    pg.select_option('#r-dept', 'general-nursing')
    chk('General Nursing shows ND Nursing and HND Nursing only', opts(pg, '#r-prog') == ['Select…', 'ND Nursing', 'HND Nursing'], str(opts(pg, '#r-prog')))
    chk('HND Nursing is a programme under General Nursing (not a department)', 'HND Nursing' in opts(pg, '#r-prog') and len(opts(pg, '#r-dept')) == 4)
    chk('levels hidden until programme chosen', not vis(pg, '#r-alevel'))
    pg.select_option('#r-prog', label='HND Nursing')
    chk('HND Nursing levels are HND I and HND II', opts(pg, '#r-alevel') == ['Select…', 'HND I', 'HND II'], str(opts(pg, '#r-alevel')))
    pg.select_option('#r-alevel', label='HND II')
    chk('semesters are First and Second Semester', opts(pg, '#r-sem') == ['Select…', 'First Semester', 'Second Semester'], str(opts(pg, '#r-sem')))
    pg.select_option('#r-prog', label='ND Nursing')
    chk('changing programme resets levels (ND I/ND II)', opts(pg, '#r-alevel') == ['Select…', 'ND I', 'ND II'] and pg.input_value('#r-sem') == '')
    pg.select_option('#r-dept', 'community-nursing')
    chk('Community Nursing shows its pending programme', len(opts(pg, '#r-prog')) == 2 and 'pending' in opts(pg, '#r-prog')[1], str(opts(pg, '#r-prog')))
    pg.select_option('#r-prog', index=1)
    chk('pending programme: no levels/semesters offered, explanation shown', not vis(pg, '#r-alevel') and not vis(pg, '#r-sem') and 'still being verified' in pg.inner_text('#r-acad-note'))
    pg.select_option('#r-dept', 'midwifery')
    o = opts(pg, '#r-prog'); chk('Midwifery shows Basic Midwifery and ND Community Midwifery (both pending)', len(o) == 3 and 'Basic Midwifery' in o[1] and 'ND Community Midwifery' in o[2], str(o))
    chk('no fake levels for pending midwifery programmes', not vis(pg, '#r-alevel'))
    chk('legacy Level of study field removed from registration', pg.query_selector('#r-level') is None)
    chk('register: no JS errors', not errs, str(errs)); c.close()

    # ---------- registration flows ----------
    c = ctx(br); pg = c.new_page(); js_errors(pg)
    fill_reg(pg, 'general-nursing', 'ND Nursing', 'ND I', 'Second Semester', email='nd1@example.com'); submit(pg); status(pg)
    d = dbget(pg); pr = [x for x in d['profiles'] if x['email'] == 'nd1@example.com'][0]
    chk('register ND I / Second Semester stores programme, level, semester', pr['programme_id'] == 'pr-nd' and pr['level_id'] == 'lv-nd-I' and pr['semester_id'] == 'sm-nd-I-2', json.dumps(pr))
    chk('legacy level_of_study not required for new students', pr.get('level_of_study') in (None, ''))
    fill_reg(pg, 'midwifery', 'Basic Midwifery', email='bm@example.com'); submit(pg); status(pg)
    d = dbget(pg); pr = [x for x in d['profiles'] if x['email'] == 'bm@example.com'][0]
    chk('register pending programme: programme only, no level/semester invented', pr['programme_id'] == 'pr-bm' and not pr['level_id'] and not pr['semester_id'])
    fill_reg(pg, 'general-nursing', 'ND Nursing', email='nolevel@example.com'); submit(pg); t = status(pg)
    chk('verified programme without level/semester is blocked in the form', 'correct' in t.lower() and not [x for x in dbget(pg)['profiles'] if x['email'] == 'nolevel@example.com'])
    pg.goto(BASE + 'register.html'); pg.wait_for_timeout(200); pg.select_option('#r-dept', 'general-nursing'); pg.fill('#r-name', 'Test Person'); submit(pg)
    chk('programme is required when programmes exist', 'required' in pg.inner_text('#r-prog-err').lower())
    # backend rejects direct API calls
    res = pg.evaluate("""async()=>{const sb=NP.client();const bad=[
      {department:'general-nursing',programme:'nd-nursing',level:'HND I',semester:'1'},
      {department:'midwifery',programme:'nd-nursing',level:'ND I',semester:'1'},
      {department:'general-nursing',programme:'nd-nursing'},
      {department:'community-nursing',programme:'community-nursing',level:'ND I',semester:'1'},
      {department:'general-nursing',level:'ND I',semester:'1'},
      {department:'general-nursing',programme:'nd-nursing',level:'ND I',semester:'3'}];
      const out=[];let i=0;for(const b of bad){i++;const r=await sb.auth.signUp({email:'bad'+i+'@x.com',password:'Passw0rdX',options:{data:Object.assign({full_name:'Bad Person',phone:'08011112222',institution:'Some School'},b)}});out.push(!!r.error)}return out}""")
    chk('backend rejects all 6 invalid sign-up combinations', all(res), str(res))
    c.close()

    # ---------- existing student: complete academic profile ----------
    c = ctx(br); pg = c.new_page(); errs = js_errors(pg)
    ensure_db(pg); sid = add_user(pg, 'old@t.test', 'Passw0rdX', dept='d1', name='Old Student'); login_token(pg, sid)
    pg.goto(BASE + 'dashboard.html'); pg.wait_for_selector('#dash:not([hidden])'); pg.wait_for_timeout(400)
    chk('existing student NOT auto-assigned', dbget(pg)['profiles'][0].get('programme_id') in (None, ''))
    chk('existing student sees the complete-your-profile prompt', vis(pg, '#acad-prompt') and vis(pg, '#acad-card'))
    chk('dashboard shows Not set for programme', pg.inner_text('#d-prog') == 'Not set')
    pg.select_option('#ap-prog', label='ND Nursing'); pg.select_option('#ap-level', label='ND II'); pg.select_option('#ap-sem', label='First Semester')
    pg.click('#acad-card button[type=submit]'); status(pg, '#acad-card .form-status'); pg.wait_for_timeout(300)
    chk('academic profile saved and displayed', pg.inner_text('#d-prog') == 'ND Nursing' and pg.inner_text('#d-alevel') == 'ND II' and pg.inner_text('#d-sem') == 'First Semester')
    chk('prompt disappears once complete', not vis(pg, '#acad-prompt'))
    chk('programme locked after selection', pg.is_disabled('#ap-prog'))
    pg.select_option('#ap-level', label='ND I'); pg.select_option('#ap-sem', label='Second Semester'); pg.click('#acad-card button[type=submit]'); status(pg, '#acad-card .form-status'); pg.wait_for_timeout(300)
    chk('student may move level/semester within own programme', pg.inner_text('#d-alevel') == 'ND I')
    r = pg.evaluate("async()=>{const sb=NP.client();const a=await sb.rpc('set_my_academic_profile',{p_programme:'pr-hnd',p_level:'lv-hnd-I',p_semester:'sm-hnd-I-1'});const b=await sb.rpc('set_my_academic_profile',{p_programme:'pr-nd',p_level:'lv-hnd-I',p_semester:'sm-hnd-I-1'});const c=await sb.from('profiles').update({programme_id:'pr-hnd'}).eq('id','"+sid+"').select('id');const d=await sb.from('programmes').update({name:'Hacked'}).eq('id','pr-nd').select('id');return [a.error&&a.error.code,b.error&&b.error.code,c.error&&c.error.code,(d.data||[]).length,!!d.error]}")
    chk('student cannot change programme, mix levels, self-assign by direct update, or edit programmes', r[0] == '42501' and r[1] == '22023' and r[2] == '42501' and r[3] == 0, str(r))
    chk('student: no JS errors', not errs, str(errs)); c.close()

    c = ctx(br); pg = c.new_page(); js_errors(pg)
    ensure_db(pg); sid = add_user(pg, 'cn@t.test', 'Passw0rdX', dept='d2', name='Comm Student'); login_token(pg, sid)
    pg.goto(BASE + 'dashboard.html'); pg.wait_for_selector('#dash:not([hidden])'); pg.wait_for_timeout(400)
    pg.select_option('#ap-prog', index=1); chk('pending programme in dashboard: level/semester hidden', not vis(pg, '#ap-level') and not vis(pg, '#ap-sem'))
    pg.click('#acad-card button[type=submit]'); status(pg, '#acad-card .form-status'); pg.wait_for_timeout(300)
    chk('pending programme saved without inventing levels; labelled pending', 'pending' in pg.inner_text('#d-prog') and pg.inner_text('#d-alevel') == 'Pending verification')
    c.close()

    # ---------- admin programmes ----------
    c = ctx(br); pg = c.new_page(); errs = js_errors(pg)
    aid = seed_admin(pg); login_token(pg, aid, 'admin@t.test')
    pg.goto(BASE + 'admin-programmes.html'); pg.wait_for_selector('#admin-prog:not([hidden])'); pg.wait_for_timeout(300)
    rows = pg.eval_on_selector_all('#pr-body tr', 'r=>r.map(x=>x.innerText.replace(/\\s+/g," "))')
    chk('admin sees all 5 programmes', len(rows) == 5, str(rows))
    chk('Verified/Pending badges shown', sum('Verified' in r for r in rows) == 2 and sum('Pending verification' in r for r in rows) == 3, str(rows))
    pg.click('button[aria-label="Manage ND Nursing"]'); pg.wait_for_timeout(200)
    chk('verified programme structure is locked', vis(pg, '#pe-lock') and not vis(pg, '#pe-add'))
    chk('ND Nursing shows ND I and ND II', 'ND I' in pg.inner_text('#pe-levels') and 'ND II' in pg.inner_text('#pe-levels'))
    pg.click('#pe-back'); pg.click('button[aria-label="Manage HND Nursing"]'); pg.wait_for_timeout(200)
    chk('HND attachment recorded separately', 'clinical attachment' in pg.inner_text('#pe-att').lower())
    pg.click('#pe-back'); pg.click('button[aria-label="Manage Community Nursing"]'); pg.wait_for_timeout(200)
    chk('pending programme: structure editable, nothing invented', vis(pg, '#pe-add') and 'No levels yet' in pg.inner_text('#pe-levels'))
    pg.select_option('#pe-vstatus', 'verified'); pg.fill('#pe-duration', '2'); pg.fill('#pe-source', 'Some official source'); pg.click('#pe-form button[type=submit]'); t = status(pg, '#pe-form .form-status')
    chk('cannot verify a programme without levels', 'level' in t.lower(), t)
    pg.fill('#lv-code', 'Year 1'); pg.fill('#lv-name', 'Year 1'); pg.click('form[data-validate=level] button[type=submit]'); status(pg, 'form[data-validate=level] .form-status'); pg.wait_for_timeout(200)
    pg.select_option('#sm-level', index=1); pg.select_option('#sm-number', '1'); pg.fill('#sm-name', 'First Semester'); pg.click('form[data-validate=semester] button[type=submit]'); status(pg, 'form[data-validate=semester] .form-status'); pg.wait_for_timeout(200)
    chk('admin can add level and semester to a pending programme', 'Year 1' in pg.inner_text('#pe-levels') and 'First Semester' in pg.inner_text('#pe-levels'))
    pg.select_option('#pe-vstatus', 'verified'); pg.click('#pe-form button[type=submit]'); status(pg, '#pe-form .form-status'); pg.wait_for_timeout(300)
    chk('admin verifies programme once structure is complete', dbget(pg)['programmes'][2]['verification_status'] == 'verified' and vis(pg, '#pe-lock'))
    pg.click('#pe-back'); pg.click('#pr-new'); pg.select_option('#pe-dept', 'midwifery'); pg.fill('#pe-slug', 'test-prog'); pg.fill('#pe-name', 'Test Programme'); pg.click('#pe-form button[type=submit]'); status(pg, '#pe-form .form-status'); pg.wait_for_timeout(300)
    chk('admin creates a new draft programme', any(x['slug'] == 'test-prog' and x['status'] == 'draft' and x['verification_status'] == 'pending' for x in dbget(pg)['programmes']))
    chk('audit trail recorded', len(dbget(pg)['audit6']) >= 4)
    chk('admin programmes: no JS errors', not errs, str(errs)); c.close()

    # non-admin cannot use admin page / tables
    c = ctx(br); pg = c.new_page(); js_errors(pg)
    ensure_db(pg); sid = add_user(pg, 's@t.test', 'Passw0rdX'); login_token(pg, sid)
    pg.goto(BASE + 'admin-programmes.html'); pg.wait_for_url(re.compile('admin-login'), timeout=5000)
    chk('student redirected away from admin programmes page', 'admin-login' in pg.url)
    r = pg.evaluate("async()=>{const sb=NP.client();const a=await sb.from('programmes').select('id');const b=await sb.from('programmes').insert({slug:'zz',name:'ZZ'}).select('id');const c=await sb.rpc('admin_programme_catalog');const d=await sb.rpc('admin_set_student_academic',{p_student:'x',p_department:'d1',p_programme:null,p_level:null,p_semester:null});const e=await sb.from('academic_audit_log').select('id');return [(a.data||[]).length,!!b.error,c.error&&c.error.code,d.error&&d.error.code,(e.data||[]).length]}")
    chk('student RLS: no programme rows, insert denied, admin RPCs denied, audit log empty', r == [0, True, '42501', '42501', 0], str(r)); c.close()

    # ---------- admin students + courses ----------
    c = ctx(br); pg = c.new_page(); errs = js_errors(pg)
    aid = seed_admin(pg); sid = add_user(pg, 'stud@t.test', 'Passw0rdX', dept='d1', name='Placement Student'); login_token(pg, aid, 'admin@t.test')
    pg.goto(BASE + 'admin-dashboard.html'); pg.wait_for_selector('#admin:not([hidden])'); pg.wait_for_timeout(400)
    chk('admin student list shows Not set for unplaced students', 'Not set' in pg.inner_text('#stu-body'))
    pg.click('button[aria-label="View Placement Student"]'); pg.wait_for_timeout(200)
    pg.select_option('#sa-prog', label='HND Nursing'); pg.select_option('#sa-level', label='HND I'); pg.select_option('#sa-sem', label='Second Semester')
    pg.click('#sd-acad button[type=submit]'); status(pg, '#sd-acad .form-status'); pg.wait_for_timeout(300)
    chk('admin sets student placement', pg.inner_text('#sd-prog') == 'HND Nursing' and pg.inner_text('#sd-alevel') == 'HND I' and pg.inner_text('#sd-sem') == 'Second Semester')
    chk('placement stored', [x for x in dbget(pg)['profiles'] if x['id'] == sid][0]['semester_id'] == 'sm-hnd-I-2')
    chk('admin students: no JS errors', not errs, str(errs))
    pg.goto(BASE + 'admin-courses.html'); pg.wait_for_selector('#admin-courses:not([hidden])'); pg.click('#btn-new'); pg.wait_for_timeout(200)
    pg.fill('#c-title', 'Fundamentals of Nursing'); pg.fill('#c-code', 'GNS 101'); pg.select_option('#c-dept', 'general-nursing'); pg.select_option('#c-prog', label='HND Nursing'); pg.select_option('#c-alevel', label='HND I'); pg.select_option('#c-sem', label='Second Semester'); pg.fill('#c-credits', '3'); pg.select_option('#c-status', 'published')
    pg.click('#course-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])'); pg.wait_for_timeout(300)
    cs = dbget(pg)['courses']; chk('admin creates a course tied to programme/level/semester with credit units', len(cs) == 1 and cs[0]['semester_id'] == 'sm-hnd-I-2' and cs[0]['credit_units'] == 3, json.dumps(cs))
    dbmut(pg, "d.courses.push({id:'c99',code:'ND-1',title:'ND I only',description:'',department_id:'d1',applies_to_all:false,level:'all',duration_weeks:null,cover_image_path:null,learning_objectives:[],status:'published',enrollment_enabled:true,requires_approval:false,programme_id:'pr-nd',academic_level_id:'lv-nd-I',semester_id:'sm-nd-I-1',created_at:new Date().toISOString(),updated_at:new Date().toISOString(),published_at:new Date().toISOString()})")
    c.close()
    c = ctx(br); pg = c.new_page(); errs = js_errors(pg)
    pg.goto(BASE + 'login.html'); pg.evaluate("1")
    # carry DB across contexts by re-seeding is not possible; reuse the same context instead
    c.close()
    c = ctx(br); pg = c.new_page(); js_errors(pg)
    aid = seed_admin(pg); sid = add_user(pg, 'stud@t.test', 'Passw0rdX', dept='d1', name='Placement Student')
    dbmut(pg, f"""d.courses=d.courses||[];const p=d.profiles.filter(x=>x.id=={json.dumps(sid)})[0];p.programme_id='pr-hnd';p.level_id='lv-hnd-I';p.semester_id='sm-hnd-I-2';
    const mk=(id,code,prog,lv,sm)=>d.courses.push({{id,code,title:code,description:'',department_id:'d1',applies_to_all:false,level:'all',duration_weeks:null,cover_image_path:null,learning_objectives:[],status:'published',enrollment_enabled:true,requires_approval:false,programme_id:prog,academic_level_id:lv,semester_id:sm,created_at:new Date().toISOString(),updated_at:new Date().toISOString(),published_at:new Date().toISOString()}});
    mk('c1','HND-S2','pr-hnd','lv-hnd-I','sm-hnd-I-2');mk('c2','HND-S1','pr-hnd','lv-hnd-I','sm-hnd-I-1');mk('c3','ND-ONLY','pr-nd',null,null);mk('c4','DEPT-WIDE',null,null,null);mk('c5','HND-ANY','pr-hnd',null,null)""")
    login_token(pg, sid, 'stud@t.test'); pg.goto(BASE + 'my-courses.html'); pg.wait_for_selector('#mc:not([hidden])'); pg.wait_for_timeout(400)
    txt = pg.inner_text('#mc-grid'); codes = [x for x in ['HND-S2', 'HND-S1', 'ND-ONLY', 'DEPT-WIDE', 'HND-ANY'] if x in txt]
    chk('student sees only courses for own programme/level/semester (+ department-wide)', sorted(codes) == ['DEPT-WIDE', 'HND-ANY', 'HND-S2'], str(codes))
    r = pg.evaluate("async()=>{const sb=NP.client();const a=await sb.rpc('enroll_in_course',{p_course_id:'c2'});const b=await sb.rpc('enroll_in_course',{p_course_id:'c1'});return [a.error&&a.error.code,b.error&&b.error.code]}")
    chk('enrolment enforces the same filtering in the backend', r[0] == '42501' and r[1] is None, str(r)); c.close()

    # ---------- layouts + screenshots ----------
    c = ctx(br); pg = c.new_page(); js_errors(pg); aid = seed_admin(pg); sid = add_user(pg, 'lay@t.test', 'Passw0rdX', dept='d1', name='Layout Student')
    for w in (360, 390, 430, 768, 1024, 1440):
        pg.set_viewport_size({'width': w, 'height': 900})
        pg.goto(BASE + 'register.html'); pg.wait_for_timeout(250); pg.select_option('#r-dept', 'general-nursing'); pg.select_option('#r-prog', label='ND Nursing'); ov = [overflow(pg)]
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-p6-register-{w}.png'), full_page=True)
        login_token(pg, sid, 'lay@t.test'); pg.goto(BASE + 'dashboard.html'); pg.wait_for_selector('#dash:not([hidden])'); pg.wait_for_timeout(300); ov.append(overflow(pg))
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-p6-dashboard-{w}.png'), full_page=True)
        login_token(pg, aid, 'admin@t.test'); pg.goto(BASE + 'admin-programmes.html'); pg.wait_for_selector('#admin-prog:not([hidden])'); pg.wait_for_timeout(300); ov.append(overflow(pg))
        pg.click('button[aria-label="Manage ND Nursing"]'); pg.wait_for_timeout(200); ov.append(overflow(pg))
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-p6-admin-programmes-{w}.png'), full_page=True)
        pg.goto(BASE + 'admin-dashboard.html'); pg.wait_for_selector('#admin:not([hidden])'); pg.wait_for_timeout(300); ov.append(overflow(pg))
        chk(f'no horizontal overflow at {w}px (register, dashboard, admin programmes, programme edit, admin dashboard)', not any(ov), str(ov))
    c.close(); br.close()

srv.shutdown()
bad = [r for r in R if not r[1]]
print(f'\n{len(R)-len(bad)}/{len(R)} passed')
sys.exit(1 if bad else 0)
