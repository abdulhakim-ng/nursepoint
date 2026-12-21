"""
NursePoint Academy - Stage 2 FRONTEND tests (scheduled exams, results, delayed release) using a MOCKED Supabase
(tests/mock-supabase.js) that SIMULATES migrations 0016/0017. Tests website behaviour only; NOT real Supabase.
Database/RLS rules: supabase/tests/run_local_db_tests.sh (local PostgreSQL, not Supabase).
Run:  python3 tests/run_mock_tests_stage2.py
"""
import os, sys, json, base64, threading, functools, http.server, re
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
CHROME = os.environ.get('CHROME_PATH', '/usr/bin/google-chrome')
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8772), functools.partial(QuietHandler, directory=ROOT))
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8772/'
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

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])
    c = ctx(br); pg = c.new_page(); errs = js_errors(pg); aid, s1, s2, s3 = seed(pg)
    PROMPTS = []
    def on_dialog(dlg):
        try: dlg.accept(PROMPTS.pop(0) if dlg.type == 'prompt' and PROMPTS else None) if dlg.type == 'prompt' else dlg.accept()
        except Exception: pass
    pg.on('dialog', on_dialog)

    # ---- access control on the new pages ----
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')")
    for page in ('exams.html', 'my-results.html', 'exam-run.html?id=ea-1'):
        pg.goto(BASE + page); pg.wait_for_url(re.compile('login'), timeout=5000); chk(f'anonymous visitor to {page.split("?")[0]} is sent to log in', 'login' in pg.url)
    login_token(pg, s1, 's1@t.test'); pg.goto(BASE + 'admin-exams.html'); pg.wait_for_timeout(800)
    chk('student cannot see admin Examinations page', not pg.is_visible('#admin-x'))
    pg.goto(BASE + 'admin-exam-results.html'); pg.wait_for_timeout(800); chk('student cannot see admin Exam Results page', not pg.is_visible('#admin-xr'))

    # ---- question bank: usage field ----
    adm(pg, aid, 'admin-questions.html', '#admin-q:not([hidden])'); pg.wait_for_selector('#q-body tr')
    chk('question list has "Used for" column', 'Used for' in pg.inner_text('#admin-q'))
    pg.click('#btn-new'); pg.fill('#q-text', 'Brand new exam-only question?'); pg.select_option('#q-usage', 'exam')
    chk('usage select offers practice / exam / both', pg.eval_on_selector_all('#q-usage option', 'e=>e.map(x=>x.value)') == ['practice', 'exam', 'both'])
    pg.select_option('#q-course', 'c1'); pg.select_option('#q-status', 'draft')
    for i, o in enumerate(pg.locator('#q-opts input[type=text]').all()): o.fill(f'Opt {i}')
    pg.locator('#q-opts input[type=radio]').first.check(); pg.click('#q-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    chk('usage saved with the question', any(q['question_text'].startswith('Brand new') and q['usage'] == 'exam' for q in dbget(pg)['questions']))

    # ---- admin: create + publish an exam ----
    adm(pg, aid, 'admin-exams.html', '#admin-x:not([hidden])'); chk('Examinations in admin nav', pg.is_visible('nav.subnav a[href="admin-exams.html"]') and pg.is_visible('nav.subnav a[href="admin-exam-results.html"]'))
    chk('empty state shown', pg.is_visible('#x-empty')); pg.click('#btn-new'); pg.wait_for_selector('#form-view:not([hidden])')
    pg.click('#x-form button[type=submit]'); chk('empty form is refused with a message', 'title' in pg.inner_text('#x-err').lower())
    pg.fill('#x-title', 'Medical Nursing Mid-Semester Exam'); pg.fill('#x-instr', 'Read each question carefully.')
    pg.select_option('#x-courses select', 'c1'); pg.fill('#x-courses input', '4')
    chk('available exam questions hint shown', 'available' in pg.inner_text('#x-courses'))
    pg.fill('#x-start', inp(pg, -5)); pg.fill('#x-end', inp(pg, 120)); pg.fill('#x-dur', '30'); pg.fill('#x-marks', '100'); pg.fill('#x-pass', '50'); pg.fill('#x-attempts', '1'); pg.fill('#x-lateh', '24')
    pg.fill('#x-release', inp(pg, 120 + 60)); pg.click('#x-form button[type=submit]'); chk('release before the late window ends is refused in the form', 'release' in pg.inner_text('#x-err').lower())
    pg.fill('#x-release', inp(pg, 120 + 24 * 60 + 60)); pg.fill('#x-pass', '150'); pg.click('#x-form button[type=submit]'); chk('pass mark over 100 refused', 'pass mark' in pg.inner_text('#x-err').lower())
    pg.fill('#x-pass', '50'); pg.click('#x-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    ex = dbget(pg)['exams']; chk('exam saved as a draft with its course', len(ex) == 1 and ex[0]['status'] == 'draft' and dbget(pg)['examcourses'][0]['question_count'] == 4)
    EX = ex[0]['id']
    stu(pg, s1, 's1@t.test'); chk('draft exam invisible to students', pg.is_visible('#ex-empty'))
    adm(pg, aid, 'admin-exams.html', '#admin-x:not([hidden])'); pg.wait_for_selector('#x-body tr'); pg.click('#x-body button:has-text("Publish")'); pg.wait_for_function("document.querySelector('#list-msg').textContent.indexOf('published')>-1")
    chk('exam published', dbget(pg)['exams'][0]['status'] == 'published'); chk('timing column says Open now', 'Open now' in pg.inner_text('#x-body'))

    # ---- student: my exams, take exam ----
    stu(pg, s1, 's1@t.test'); pg.wait_for_selector('.exam-card')
    chk('student sees the open exam with a Start button', 'Open now' in pg.inner_text('.exam-card') and pg.is_visible('text=Start examination'))
    stu(pg, s3, 's3@t.test'); chk('department rules: exam for all departments visible to the midwifery student too', pg.locator('.exam-card').count() == 1)
    stu(pg, s1, 's1@t.test'); pg.wait_for_selector('.exam-card')
    pg.click('text=Start examination'); pg.wait_for_url(re.compile('exam-run.html'), timeout=5000); pg.wait_for_selector('#ex-run:not([hidden])'); pg.wait_for_selector('#ex-qtext')
    html = pg.content(); chk('timer shown', re.match(r'\d\d:\d\d', pg.inner_text('#ex-timer')) is not None)
    chk('4 questions, none from practice-only or draft', pg.locator('.ex-cell').count() == 4 and 'Practice only' not in html and 'Draft exam' not in html)
    chk('no answer key or explanation in the page while in progress', 'Because' not in html and 'correct answer' not in pg.inner_text('#exam'))
    chk('instructions displayed', 'Read each question carefully' in pg.inner_text('#ex-instr'))
    pg.locator('#ex-options input').first.check(); pg.wait_for_function("document.querySelector('#ex-save').textContent.indexOf('saved')>-1", timeout=4000)
    chk('answer autosaved on the server', sum(1 for x in dbget(pg)['exaq'] if x['selected_option_id']) == 1)
    pg.click('#ex-mark'); chk('mark for review saved', any(x['marked_review'] for x in dbget(pg)['exaq']))
    pg.reload(); pg.wait_for_selector('#ex-qtext'); chk('refresh keeps attempt and answers', '1 of 4 answered' in pg.inner_text('#ex-progress'))
    pg.evaluate("document.dispatchEvent(new Event('visibilitychange'))")
    pg.evaluate("Object.defineProperty(document,'hidden',{value:true,configurable:true}); document.dispatchEvent(new Event('visibilitychange')); Object.defineProperty(document,'hidden',{value:false,configurable:true})"); pg.wait_for_timeout(300)
    chk('tab switch recorded for the admin', dbget(pg)['exatt'][0]['focus_losses'] >= 1)
    pg.goto(BASE + 'exams.html'); pg.wait_for_selector('.exam-card'); chk('open attempt shows Continue (not a second start)', pg.is_visible('text=Continue examination'))
    pg.click('text=Continue examination'); pg.wait_for_selector('#ex-qtext')
    pg.click('#ex-submit'); pg.wait_for_selector('#ex-result:not([hidden])')
    a = dbget(pg)['exatt'][0]; chk('server marked the attempt', a['status'] == 'submitted' and a['total'] == 4 and a['score'] is not None, str(a))
    t = pg.inner_text('#ex-summary'); chk('exact submission message shown', 'EXAMINATION SUBMITTED SUCCESSFULLY!' in t and 'Your examination has been submitted and securely recorded. Your results will be released on' in t and 'Please return to your Student Dashboard on the result release date.' in t, t)
    chk('NO marks or pass/fail shown after submit', not re.search(r'\d+%|PASS|FAIL|score', t, re.I), t)
    pg.goto(BASE + 'exams.html'); pg.wait_for_selector('.exam-card'); chk('My Exams shows Submitted + release date and no Start button', 'Submitted' in pg.inner_text('.exam-card') and not pg.is_visible('text=Start examination'))
    chk('direct start refused after the single attempt', pg.evaluate("NP.client().rpc('start_exam',{p_exam:'%s'}).then(r=>r.error&&r.error.message)" % EX) == 'attempts_exhausted')
    pg.goto(BASE + 'my-results.html'); pg.wait_for_selector('#results:not([hidden])'); chk('My Results empty before release', pg.is_visible('#mr-empty') and 'Score' not in pg.inner_text('#mr-list'))
    chk('server refuses results before release', pg.evaluate("NP.client().rpc('my_exam_results').then(r=>r.data.length)") == 0)
    chk('answer data not obtainable before release', pg.evaluate("NP.client().rpc('get_exam_review',{p_attempt:'%s'}).then(r=>r.error&&r.error.message)" % dbget(pg)['exatt'][0]['id']) == 'results_not_released')
    stu(pg, s2, 's2@t.test'); pg.wait_for_selector('.exam-card'); chk('other student cannot open my attempt', pg.evaluate("NP.client().rpc('get_exam_attempt',{p_id:'%s'}).then(r=>r.error&&r.error.message)" % dbget(pg)['exatt'][0]['id']) == 'attempt_not_found')

    # ---- admin results before release ----
    adm(pg, aid, 'admin-exam-results.html?exam=' + EX, '#admin-xr:not([hidden])'); pg.wait_for_selector('#xr-body tr')
    chk('admin sees completed student and non-starters', 'Student One' in pg.inner_text('#xr-body') and 'Not started' in pg.inner_text('#xr-body'))
    chk('stats shown', pg.inner_text('#st-completed') == '1' and pg.inner_text('#st-eligible') == '3')
    chk('release status says not released', 'not released yet' in pg.inner_text('#xr-rel'))
    pg.click('#xr-releasenow'); pg.wait_for_function("document.querySelector('#xr-msg').textContent.length>0"); chk('release now refused while the exam is running', 'can still be sat' in pg.inner_text('#xr-msg'))
    pg.fill('#xr-release-at', inp(pg, 60)); pg.click('#xr-save-release'); pg.wait_for_function("document.querySelector('#xr-msg').textContent.length>0"); chk('early release time refused', 'after' in pg.inner_text('#xr-msg'))
    with pg.expect_download() as dl: pg.click('#xr-csv')
    csv = open(dl.value.path(), encoding='utf-8-sig').read(); chk('CSV export has header and the student', csv.startswith('"Examination","Student"') and 'Student One' in csv and 'Student Two' in csv, csv[:200])

    # ---- time passes: exam over, release in the past ----
    shift(pg, EX, -3000, -1700, -10); dbmut(pg, "d.exams[0].show_review=false")
    stu(pg, s1, 's1@t.test', 'exams.html'); pg.wait_for_selector('.exam-card'); chk('after release My Exams points to results', 'Results released' in pg.inner_text('.exam-card'))
    pg.goto(BASE + 'my-results.html'); pg.wait_for_selector('.result-card'); rt = pg.inner_text('.result-card')
    chk('released result shows marks, pass mark and history', '/ 100 marks' in rt and ('PASS' in rt or 'FAIL' in rt) and 'Attempt' in rt, rt)
    chk('review button hidden while review is disabled (default)', not pg.is_visible('text=Review answers') and 'Because' not in pg.content())
    dbmut(pg, "d.exams[0].show_review=true"); pg.reload(); pg.wait_for_selector('.result-card'); pg.click('text=Review answers'); pg.wait_for_selector('#mr-review .ex-rev')
    chk('review (when enabled) shows correct answers and explanations from the snapshot', 'Explanation: Because' in pg.inner_text('#mr-review') and 'correct answer' in pg.inner_text('#mr-review'))
    dbmut(pg, "d.exams[0].show_review=false")
    stu(pg, s2, 's2@t.test', 'exams.html'); pg.wait_for_selector('.exam-card'); chk('student who never started sees Closed', 'Closed' in pg.inner_text('.exam-card') and pg.locator('.exam-card button, .exam-card a.btn-green').count() == 0)
    stu(pg, s2, 's2@t.test', 'my-results.html'); pg.wait_for_selector('#results:not([hidden])'); chk('absent student has no results', pg.is_visible('#mr-empty'))

    # ---- admin: corrections, hold, history ----
    adm(pg, aid, 'admin-exam-results.html?exam=' + EX, '#admin-xr:not([hidden])'); pg.wait_for_selector('#xr-body tr')
    chk('absent status shown after closing', 'Absent' in pg.inner_text('#xr-body') and pg.inner_text('#st-absent') == '2')
    chk('release status says released', 'RELEASED' in pg.inner_text('#xr-rel'))
    pg.select_option('#xr-status', 'absent'); pg.wait_for_timeout(300); chk('status filter works', pg.locator('#xr-body tr').count() == 2); pg.select_option('#xr-status', '')
    pg.wait_for_timeout(300); PROMPTS.extend(['90', 'Re-marked after panel review'])
    pg.click('#xr-body button:has-text("Correct")'); pg.wait_for_function("document.querySelector('#xr-msg').textContent.indexOf('corrected')>-1", timeout=4000)
    rs = dbget(pg)['exres'][0]; chk('correction applied and flagged', rs['score'] == 90 and rs['corrected'] and rs['passed'])
    cr = dbget(pg)['excorr']; chk('correction audit: admin, reason, previous value', len(cr) == 1 and cr[0]['admin_id'] == aid and cr[0]['reason'].startswith('Re-marked') and cr[0]['previous_score'] is not None)
    pg.click('#xr-corr'); pg.wait_for_selector('#xr-extra:not([hidden])'); chk('correction history displayed', 'Re-marked after panel review' in pg.inner_text('#xr-extra') and 'Admin One' in pg.inner_text('#xr-extra'))
    pg.click('#xr-attempts'); pg.wait_for_function("document.querySelector('#xr-extra').textContent.indexOf('attempt 1')>-1"); chk('attempt history displayed with tab switches', 'tab switches' in pg.inner_text('#xr-extra'))
    pg.click('#xr-hold'); pg.wait_for_function("document.querySelector('#xr-msg').textContent.indexOf('hold')>-1"); stu(pg, s1, 's1@t.test', 'my-results.html'); pg.wait_for_selector('#results:not([hidden])')
    chk('hold hides released results from the student', pg.is_visible('#mr-empty'))
    adm(pg, aid, 'admin-exam-results.html?exam=' + EX, '#admin-xr:not([hidden])'); pg.click('#xr-hold'); pg.wait_for_timeout(500); stu(pg, s1, 's1@t.test', 'my-results.html'); pg.wait_for_selector('.result-card')
    chk('student sees the corrected mark after the hold is removed', '90' in pg.inner_text('.result-card'))

    # ---- late-start window + upcoming + auto-submit ----
    adm(pg, aid, 'admin-exams.html', '#admin-x:not([hidden])'); pg.wait_for_selector('#x-body tr'); pg.click('#btn-new')
    pg.fill('#x-title', 'Second Exam With Late Window'); pg.select_option('#x-courses select', 'c1'); pg.fill('#x-courses input', '3'); pg.fill('#x-start', inp(pg, 600)); pg.fill('#x-end', inp(pg, 720)); pg.fill('#x-dur', '20'); pg.fill('#x-pass', '40')
    pg.fill('#x-release', inp(pg, 720 + 24 * 60 + 30)); pg.fill('#x-students', 's1@t.test\ns3@t.test'); pg.click('#x-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    EX2 = [e for e in dbget(pg)['exams'] if e['title'].startswith('Second')][0]['id']; chk('specific students saved', len(dbget(pg)['exelig']) == 2)
    adm(pg, aid, 'admin-exams.html', '#admin-x:not([hidden])'); pg.wait_for_selector('#x-body tr'); pg.locator('#x-body tr', has_text='Second Exam').locator('text=Publish').click(); pg.wait_for_function("document.querySelector('#list-msg').textContent.indexOf('published')>-1")
    stu(pg, s1, 's1@t.test'); pg.wait_for_selector('.exam-card[data-state=upcoming]'); up = pg.locator('.exam-card[data-state=upcoming]')
    chk('upcoming exam shows a countdown and no Start button', 'Starts in' in up.inner_text() and up.locator('button').count() == 0)
    chk('server refuses an early start', pg.evaluate("NP.client().rpc('start_exam',{p_exam:'%s'}).then(r=>r.error&&r.error.message)" % EX2) == 'exam_not_started')
    stu(pg, s2, 's2@t.test'); chk('student not on the list does not see the exam', 'Second Exam' not in pg.inner_text('#exams'))
    shift(pg, EX2, -300, -120, 24 * 60 + 100)    # scheduled period over 2h ago, late window (24h) still open
    stu(pg, s1, 's1@t.test'); pg.wait_for_selector('.exam-card[data-state=late]'); lt = pg.locator('.exam-card[data-state=late]').inner_text()
    chk('late window offered with its own message', 'You missed the scheduled time' in lt and pg.is_visible('text=Start late examination'))
    pg.click('text=Start late examination'); pg.wait_for_url(re.compile('exam-run.html')); pg.wait_for_selector('#ex-qtext')
    at = [x for x in dbget(pg)['exatt'] if x['exam_id'] == EX2][0]; chk('late attempt flagged late with its full 20 minute timer', at['window_used'] == 'late' and 18 * 60000 < (pd := (__import__("datetime").datetime.fromisoformat(at['deadline'].replace('Z', '+00:00')) - __import__("datetime").datetime.fromisoformat(at['started_at'].replace('Z', '+00:00'))).total_seconds() * 1000) <= 20 * 60000 + 1000)
    dbmut(pg, "d.exatt.forEach(a=>{ if(a.status==='in_progress') a.deadline=new Date(Date.now()-5000).toISOString(); })")
    pg.reload(); pg.wait_for_selector('#ex-result:not([hidden])'); chk('expired attempt is auto-submitted and shows the message', 'EXAMINATION SUBMITTED SUCCESSFULLY!' in pg.inner_text('#ex-summary') and 'submitted automatically' in pg.inner_text('#ex-summary'))
    chk('auto_submitted recorded', [x for x in dbget(pg)['exatt'] if x['exam_id'] == EX2][0]['status'] == 'auto_submitted')
    shift(pg, EX2, -2800, -2000, 60)   # late window over
    stu(pg, s3, 's3@t.test'); pg.wait_for_selector('.exam-card'); chk('late window over: cannot start', pg.evaluate("NP.client().rpc('start_exam',{p_exam:'%s'}).then(r=>r.error&&r.error.message)" % EX2) == 'exam_closed')

    # ---- admin: extra attempt, cancel, delete rules ----
    adm(pg, aid, 'admin-exams.html', '#admin-x:not([hidden])'); pg.wait_for_selector('#x-body tr'); chk('exam with attempts: delete not offered for published exams', pg.locator('#x-body tr', has_text='Medical Nursing').locator('text=Delete').count() == 0)
    pg.locator('#x-body tr', has_text='Medical Nursing').locator('text=Edit').click(); pg.wait_for_selector('#form-view:not([hidden])'); pg.wait_for_function("!document.querySelector('#x-locked').hidden")
    chk('attempted exam: structural fields locked, notice shown', pg.is_disabled('#x-dur') and pg.is_disabled('#x-start') and pg.is_enabled('#x-title') and pg.is_enabled('#x-review') and pg.is_enabled('#x-release'))
    chk('attempted exam: no delete button', not pg.is_visible('#btn-delete'))
    pg.check('#x-review'); pg.click('#x-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])'); chk('limited edit saved (review enabled)', dbget(pg)['exams'][0]['show_review'] is True and dbget(pg)['exams'][0]['duration_minutes'] == 30)
    PROMPTS.extend(['s1@t.test', '1', 'Network failure during first attempt'])
    shift(pg, EX, -5, 100, 100 + 24 * 60 + 5)
    pg.reload(); pg.wait_for_selector('#x-body tr'); pg.locator('#x-body tr', has_text='Medical Nursing').locator('text=Extra attempt').click(); pg.wait_for_function("document.querySelector('#list-msg').textContent.indexOf('Extra attempt granted')>-1")
    chk('extra attempt recorded', dbget(pg)['exextra'][0]['extra'] == 1)
    stu(pg, s1, 's1@t.test'); pg.wait_for_selector('.exam-card'); chk('student can start again after extra attempt', pg.locator('.exam-card', has_text='Medical Nursing').locator('text=Start examination').count() == 1)
    adm(pg, aid, 'admin-exams.html', '#admin-x:not([hidden])'); pg.wait_for_selector('#x-body tr')
    pg.locator('#x-body tr', has_text='Second Exam').locator('text=Cancel exam').click(); pg.wait_for_function("document.querySelector('#list-msg').textContent.indexOf('cancelled')>-1"); chk('exam cancelled', [e for e in dbget(pg)['exams'] if e['title'].startswith('Second')][0]['status'] == 'cancelled')
    stu(pg, s1, 's1@t.test'); pg.wait_for_selector('.exam-card[data-state=cancelled]'); chk('student sees the cancelled exam', 'cancelled by the administrator' in pg.inner_text('#exams'))

    # ---- Stage 1 untouched ----
    stu(pg, s1, 's1@t.test', 'cbt.html', '#cbt:not([hidden])'); pg.wait_for_timeout(500); chk('regression: CBT practice page still loads and ignores exam-only questions', pg.is_visible('#cbt') and '6 questions' not in pg.inner_text('#cbt'))
    stu(pg, s1, 's1@t.test', 'dashboard.html', '#dash:not([hidden])') if False else None
    login_token(pg, s1, 's1@t.test'); pg.goto(BASE + 'dashboard.html'); pg.wait_for_timeout(800); chk('dashboard links to My Exams and My Results', pg.is_visible('a[href="exams.html"]') and pg.is_visible('a[href="my-results.html"]'))

    # ---- mobile layout + JS errors ----
    c2 = ctx(br, 360); m = c2.new_page(); merrs = js_errors(m); m.goto(BASE + 'login.html'); m.evaluate("localStorage.setItem('mock_db', %s)" % json.dumps(json.dumps(dbget(pg))))
    for page, who, em in (('exams.html', s1, 's1@t.test'), ('my-results.html', s1, 's1@t.test'), ('exam-run.html?id=ea-none', s1, 's1@t.test')):
        login_token(m, who, em); m.goto(BASE + page); m.wait_for_timeout(700); chk(f'no horizontal overflow at 360px: {page.split("?")[0]}', not overflow(m))
    for page in ('admin-exams.html', 'admin-exam-results.html'):
        login_token(m, aid, 'admin@t.test'); m.goto(BASE + page); m.wait_for_timeout(900); chk(f'no horizontal overflow at 360px: {page}', not overflow(m))
    chk('no JavaScript errors on any page', not errs and not merrs, str(errs + merrs))
    br.close()

bad = [r for r in R if not r[1]]
print(f"\n{len(R) - len(bad)} passed, {len(bad)} failed"); sys.exit(1 if bad else 0)
