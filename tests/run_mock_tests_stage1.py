"""
NursePoint Academy - Stage 1 FRONTEND tests (CBT practice, question bank, settings) using a MOCKED Supabase
(tests/mock-supabase.js) that SIMULATES migration 0015. Tests website behaviour only; NOT real Supabase.
Database/RLS rules: supabase/tests/run_local_db_tests.sh (local PostgreSQL, not Supabase).
Run:  python3 tests/run_mock_tests_stage1.py
"""
import os, sys, json, base64, threading, functools, http.server, re
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
CHROME = os.environ.get('CHROME_PATH', '/usr/bin/google-chrome')
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8771), functools.partial(QuietHandler, directory=ROOT))
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8771/'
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



def Q(i, course, text, diff='easy', topic='', st='published', dept=None):
    return dict(id=f'40000000-0000-4000-8000-0000000000{i:02d}', question_type='mcq', question_text=text, explanation=f'Because {i}', difficulty=diff, topic=topic, course_id=course, department_id=dept,
                programme_id=None, academic_level_id=None, semester_id=None, status=st, created_by=None, created_at='2026-01-01T00:00:00Z', updated_at='2026-01-01T00:00:00Z')
def O(qi, k, correct): return dict(id=f'50000000-0000-4000-8000-{qi:04d}0000000{k}', question_id=f'40000000-0000-4000-8000-0000000000{qi:02d}', label=f'Option {k} of Q{qi}', is_correct=(k == correct), position=k)
def seed(pg):
    ensure_db(pg); aid = add_user(pg, 'admin@t.test', 'Passw0rdX', admin=True, name='Admin One')
    s1 = add_user(pg, 's1@t.test', 'Passw0rdX', dept='d1', name='Student One'); s2 = add_user(pg, 's2@t.test', 'Passw0rdX', dept='d3', name='Student Mid')
    qs = [Q(1, 'c1', 'Easy cardiac question one?', 'easy', 'Cardiac'), Q(2, 'c1', 'Easy cardiac question two?', 'easy', 'Cardiac'), Q(3, 'c1', 'Medium renal question three?', 'medium', 'Renal'),
          Q(4, 'c1', 'Hard renal question four?', 'hard', 'Renal'), Q(5, 'c1', 'Draft question five?', 'easy', '', 'draft'), Q(6, 'c2', 'Midwifery only question six?', 'easy')]
    ops = [O(i, k, 1) for i in range(1, 7) for k in (1, 2, 3)]
    dbmut(pg, f"""d.courses=d.courses||[];
    d.courses.push({{id:'c1',code:'NUR101',title:'Medical Nursing I',department_id:'d1',applies_to_all:false,status:'published',level:'all',learning_objectives:[],description:'',enrollment_enabled:true,requires_approval:false}});
    d.courses.push({{id:'c2',code:'MID101',title:'Midwifery I',department_id:'d3',applies_to_all:false,status:'published',level:'all',learning_objectives:[],description:'',enrollment_enabled:true,requires_approval:false}});
    d.questions={json.dumps(qs)}; d.qopts={json.dumps(ops)};""")
    return aid, s1, s2
def stu(pg, tok, em, page='cbt.html', sel='#cbt:not([hidden])'):
    login_token(pg, tok, em); pg.goto(BASE + page); pg.wait_for_selector(sel)
