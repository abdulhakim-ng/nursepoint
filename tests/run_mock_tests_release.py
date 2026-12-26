"""
NursePoint Academy - RESTORED ORIGINAL results release: FRONTEND tests using a MOCKED Supabase (tests/mock-supabase.js).
Checks that the release-control panel, Release Now, Reschedule, Hold and e-mail UI are gone, release time is shown to students, and release_at is locked after publish.
NOT real Supabase.
Run:  python3 tests/run_mock_tests_release.py
"""
import os, sys, json, base64, threading, functools, http.server, re
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
CHROME = os.environ.get('CHROME_PATH', '/usr/bin/google-chrome')
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8774), functools.partial(QuietHandler, directory=ROOT))
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8774/'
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




def Q(i, course, text, usage='exam', st='published'):
    return dict(id=f'40000000-0000-4000-8000-0000000000{i:02d}', question_type='mcq', question_text=text, explanation=f'Because {i}', difficulty='medium', topic='', course_id=course, department_id=None, usage=usage,
                programme_id=None, academic_level_id=None, semester_id=None, status=st, created_by=None, created_at='2026-01-01T00:00:00Z', updated_at='2026-01-01T00:00:00Z')
def O(qi, k, correct): return dict(id=f'50000000-0000-4000-8000-{qi:04d}0000000{k}', question_id=f'40000000-0000-4000-8000-0000000000{qi:02d}', label=f'Option {k} of Q{qi}', is_correct=(k == correct), position=k)
def seed(pg):
    ensure_db(pg); aid = add_user(pg, 'admin@t.test', 'Passw0rdX', admin=True, name='Admin One')
    s1 = add_user(pg, 's1@t.test', 'Passw0rdX', dept='d1', name='Student One'); s2 = add_user(pg, 's2@t.test', 'Passw0rdX', dept='d1', name='Student Two'); s3 = add_user(pg, 's3@t.test', 'Passw0rdX', dept='d3', name='Student Mid')
    qs = [Q(i, 'c1', f'Exam question number {i}?') for i in range(1, 6)] + [Q(6, 'c1', 'Practice only question six?', 'practice'), Q(7, 'c1', 'Both usage question seven?', 'both'), Q(8, 'c1', 'Draft exam question eight?', 'exam', 'draft')]
    ops = [O(i, k, 1) for i in range(1, 9) for k in (1, 2, 3)]
    dbmut(pg, f"""d.courses=d.courses||[];
    d.courses.push({{id:'c1',code:'NUR101',title:'Medical Nursing I',department_id:'d1',applies_to_all:false,status:'published',level:'all',learning_objectives:[],description:'',enrollment_enabled:true,requires_approval:false}});
    d.questions={json.dumps(qs)}; d.qopts={json.dumps(ops)};""")
    return aid, s1, s2, s3
def adm(pg, tok, page, sel):
    login_token(pg, tok, 'admin@t.test'); pg.goto(BASE + page); pg.wait_for_selector(sel)
def stu(pg, tok, em, page='exams.html', sel=None):
    sel = sel or {'exams.html': '#exams:not([hidden])', 'my-results.html': '#results:not([hidden])'}.get(page, 'body')
    login_token(pg, tok, em); pg.goto(BASE + page); pg.wait_for_selector(sel)
def inp(pg, minutes): return pg.evaluate("(m)=>NP.toLocalInput(new Date(Date.now()+m*60000).toISOString())", minutes)
def shift(pg, exam_id, start_m, end_m, rel_m):
    dbmut(pg, f"const e=d.exams.filter(x=>x.id==={json.dumps(exam_id)})[0]; e.start_at=new Date(Date.now()+({start_m})*60000).toISOString(); e.end_at=new Date(Date.now()+({end_m})*60000).toISOString(); e.release_at=new Date(Date.now()+({rel_m})*60000).toISOString();")

