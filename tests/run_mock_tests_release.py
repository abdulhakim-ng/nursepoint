"""
NursePoint Academy - Results Release Control + e-mail FRONTEND tests using a MOCKED Supabase (tests/mock-supabase.js) that SIMULATES migration 0021
and the send-notifications function. SIMULATED e-mail only: NO real e-mail is sent and nothing here proves real delivery. NOT real Supabase.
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
def wait_msg(pg, sub=None):
    try: pg.wait_for_function("document.querySelector('#rc-msg').textContent.length>0 " + (f"&& document.querySelector('#rc-msg').textContent.indexOf({json.dumps(sub)})>-1" if sub else ''), timeout=6000)
    except Exception: pass
    return pg.inner_text('#rc-msg')
def open_admin(pg, aid):
    login_token(pg, aid, 'admin@t.test'); pg.goto(BASE + 'admin-exam-results.html?exam=ex-rc'); pg.wait_for_selector('#admin-xr:not([hidden])'); pg.wait_for_selector('#rc:not([hidden])'); pg.wait_for_function("document.querySelector('#rc-state').textContent!=='-'")

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])
    c = ctx(br, w=1000, touch=False); pg = c.new_page(); errs = js_errors(pg); aid, s1, s2, s3 = seed_rc(pg)
    # ---- access ----
    login_token(pg, s1, 's1@t.test'); pg.goto(BASE + 'my-results.html'); pg.wait_for_selector('#results:not([hidden])'); chk('before release the student sees no result', pg.is_visible('#mr-empty'))
    for n, a in [('admin_reschedule_results', {'p_exam': 'ex-rc', 'p_release_at': '2030-01-01T00:00:00Z'}), ('admin_emergency_release', {'p_exam': 'ex-rc'}), ('admin_create_announcement', {'p_exam': 'ex-rc', 'p_title': 'Hello there', 'p_message': 'A long enough message'}), ('admin_release_overview', {'p_exam': 'ex-rc'}), ('admin_email_log', {'p_exam': 'ex-rc'})]:
        r = rpc_as(pg, n, a); chk(f'student is refused by {n}', r['code'] == '42501', str(r))
    st = pg.evaluate("async()=>{const r=await NP.client().functions.invoke('send-notifications',{body:{}});return r.error&&r.error.context&&r.error.context.status}"); chk('student cannot trigger the e-mail sender', st == 403, str(st))
    pg.goto(BASE + 'admin-exam-results.html'); pg.wait_for_timeout(1000); chk('student cannot see the admin results page or the release panel', not pg.is_visible('#admin-xr') and not pg.is_visible('#rc'))

    # ---- panel basics ----
    open_admin(pg, aid)
    chk('status SCHEDULED, current release time, "never changed", no e-mails', pg.inner_text('#rc-state') == 'SCHEDULED' and pg.inner_text('#rc-last') == 'Never changed' and pg.inner_text('#rc-emails') == 'No e-mails' and len(pg.inner_text('#rc-current')) > 10)
    labels = [pg.inner_text(i) for i in ('#rc-tab-a', '#rc-tab-b', '#rc-tab-c')]
    chk('three clearly labelled options', labels == ['A. Change release date/time', 'B. Release Now (Emergency Release)', 'C. Send Emergency Announcement'], str(labels))
    chk('panels are collapsed until chosen (not overcrowded)', not pg.is_visible('#rc-a') and not pg.is_visible('#rc-b') and not pg.is_visible('#rc-c'))

    # ---- OPTION A ----
    pg.click('#rc-tab-a'); pg.wait_for_selector('#rc-a:not([hidden])'); chk('option A explains that releasing does not happen', 'does NOT release' in pg.inner_text('#rc-a'))
    orig = dbget(pg)['exams'][0]['release_at']
    pg.fill('#rc-new', inp(pg, -60)); pg.click('#rc-a-btn'); pg.click('#rc-confirm-ok'); t = wait_msg(pg); chk('release time in the past is refused (cannot release by rescheduling)', 'future' in t, t)
    chk('nothing changed after the refused attempt', dbget(pg)['exams'][0]['release_at'] == orig and not dbget(pg).get('rcev') and not dbget(pg).get('rcmail'))
    # e-mail failure: s2's address fails temporarily
    dbmut(pg, "d.mail_fail=['s2@t.test']")
    pg.fill('#rc-new', inp(pg, 5 * 24 * 60)); pg.fill('#rc-reason', 'Marking is not finished'); pg.click('#rc-a-btn')
    pg.wait_for_selector('#rc-confirm-ok'); mt = pg.inner_text('.modal'); chk('confirmation shows exam, current and new time, and says results are not released', 'Anatomy Final Exam' in mt and 'Current release' in mt and 'New release' in mt and 'will NOT be released' in mt and '3 students' in mt, mt)
    pg.click('#rc-confirm-cancel'); chk('cancelling changes nothing', dbget(pg)['exams'][0]['release_at'] == orig)
    pg.click('#rc-a-btn'); pg.click('#rc-confirm-ok'); t = wait_msg(pg, 'Release time updated'); d = dbget(pg)
    chk('release time saved, update confirmed on screen, e-mails reported honestly (accepted != delivered)', d['exams'][0]['release_at'] != orig and '3 e-mails queued' in t and '2 accepted' in t and '1 will be retried' in t and 'does not prove delivery' in t, t)
    ev = d['rcev'][0]; chk('original schedule preserved in the history (old, new, admin, reason)', ev['old_release_at'] == orig and ev['new_release_at'] == d['exams'][0]['release_at'] and ev['admin'] == 'Admin One' and ev['reason'] == 'Marking is not finished')
    chk('audit log recorded the change', any(a['action'] == 'result_release_rescheduled' and a['detail']['old_release_at'] == orig for a in d['exaudit']))
    pg.wait_for_function("document.querySelector('#rc-state').textContent==='RESCHEDULED'")
    chk('status RESCHEDULED, last change shown, release history lists old and new time', pg.inner_text('#rc-state') == 'RESCHEDULED' and '1 change' in pg.inner_text('#rc-last') and 'changed the release time from' in pg.inner_text('#rc-history'))
    mails = [m for m in d['rcmail'] if m['kind'] == 'schedule_changed']; chk('one schedule-changed e-mail per eligible student (3)', len(mails) == 3 and len({m['student_id'] for m in mails}) == 3 and all(m['payload']['previous_release_at'] == orig for m in mails))
    chk('e-mail status line shows sent and pending counts', '2 sent' in pg.inner_text('#rc-emails') and '1 pending' in pg.inner_text('#rc-emails'), pg.inner_text('#rc-emails'))
    pg.click('#rc-send'); t = wait_msg(pg, 'accepted'); chk('"Send queued e-mails" never re-sends the 2 already sent', dbget(pg)['rcmail'][0]['attempts'] == 1 and [m['status'] for m in dbget(pg)['rcmail']].count('sent') == 2)
    for _ in range(6): dbmut(pg, "d.rcmail.forEach(m=>{if(m.status==='pending')m.next=0})"); pg.click('#rc-send'); pg.wait_for_timeout(200)
    chk('after repeated temporary failures the e-mail ends FAILED (not retried forever)', [m['status'] for m in dbget(pg)['rcmail'] if m['email'] == 's2@t.test'] == ['failed'])
    dbmut(pg, "d.mail_fail=[]"); pg.click('#rc-retry'); t = wait_msg(pg, 'put back'); chk('admin can retry failed e-mails, then they are sent', all(m['status'] == 'sent' for m in dbget(pg)['rcmail']) and '1 failed e-mails put back' in t, t)
    pg.click('#rc-showlog'); pg.wait_for_selector('#rc-log p'); lg = pg.inner_text('#rc-log'); chk('e-mail log shows type, recipient, status and provider id (admin only)', 'Schedule changed' in lg and 's2@t.test' in lg and 'SENT' in lg and 'mock-em' in lg)
    pg.fill('#rc-new', inp(pg, 6 * 24 * 60)); pg.click('#rc-a-btn'); pg.click('#rc-confirm-ok'); wait_msg(pg, 'Release time updated'); chk('a second change is also recorded (2 changes, 2 history rows)', len(dbget(pg)['rcev']) == 2 and '2 changes' in pg.inner_text('#rc-last'))
    pg.goto(BASE + 'my-results.html'); login_token(pg, s1, 's1@t.test'); pg.goto(BASE + 'my-results.html'); pg.wait_for_selector('#results:not([hidden])'); chk('student still sees NO results after rescheduling', pg.is_visible('#mr-empty'))

    # ---- OPTION C ----
    open_admin(pg, aid); pg.click('#rc-tab-c'); pg.wait_for_selector('#rc-c:not([hidden])'); chk('option C explains that results stay unreleased', 'stay unreleased' in pg.inner_text('#rc-c'))
    rel_before = dbget(pg)['exams'][0]['release_at']
    pg.click('#rc-c-preview'); chk('preview refuses an empty announcement', 'Write a title' in pg.inner_text('#rc-preview'))
    pg.fill('#rc-ann-title', 'Helpdesk closed Friday'); pg.fill('#rc-ann-msg', 'Please note the helpdesk is closed on Friday.\n\nContact your class representative instead.'); pg.click('#rc-c-preview')
    pv = pg.inner_text('#rc-preview'); chk('preview shows academy, title, message and the "does NOT mean released" statement', 'NURSEPOINT ACADEMY' in pv and 'Helpdesk closed Friday' in pv and 'class representative' in pv and 'does NOT mean that examination results have been released' in pv, pv)
    pg.click('#rc-c-btn'); pg.wait_for_selector('.modal'); mt = pg.inner_text('.modal'); chk('confirmation shows the number of recipients and that results stay unreleased', 'Recipients: 3 students' in mt and 'UNRELEASED' in mt, mt)
    pg.click('#rc-confirm-cancel'); chk('cancel sends nothing', not dbget(pg).get('rcann'))
    pg.click('#rc-c-btn'); pg.click('#rc-confirm-ok'); t = wait_msg(pg, 'Announcement recorded'); d = dbget(pg)
    chk('announcement recorded with admin and recipients, e-mails queued and sent', len(d['rcann']) == 1 and d['rcann'][0]['recipients'] == 3 and d['rcann'][0]['admin'] == 'Admin One' and len([m for m in d['rcmail'] if m['kind'] == 'announcement']) == 3 and '3 accepted' in t, t)
    chk('release time UNCHANGED and results still UNRELEASED after the announcement', d['exams'][0]['release_at'] == rel_before and not d['exams'][0].get('emergency_released_at'))
    chk('announcement history shows title, recipients and e-mail status', 'Helpdesk closed Friday' in pg.inner_text('#rc-history') and '3 students' in pg.inner_text('#rc-history'))
    chk('form is cleared after sending (no accidental second send)', pg.input_value('#rc-ann-title') == '' and pg.input_value('#rc-ann-msg') == '')
    dbmut(pg, "d.mail_not_configured=true"); pg.fill('#rc-ann-title', 'Second notice'); pg.fill('#rc-ann-msg', 'Another important notice for everybody.'); pg.click('#rc-c-btn'); pg.click('#rc-confirm-ok'); t = wait_msg(pg, 'Announcement recorded')
    chk('when e-mail is not configured the screen says e-mails are queued and NOT sent', 'NOT sent yet' in t and 'not configured' in t, t); dbmut(pg, "d.mail_not_configured=false")
    pg.goto(BASE + 'my-results.html'); login_token(pg, s1, 's1@t.test'); pg.goto(BASE + 'my-results.html'); pg.wait_for_selector('#results:not([hidden])'); chk('student still sees NO results after announcements', pg.is_visible('#mr-empty'))

    # ---- OPTION B ----
    open_admin(pg, aid); pg.click('#rc-tab-b'); pg.wait_for_selector('#rc-b:not([hidden])'); chk('emergency button is clearly visible and enabled once the exam is closed', pg.inner_text('#rc-b-btn') == 'Release Now (Emergency Release)' and not pg.is_disabled('#rc-b-btn'))
    pg.click('#rc-b-btn'); pg.wait_for_selector('.modal'); mt = pg.inner_text('.modal')
    chk('confirmation shows the exam title, number of students, and explains immediate availability', 'Release Now (Emergency Release)' in mt and 'Anatomy Final Exam' in mt and 'who will be e-mailed: 2' in mt and 'IMMEDIATELY' in mt, mt)
    pg.click('#rc-confirm-cancel'); chk('cancel releases nothing', pg.inner_text('#rc-state') == 'RESCHEDULED' and not dbget(pg).get('rcev')[-1]['action'] == 'emergency_release')
    pg.click('#rc-b-btn'); pg.click('#rc-confirm-ok'); t = wait_msg(pg, 'Results released'); d = dbget(pg)
    chk('results released at once, status RELEASED, e-mails sent only to students with results (2)', pg.inner_text('#rc-state') == 'RELEASED' and len([m for m in d['rcmail'] if m['kind'] == 'results_released']) == 2 and '2 e-mails queued' in t and 'accepted' in t, t)
    chk('release recorded (admin, time, exam id, action) in the release history and the audit log', d['rcev'][-1]['action'] == 'emergency_release' and d['rcev'][-1]['admin'] == 'Admin One' and d['rcev'][-1]['exam_id'] == 'ex-rc' and any(a['action'] == 'results_released_now' and a['entity_id'] == 'ex-rc' and a['admin_id'] == aid for a in d['exaudit']))
    chk('both change and release buttons are disabled afterwards (no duplicate release)', pg.is_disabled('#rc-a-btn') and pg.is_disabled('#rc-b-btn'))
    r = rpc_as(pg, 'admin_emergency_release', {'p_exam': 'ex-rc'}); chk('a second release attempt is refused by the server', r['code'] == '55000' and 'already_released' in r['msg'], str(r))
    r = rpc_as(pg, 'admin_reschedule_results', {'p_exam': 'ex-rc', 'p_release_at': '2031-01-01T00:00:00Z'}); chk('rescheduling after release is refused', r['code'] == '55000', str(r))
    chk('still exactly 2 release e-mails after the retries', len([m for m in dbget(pg)['rcmail'] if m['kind'] == 'results_released']) == 2)
    pg.goto(BASE + 'my-results.html'); login_token(pg, s1, 's1@t.test'); pg.goto(BASE + 'my-results.html'); pg.wait_for_selector('.result-card'); chk('student sees the result immediately after the emergency release', '80' in pg.inner_text('.result-card'))
    login_token(pg, s3, 's3@t.test'); pg.goto(BASE + 'my-results.html'); pg.wait_for_selector('#results:not([hidden])'); chk('student without a result sees nothing', pg.is_visible('#mr-empty'))
    chk('students never receive other students e-mail addresses (no e-mail data reachable by a student)', rpc_as(pg, 'admin_email_log', {'p_exam': 'ex-rc'})['code'] == '42501')

    # ---- mobile ----
    c2 = ctx(br, w=390); m = c2.new_page(); me = js_errors(m); m.goto(BASE + 'login.html'); m.evaluate("(db)=>localStorage.setItem('mock_db',db)", pg.evaluate("localStorage.getItem('mock_db')"))
    login_token(m, aid, 'admin@t.test'); m.goto(BASE + 'admin-exam-results.html?exam=ex-rc'); m.wait_for_selector('#rc:not([hidden])'); m.click('#rc-tab-c'); m.fill('#rc-ann-title', 'Mobile check'); m.fill('#rc-ann-msg', 'Checking the layout on a phone screen.'); m.click('#rc-c-preview')
    chk('mobile 390px: no horizontal overflow with the announcement panel and preview open', not overflow(m)); m.screenshot(path=os.path.join(HERE, 'screenshot-release-control-390.png'), full_page=False)
    m.click('#rc-c-btn'); m.wait_for_selector('.modal'); chk('mobile: confirmation dialog fits the screen', m.evaluate("(()=>{const r=document.querySelector('.modal').getBoundingClientRect();return r.left>=0&&r.right<=window.innerWidth})()")); m.click('#rc-confirm-cancel')
    chk('no JavaScript errors', not errs and not me, str(errs + me))
    br.close()
bad = [r for r in R if not r[1]]; print(f'\n{len(R)-len(bad)}/{len(R)} checks passed'); sys.exit(1 if bad else 0)