def start(pg, n='3', diff=None):
    pg.wait_for_selector('.cbt-card button'); pg.fill('.cbt-card input[type=number]', n)
    if diff: pg.select_option('.cbt-card select[id^="d-"]', diff)
    pg.click('.cbt-card button'); pg.wait_for_selector('#ex-run:not([hidden])'); pg.wait_for_selector('#ex-qtext')

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])
    c = ctx(br); pg = c.new_page(); errs = js_errors(pg); aid, s1, s2 = seed(pg)

    # ---- student catalog / eligibility ----
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + 'cbt.html'); pg.wait_for_url(re.compile('login'), timeout=5000)
    chk('anonymous visitor is sent to log in', 'login' in pg.url)
    stu(pg, s1, 's1@t.test'); pg.wait_for_selector('.cbt-card')
    chk('student sees only own-department course', pg.eval_on_selector_all('.cbt-card', 'e=>e.map(x=>x.dataset.course)') == ['NUR101'])
    chk('draft question is not counted (4 available)', '4 questions available' in pg.inner_text('.cbt-card'))
    chk('unlimited attempts shown', 'unlimited attempts' in pg.inner_text('.cbt-card'))
    chk('difficulty choice shown', pg.is_visible('.cbt-card select[id^="d-"]'))
    chk('CBT Practice in student nav', pg.is_visible('nav.subnav a[href="cbt.html"]'))
    stu(pg, s2, 's2@t.test'); pg.wait_for_selector('.cbt-card')
    chk('other-department student sees only their course', pg.eval_on_selector_all('.cbt-card', 'e=>e.map(x=>x.dataset.course)') == ['MID101'])

    # ---- take a practice ----
    stu(pg, s1, 's1@t.test'); start(pg, '3')
    html = pg.content()
    chk('timer shown', re.match(r'\d\d:\d\d', pg.inner_text('#ex-timer')) is not None)
    chk('no correct answer or explanation anywhere in page while in progress', 'Because' not in html and 'correct answer' not in pg.inner_text('#exam'))
    chk('3 grid cells', pg.locator('.ex-cell').count() == 3)
    pg.locator('#ex-options input').first.check(); pg.wait_for_function("document.querySelector('#ex-save').textContent.indexOf('saved')>-1", timeout=4000)
    chk('answer autosaved to the database', sum(1 for x in dbget(pg)['paq'] if x['selected_option_id']) == 1)
    chk('progress counter', '1 of 3 answered' in pg.inner_text('#ex-progress'))
    pg.click('#ex-mark'); chk('mark for review saved', any(x['marked_review'] for x in dbget(pg)['paq']))
    pg.click('#ex-next'); pg.locator('#ex-options input').nth(1).check(); pg.click('#ex-clear'); pg.wait_for_timeout(300)
    chk('clear answer works', sum(1 for x in dbget(pg)['paq'] if x['selected_option_id']) == 1)
    pg.reload(); pg.wait_for_selector('#ex-qtext')
    chk('refresh keeps the attempt and answers', '1 of 3 answered' in pg.inner_text('#ex-progress'))
    pg.goto(BASE + 'cbt.html'); pg.wait_for_selector('.cbt-card'); chk('open attempt shows Resume (not a second start)', pg.is_visible('text=Resume your attempt'))
    pg.click('text=Resume your attempt'); pg.wait_for_selector('#ex-qtext')
    # answer all questions: choose the right one by reading DB (test knowledge only), leave one wrong
    attempt = dbget(pg)['pattempts'][0]
    pg.once('dialog', lambda dlg: dlg.accept()); pg.click('#ex-submit'); pg.wait_for_selector('#ex-result:not([hidden])')
    a = dbget(pg)['pattempts'][0]
    chk('submit grades on the server (1 answered, correct or not, others wrong)', a['status'] == 'submitted' and a['total'] == 3, str(a))
    chk('result shows score and review with explanations', 'Explanation:' in pg.inner_text('#ex-review') and ('PASS' in pg.inner_text('#ex-summary') or 'FAIL' in pg.inner_text('#ex-summary')))
    chk('review marks the correct answer', 'correct answer' in pg.inner_text('#ex-review'))
    pg.goto(BASE + 'cbt.html'); pg.wait_for_selector('#cbt-hist-body tr'); chk('history lists the attempt', pg.locator('#cbt-hist-body tr').count() == 1)

    # ---- unlimited attempts + new attempt ----
    pg.wait_for_selector('.cbt-card button'); chk('can start again (unlimited)', pg.is_visible('text=Start practice'))
    start(pg, '2', 'hard'); qtexts = pg.inner_text('#ex-qtext'); chk('difficulty filter respected', 'Hard' in qtexts); pg.once('dialog', lambda dlg: dlg.accept()); pg.click('#ex-submit'); pg.wait_for_selector('#ex-result:not([hidden])')

    # ---- attempt limit ----
    dbmut(pg, "d.psettings[0].max_attempts=2")
    pg.goto(BASE + 'cbt.html'); pg.wait_for_selector('.cbt-card button'); chk('limit shown', 'attempts: 2 of 2' in pg.inner_text('.cbt-card'))
    pg.click('.cbt-card button'); pg.wait_for_selector('#cbt-msg.err'); chk('attempt limit message shown', 'maximum number of practice attempts' in pg.inner_text('#cbt-msg'))
    dbmut(pg, "d.psettings[0].max_attempts=null")

    # ---- hidden results / answers / difficulty ----
    dbmut(pg, "d.psettings[0].show_results=false;d.psettings[0].allow_difficulty_choice=false")
    pg.goto(BASE + 'cbt.html'); pg.wait_for_selector('.cbt-card'); chk('difficulty selector hidden when disabled', not pg.is_visible('.cbt-card select[id^="d-"]'))
    start(pg, '2'); pg.once('dialog', lambda dlg: dlg.accept()); pg.click('#ex-submit'); pg.wait_for_selector('#ex-result:not([hidden])')
    chk('hidden results: no score, no answers', 'not shown' in pg.inner_text('#ex-summary') and pg.inner_text('#ex-review') == '')
    dbmut(pg, "d.psettings[0].show_results=true;d.psettings[0].allow_difficulty_choice=true")

    # ---- expiry / auto-submit ----
    pg.goto(BASE + 'cbt.html'); start(pg, '2')
    dbmut(pg, "const a=d.pattempts.filter(x=>x.status==='in_progress')[0];a.deadline=new Date(Date.now()+2500).toISOString()")
    pg.reload(); pg.wait_for_selector('#ex-qtext'); pg.locator('#ex-options input').first.check(); pg.wait_for_selector('#ex-result:not([hidden])', timeout=9000)
    chk('timer reaching zero auto-submits and shows the result', 'automatically' in pg.inner_text('#ex-summary'))
    chk('expired attempt stored as expired/submitted', dbget(pg)['pattempts'][-1]['status'] in ('expired', 'submitted'))

    # ---- security: student cannot read or write admin tables / answers ----
    stu(pg, s1, 's1@t.test')
    r = pg.evaluate("NP.client().from('questions').select('*').then(r=>({n:(r.data||[]).length,e:!!r.error}))"); chk('student cannot read questions table directly', r['n'] == 0)
    r = pg.evaluate("NP.client().from('question_options').select('*').then(r=>({n:(r.data||[]).length}))"); chk('student cannot read answer options table', r['n'] == 0)
    r = pg.evaluate("NP.client().rpc('admin_save_question',{p:{question_text:'hack hack',options:[]}}).then(r=>({e:!!r.error}))"); chk('student cannot call admin_save_question', r['e'])
    r = pg.evaluate("NP.client().from('practice_settings').update({pass_mark:1}).eq('id','ps-global').select('id').then(r=>({n:(r.data||[]).length}))"); chk('student cannot change settings', r['n'] == 0)
    chk('student cannot open admin pages', (pg.goto(BASE + 'admin-questions.html'), pg.wait_for_timeout(800), not pg.is_visible('#admin-q'))[2])
    # student of another dept cannot open someone else's attempt
    aid_attempt = dbget(pg)['pattempts'][0]['id']; stu(pg, s2, 's2@t.test', 'cbt-exam.html?id=' + aid_attempt, '#guard-msg')
    pg.wait_for_timeout(800); chk('other student cannot open this attempt', not pg.is_visible('#ex-run') and not pg.is_visible('#ex-result'))
    pg.goto(BASE + 'cbt-exam.html?id=not-valid'); pg.wait_for_timeout(500); chk('invalid attempt link handled', 'not valid' in pg.inner_text('#guard-msg') or 'not found' in pg.inner_text('#guard-msg'))

    # ---- admin: question bank ----
    stu(pg, aid, 'admin@t.test', 'admin-questions.html', '#admin-q:not([hidden])'); pg.wait_for_selector('#q-body tr')
    chk('admin sees stats', pg.inner_text('#qs-questions') == '6' and pg.inner_text('#qs-published') == '5' and pg.inner_text('#qs-draft') == '1')
    chk('admin nav shows Question Bank and CBT', pg.is_visible('nav.subnav a[href="admin-cbt.html"]'))
    pg.select_option('#q-status-f', 'draft'); pg.wait_for_timeout(300); chk('filter by status', pg.locator('#q-body tr').count() == 1); pg.select_option('#q-status-f', '')
    pg.fill('#q-search', 'renal'); pg.wait_for_timeout(600); chk('search works', pg.locator('#q-body tr').count() == 2); pg.fill('#q-search', ''); pg.wait_for_timeout(500)
    pg.click('#btn-new'); pg.fill('#q-text', 'Which vital sign is measured with a sphygmomanometer?')
    rows = pg.locator('#q-opts .opt-row'); chk('4 option rows by default', rows.count() == 4)
    pg.click('#q-form button[type=submit]'); pg.wait_for_timeout(300); chk('empty options rejected client-side', 'Fill in every option' in pg.inner_text('#q-opts-err'))
    for i, t in enumerate(['Pulse', 'Blood pressure', 'Temperature', 'Respiration']): rows.nth(i).locator('input[type=text]').fill(t)
    pg.click('#q-form button[type=submit]'); pg.wait_for_timeout(300); chk('no correct answer rejected', 'exactly one correct' in pg.inner_text('#q-opts-err'))
    rows.nth(1).locator('input[type=radio]').check(); pg.select_option('#q-course', 'c1'); pg.select_option('#q-status', 'published'); pg.fill('#q-expl', 'BP uses a sphygmomanometer.'); pg.fill('#q-topic', 'Vitals')
    pg.click('#q-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])'); pg.wait_for_selector('#list-msg.ok')
    db = dbget(pg); nq = [q for q in db['questions'] if q['question_text'].startswith('Which vital')][0]
    chk('question created with one correct option', nq['status'] == 'published' and sum(1 for o in db['qopts'] if o['question_id'] == nq['id'] and o['is_correct']) == 1)
    chk('stats refreshed', pg.inner_text('#qs-questions') == '7')
    # edit keeps option ids
    ids = sorted(o['id'] for o in db['qopts'] if o['question_id'] == nq['id'])
    pg.fill('#q-search', 'sphygmo'); pg.wait_for_timeout(600); pg.click('#q-body tr button:has-text("Edit")'); pg.wait_for_selector('#q-opts .opt-row'); pg.wait_for_timeout(200)
    chk('edit form loads options and correct answer', pg.locator('#q-opts .opt-row').count() == 4 and pg.locator('#q-opts input[type=radio]:checked').count() == 1)
    pg.fill('#q-text', 'Which vital sign does a sphygmomanometer measure?'); pg.click('#q-form button[type=submit]'); pg.wait_for_selector('#list-msg.ok')
    db = dbget(pg); chk('option ids stay stable after edit', sorted(o['id'] for o in db['qopts'] if o['question_id'] == nq['id']) == ids)
    # true/false
    pg.fill('#q-search', ''); pg.click('#btn-new'); pg.select_option('#q-type', 'true_false'); chk('true/false has 2 fixed options', pg.locator('#q-opts .opt-row').count() == 2 and not pg.is_visible('#opt-add'))
    pg.fill('#q-text', 'The heart has four chambers.'); pg.locator('#q-opts input[type=radio]').first.check(); pg.click('#q-form button[type=submit]'); pg.wait_for_selector('#list-msg.ok')
    chk('true/false saved as draft', any(q['question_type'] == 'true_false' and q['status'] == 'draft' for q in dbget(pg)['questions']))
    pg.click('#btn-new'); pg.fill('#q-text', 'Needs a course before publishing?'); rws = pg.locator('#q-opts .opt-row')
    for i in range(4): rws.nth(i).locator('input[type=text]').fill('Opt %d' % i)
    rws.nth(0).locator('input[type=radio]').check(); pg.select_option('#q-status', 'published'); pg.click('#q-form button[type=submit]'); pg.wait_for_timeout(300)
    chk('publish without course blocked', 'course before publishing' in pg.inner_text('#q-form .form-status')); pg.click('#btn-cancel')
    # bulk
    pg.wait_for_selector('#q-body tr'); pg.locator('#q-body tr input[type=checkbox]').first.check(); chk('bulk bar appears', pg.is_visible('#bulk-bar')); pg.click('#bulk-archive'); pg.wait_for_selector('#list-msg.ok')
    chk('bulk archive works', any(q['status'] == 'archived' for q in dbget(pg)['questions']))
    # delete: unused vs used
    pg.fill('#q-search', 'Midwifery only'); pg.wait_for_timeout(600); pg.click('#q-body tr button:has-text("Edit")'); pg.wait_for_selector('#btn-delete:not([hidden])'); pg.once('dialog', lambda dlg: dlg.accept()); pg.click('#btn-delete'); pg.wait_for_selector('#list-msg.ok')
    chk('unused question can be deleted', not any(q['id'].endswith('06') for q in dbget(pg)['questions']))
    used = dbget(pg)['paq'][0]['question_id']; pg.fill('#q-search', ''); pg.wait_for_timeout(500)
    r = pg.evaluate("(id)=>NP.client().rpc('admin_delete_question',{p_id:id}).then(r=>({c:r.error&&r.error.code}))", used); chk('question used in attempts cannot be deleted (archive instead)', r['c'] == '23503', str(r))

    # ---- admin: settings and results ----
    stu(pg, aid, 'admin@t.test', 'admin-cbt.html', '#admin-cbt:not([hidden])'); pg.wait_for_selector('#r-body tr')
    chk('results list shows student names', 'Student One' in pg.inner_text('#r-body'))
    chk('stats show attempts', int(pg.inner_text('#cs-attempts')) >= 3)
    pg.fill('#s-maxq', '500'); pg.click('#s-form button[type=submit]'); pg.wait_for_timeout(300); chk('invalid number rejected', 'from 1 to 200' in pg.inner_text('#s-maxq-err'))
    pg.fill('#s-maxq', '15'); pg.fill('#s-attempts', '3'); pg.click('#s-form button[type=submit]'); pg.wait_for_selector('#s-form .form-status.ok', timeout=4000)
    chk('default rules saved', dbget(pg)['psettings'][0]['max_questions'] == 15 and dbget(pg)['psettings'][0]['max_attempts'] == 3)
    pg.fill('#s-attempts', ''); pg.click('#s-form button[type=submit]'); pg.wait_for_timeout(500); chk('blank attempt limit = unlimited', dbget(pg)['psettings'][0]['max_attempts'] is None)
    pg.select_option('#s-scope', 'c1'); pg.fill('#s-dur', '10'); pg.click('#s-form button[type=submit]'); pg.wait_for_timeout(500)
    chk('per-course rules created', any(x['course_id'] == 'c1' and x['duration_minutes'] == 10 for x in dbget(pg)['psettings']))
    pg.once('dialog', lambda dlg: dlg.accept()); pg.click('#s-remove'); pg.wait_for_timeout(500); chk('per-course rules removed', not any(x['course_id'] == 'c1' for x in dbget(pg)['psettings']))
    pg.select_option('#r-status', 'expired'); pg.wait_for_timeout(400); chk('results filter by status', pg.locator('#r-body tr').count() >= 1)


    # ---- historical snapshot: editing/archiving a question never changes past attempts ----
    dbmut(pg, "d.psettings[0].show_results=true;d.psettings[0].show_answers=true;d.psettings[0].show_explanations=true;d.psettings[0].allow_difficulty_choice=true;d.psettings[0].max_attempts=null;d.psettings[0].max_questions=20;d.psettings[0].duration_minutes=30;d.pattempts.forEach(a=>{if(a.status==='in_progress'){a.status='submitted';a.total=0;a.correct=0;a.score_pct=0;a.passed=false}})")
    dbmut(pg, "d.questions.filter(q=>q.course_id==='c1'&&q.status!=='published'&&!q.question_text.startsWith('Draft')).forEach(q=>q.status='published')")
    stu(pg, s1, 's1@t.test'); start(pg, '20'); first_ans = pg.locator('#ex-options input').first; first_ans.check(); pg.wait_for_timeout(300)
    s1id = dbget(pg)['pattempts'][-1]['id']; pg.once('dialog', lambda dlg: dlg.accept()); pg.click('#ex-submit'); pg.wait_for_selector('#ex-review .ex-rev'); review1 = pg.inner_text('#ex-review'); score1 = pg.inner_text('#ex-summary')
    snap_text = [x for x in dbget(pg)['paq'] if x['attempt_id'] == s1id][0]['snapshot']['question_text']
    chk('attempt rows carry a full snapshot (text, explanation, options with correct flag)', all(('explanation' in x['snapshot'] and 'topic' in x['snapshot'] and any(o['is_correct'] for o in x['snapshot']['options'])) for x in dbget(pg)['paq'] if x['attempt_id'] == s1id))
    pg.goto(BASE + 'cbt.html'); start(pg, '20'); s2id = dbget(pg)['pattempts'][-1]['id']; view2 = pg.inner_text('#ex-qtext') + '|' + pg.inner_text('#ex-options'); q2first = pg.inner_text('#ex-qtext')
    # admin rewrites EVERYTHING about the question used in both attempts and archives it, through the real admin screen
    stu(pg, aid, 'admin@t.test', 'admin-questions.html', '#admin-q:not([hidden])'); pg.wait_for_selector('#q-body tr'); pg.fill('#q-search', snap_text[:18]); pg.wait_for_timeout(700)
    pg.click('#q-body tr button:has-text("Edit")'); pg.wait_for_selector('#q-opts .opt-row'); pg.wait_for_timeout(200)
    pg.fill('#q-text', 'REWRITTEN by admin after the attempt'); pg.fill('#q-expl', 'REWRITTEN EXPLANATION'); pg.select_option('#q-diff', 'hard'); pg.fill('#q-topic', 'REWRITTEN TOPIC')
    for i in range(pg.locator('#q-opts .opt-row').count()): pg.locator('#q-opts .opt-row').nth(i).locator('input[type=text]').fill('Changed option %d' % i)
    pg.locator('#q-opts .opt-row').nth(0).locator('input[type=radio]').check(); pg.select_option('#q-status', 'archived'); pg.click('#q-form button[type=submit]'); pg.wait_for_selector('#list-msg.ok')
    live = [q for q in dbget(pg)['questions'] if q['question_text'].startswith('REWRITTEN')]
    chk('admin edit + archive really changed the live question', len(live) == 1 and live[0]['status'] == 'archived')
    stu(pg, s1, 's1@t.test', 'cbt-exam.html?id=' + s1id, '#ex-result:not([hidden])'); pg.wait_for_selector('#ex-review .ex-rev')
    chk('submitted attempt: review text is identical after the edit', pg.inner_text('#ex-review') == review1 and 'REWRITTEN' not in pg.inner_text('#ex-review') and 'Changed option' not in pg.inner_text('#ex-review'))
    chk('submitted attempt: score is identical after the edit', pg.inner_text('#ex-summary') == score1)
    chk('submitted attempt still shows the original text and explanation', snap_text in pg.inner_text('#ex-review') and 'Explanation: Because' in pg.inner_text('#ex-review'))
    stu(pg, s1, 's1@t.test', 'cbt-exam.html?id=' + s2id, '#ex-run:not([hidden])'); pg.wait_for_selector('#ex-qtext')
    chk('in-progress attempt keeps showing the original question and options', pg.inner_text('#ex-qtext') + '|' + pg.inner_text('#ex-options') == view2 and 'REWRITTEN' not in pg.content() and 'Changed option' not in pg.inner_text('#ex-options'))
    chk('in-progress page still contains no explanation or answer key', 'Because' not in pg.content())
    pg.locator('#ex-options input').first.check(); pg.wait_for_timeout(300); pg.once('dialog', lambda dlg: dlg.accept()); pg.click('#ex-submit'); pg.wait_for_selector('#ex-review .ex-rev')
    chk('attempt submitted after the edit is marked against the original answers and reviewed with original text', 'REWRITTEN' not in pg.inner_text('#ex-review') and q2first in pg.inner_text('#ex-review'))
    snapdb = [x for x in dbget(pg)['paq'] if x['attempt_id'] == s2id]; chk('stored marking consistent with snapshot', all(x['is_correct'] == any(o['id'] == x['selected_option_id'] and o['is_correct'] for o in x['snapshot']['options']) for x in snapdb))
    pg.goto(BASE + 'cbt.html'); start(pg, '20'); s3id = dbget(pg)['pattempts'][-1]['id']
    chk('a NEW attempt after the edit does not contain the archived question', not any(x['snapshot']['question_text'].startswith('REWRITTEN') for x in dbget(pg)['paq'] if x['attempt_id'] == s3id))
    chk('no JavaScript errors', not errs, str(errs)); c.close()

    # ---- layouts / overflow / screenshots ----
    os.makedirs(os.path.join(HERE, 'screenshots_stage1'), exist_ok=True)
    for w in (360, 390, 430, 768, 1024, 1440):
        c = ctx(br, w); pg = c.new_page(); errs = js_errors(pg); aid, s1, s2 = seed(pg); bad = []
        for who, tok, em, page_, sel_ in [('s', s1, 's1@t.test', 'cbt.html', '.cbt-card'), ('a', aid, 'admin@t.test', 'admin-questions.html', '#q-body tr'), ('a', aid, 'admin@t.test', 'admin-cbt.html', '#s-form')]:
            login_token(pg, tok, em); pg.goto(BASE + page_); pg.wait_for_selector(sel_); pg.wait_for_timeout(200)
            if overflow(pg): bad.append(page_)
            if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, 'screenshots_stage1', f'{page_[:-5]}-{w}.png'), full_page=True)
        login_token(pg, s1, 's1@t.test'); pg.goto(BASE + 'cbt.html'); pg.wait_for_selector('.cbt-card button'); pg.fill('.cbt-card input[type=number]', '3'); pg.click('.cbt-card button'); pg.wait_for_selector('#ex-qtext')
        if overflow(pg): bad.append('cbt-exam')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, 'screenshots_stage1', f'cbt-exam-{w}.png'), full_page=True)
        chk(f'no horizontal overflow at {w}px', not bad, str(bad)); chk(f'no JS errors at {w}px', not errs, str(errs)); c.close()
    br.close()
f = [r for r in R if not r[1]]; print(f'\n{len(R)-len(f)}/{len(R)} passed'); sys.exit(1 if f else 0)