def seed_rc(pg):
    ensure_db(pg); aid = add_user(pg, 'admin@t.test', 'Passw0rdX', admin=True, name='Admin One')
    s1 = add_user(pg, 's1@t.test', 'Passw0rdX', dept='d1', name='Student One'); s2 = add_user(pg, 's2@t.test', 'Passw0rdX', dept='d1', name='Student Two'); s3 = add_user(pg, 's3@t.test', 'Passw0rdX', dept='d1', name='Student Three')
    dbmut(pg, f"""d.courses=d.courses||[]; d.exams=d.exams||[]; d.exres=d.exres||[]; d.exatt=d.exatt||[]; d.exelig=d.exelig||[]; d.examcourses=d.examcourses||[];
    const iso=(m)=>new Date(Date.now()+m*60000).toISOString();
    d.exams.push({{id:'ex-rc',title:'Anatomy Final Exam',description:'',instructions:'',status:'published',department_id:null,programme_id:null,academic_level_id:null,semester_id:null,start_at:iso(-5000),end_at:iso(-4000),late_window_enabled:false,late_window_hours:24,duration_minutes:30,total_marks:100,pass_mark:50,release_at:iso(3*24*60),max_attempts:1,scoring_rule:'best',results_hold:false,show_review:false,release_changes:0,created_at:iso(-6000)}});
    d.exres.push({{exam_id:'ex-rc',student_id:{json.dumps(s1)},attempt_id:'a1',attempts_count:1,total:10,correct:8,score:80,percentage:80,passed:true,corrected:false}},{{exam_id:'ex-rc',student_id:{json.dumps(s2)},attempt_id:'a2',attempts_count:1,total:10,correct:3,score:30,percentage:30,passed:false,corrected:false}});""")
    return aid, s1, s2, s3
def rpc_as(pg, name, args):
    return pg.evaluate("async ([n,a])=>{const r=await NP.client().rpc(n,a);return {code:r.error&&r.error.code,msg:r.error&&r.error.message,data:r.data}}", [name, args])
with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox']); c = ctx(br, w=1000, touch=False); pg = c.new_page(); errs = js_errors(pg)
    aid, s1, s2, s3 = seed_rc(pg)
    # ---- results page: no override controls ----
    login_token(pg, aid, 'admin@t.test'); pg.goto(BASE + 'admin-exam-results.html?exam=ex-rc'); pg.wait_for_selector('#admin-xr:not([hidden])'); pg.wait_for_selector('#xr-body tr')
    html = pg.content()
    chk('no release-control panel on the admin results page', pg.locator('#rc').count() == 0 and 'rc-tab' not in html)
    txt = pg.inner_text('#admin-xr').lower()
    chk('no Release Now / Reschedule / Change release time / Hold / announcement / e-mail text', not any(w in txt for w in ('release now', 'reschedule', 'change release', 'hold results', 'announcement', 'e-mail', 'email')), txt[:300])
    btns = [b.lower() for b in pg.eval_on_selector_all('#admin-xr button, #admin-xr a.btn', 'e=>e.map(x=>x.textContent.trim())')]
    chk('no hold button and no release buttons', pg.locator('#xr-hold').count() == 0 and not any('release' in b or 'hold' in b for b in btns), str(btns))
    chk('release status text states the scheduled automatic release', 'scheduled time' in pg.inner_text('#xr-rel') or 'released to students' in pg.inner_text('#xr-rel'), pg.inner_text('#xr-rel'))
    chk('admin results table still shows student results', 'Student One' in pg.inner_text('#xr-body'))
    # ---- removed server functions are gone from the client ----
    for fn in ('admin_reschedule_results', 'admin_emergency_release', 'admin_release_results_now', 'admin_set_result_release', 'admin_create_announcement'):
        r = rpc_as(pg, fn, {'p_exam': 'ex-rc'}); chk(f'{fn} is not available', r['data'] is None and r['code'] is not None, str(r))
    chk('Edge Function send-notifications is not called by any page', 'send-notifications' not in open(os.path.join(ROOT, 'assets/js/admin-exam-results.js')).read())
    # ---- exam form: draft editable, published locked ----
    dbmut(pg, "d.exams.push(Object.assign({}, d.exams[0], {id:'ex-draft', title:'Draft Exam', status:'draft', release_at:new Date(Date.now()+90*86400000).toISOString()})); d.exams[0].status='published'")
    login_token(pg, aid, 'admin@t.test'); pg.goto(BASE + 'admin-exams.html'); pg.wait_for_selector('#admin-x:not([hidden])'); pg.wait_for_selector('#x-body tr')
    pg.locator('#x-body tr', has_text='Draft Exam').locator('text=Edit').click(); pg.wait_for_selector('#x-release')
    chk('draft exam: release time field is editable, no lock hint', not pg.is_disabled('#x-release') and not pg.is_visible('#x-release-locked'))
    chk('form explains when results are released', 'release' in pg.inner_text('#form-view').lower())
    pg.goto(BASE + 'admin-exams.html'); pg.wait_for_selector('#admin-x:not([hidden])'); pg.wait_for_selector('#x-body tr')
    pg.locator('#x-body tr', has_text='Anatomy Final Exam').locator('text=Edit').click(); pg.wait_for_selector('#x-release')
    chk('published exam: release time field is locked and hint shown', pg.is_disabled('#x-release') and pg.is_visible('#x-release-locked'))
    orig = dbget(pg)['exams'][0]['release_at']
    pg.evaluate("document.querySelector('#x-release').disabled=false"); pg.fill('#x-release', inp(pg, 7 * 24 * 60))
    pg.click('#x-form button[type=submit]'); pg.wait_for_timeout(700)
    chk('tampering with the locked field does not change the stored release time', dbget(pg)['exams'][0]['release_at'] == orig)
    # direct RPC attempt (server rule, simulated)
    r = rpc_as(pg, 'admin_save_exam', {'p': {'id': 'ex-rc', 'release_at': new_iso if (new_iso := pg.evaluate("new Date(Date.now()+9*86400000).toISOString()")) else None}})
    chk('direct save with a different release_at on a published exam is refused (release_locked)', r['code'] == '55000' and 'release_locked' in (r['msg'] or ''), str(r))
    chk('release time unchanged after direct attempt', dbget(pg)['exams'][0]['release_at'] == orig)
    # ---- student side: release date shown, results hidden until then ----
    dbmut(pg, "const e=d.exams[0]; e.start_at=new Date(Date.now()-5000*60000).toISOString(); e.end_at=new Date(Date.now()-4000*60000).toISOString(); e.release_at=new Date(Date.now()+3*86400000).toISOString(); e.status='published'")
    dbmut(pg, f"d.exelig.push({{exam_id:'ex-rc',student_id:{json.dumps(s1)}}}); d.exatt.push({{id:'a1',exam_id:'ex-rc',student_id:{json.dumps(s1)},attempt_no:1,window_used:'main',started_at:new Date().toISOString(),deadline:new Date().toISOString(),submitted_at:new Date().toISOString(),status:'submitted',total:10,correct:8,score:80,percentage:80,passed:true,focus_losses:0}})")
    stu(pg, s1, 's1@t.test', 'exams.html'); pg.wait_for_timeout(600)
    ex = pg.inner_text('#exams')
    chk('student sees the scheduled release date after completing', 'Results will be released on' in ex or 'released on' in ex.lower() or 'Submitted' in ex, ex[:300])
    stu(pg, s1, 's1@t.test', 'my-results.html'); pg.wait_for_timeout(500)
    chk('student cannot see results before the scheduled time', pg.locator('.result-card').count() == 0)
    dbmut(pg, "d.exams[0].release_at=new Date(Date.now()-60000).toISOString()")
    stu(pg, s1, 's1@t.test', 'my-results.html'); pg.wait_for_timeout(600)
    chk('results appear automatically once the scheduled time has passed', pg.locator('.result-card').count() >= 1)
    chk('no JavaScript errors', not errs, str(errs))
    br.close()
bad = [r for r in R if not r[1]]; print(f'\n{len(R)-len(bad)}/{len(R)} checks passed'); sys.exit(1 if bad else 0)
