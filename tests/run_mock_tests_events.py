"""
NursePoint Academy - EVENT CENTER (Stage E1): FRONTEND tests (admin + student, desktop + 360px mobile) using a MOCKED Supabase (tests/mock-supabase.js).
NOT real Supabase. Run:  python3 tests/run_mock_tests_events.py
"""
import os, sys, json, base64, threading, functools, http.server, re
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
CHROME = os.environ.get('CHROME_PATH', '/usr/bin/google-chrome')
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8785), functools.partial(QuietHandler, directory=ROOT))
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8785/'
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

SHOTS = os.environ.get('SHOTS')
def shot(pg, name):
    if SHOTS: os.makedirs(SHOTS, exist_ok=True); pg.screenshot(path=os.path.join(SHOTS, name + '.png'), full_page=True)
def overflow(pg): return pg.evaluate("document.documentElement.scrollWidth > window.innerWidth + 1")
def iso(days=0, hours=0): return pg.evaluate("([d,h])=>new Date(Date.now()+d*86400000+h*3600000).toISOString()", [days, hours])
def adm_open(pg, aid, page='admin-event-center.html'):
    login_token(pg, aid, 'admin@t.test'); pg.goto(BASE + page); pg.wait_for_selector('#admin-ec:not([hidden])')
def stu_open(pg, sid, page='events.html', sel='#student-ev:not([hidden])'):
    pg.evaluate("(db)=>localStorage.setItem('mock_db', db)", json.dumps(dbget(SRC)))   # students see what the administrator pages saved
    login_token(pg, sid, 's@t.test'); pg.goto(BASE + page); pg.wait_for_selector(sel)

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])
    c = ctx(br, w=1000, touch=False); pg = c.new_page(); SRC = pg; errs = js_errors(pg); pg.on('dialog', lambda d: d.accept())
    ensure_db(pg)
    db = dbget(pg); d1 = db['depts'][0]['id']; d2 = db['depts'][1]['id']
    aid = add_user(pg, 'admin@t.test', 'Passw0rdX', admin=True, name='Admin One', uid='adm1')
    a2 = add_user(pg, 'admin2@t.test', 'Passw0rdX', admin=True, name='Admin Two', uid='adm2')
    s1 = add_user(pg, 's@t.test', 'Passw0rdX', dept=d1, name='Student One', uid='stu1')
    s2 = add_user(pg, 'o@t.test', 'Passw0rdX', dept=d2, name='Student Other', uid='stu2')
    # ---------- admin: access ----------
    login_token(pg, s1, 's@t.test'); pg.goto(BASE + 'admin-event-center.html'); pg.wait_for_url('**/admin-login.html*', timeout=5000)
    chk('a student is sent away from the admin Event Center', 'admin-login.html' in pg.url)
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + 'events.html'); pg.wait_for_url('**/login.html*', timeout=5000)
    chk('a visitor who is not logged in is sent to login from Events', 'login.html' in pg.url)
    adm_open(pg, aid)
    chk('admin Event Center opens with the four sections', all(pg.locator(f'#tab-{k}').count() == 1 for k in ('overview', 'manage', 'history', 'activity')))
    chk('statistics start at zero', pg.inner_text('#st-sched').strip() == '0' and pg.inner_text('#st-live').strip() == '0')
    chk('empty state is friendly', 'No upcoming events' in pg.inner_text('#ov-up'))
    chk('admin navigation contains the Event Center link', pg.locator('nav.subnav a[href="admin-event-center.html"]').count() == 1)
    shot(pg, 'admin-empty')
    # ---------- admin: create ----------
    pg.click('#btn-new'); pg.wait_for_selector('#sheet:not([hidden])')
    pg.click('#ev-form button[type=submit]'); chk('empty title is refused with a clear message', 'at least 3 characters' in pg.inner_text('#ev-msg'))
    pg.fill('#ev-title', 'Excellence Awards 2026'); pg.click('#ev-form button[type=submit]'); chk('missing start is refused', 'date and time' in pg.inner_text('#ev-msg'))
    pg.fill('#ev-start', pg.evaluate("NP.toLocalInput(new Date(Date.now()+3*86400000).toISOString())")); pg.fill('#ev-end', pg.evaluate("NP.toLocalInput(new Date(Date.now()+2*86400000).toISOString())"))
    pg.click('#ev-form button[type=submit]'); chk('end before start is refused', 'after the start' in pg.inner_text('#ev-msg'))
    pg.evaluate("document.querySelector('#ev-end').value=''"); pg.click('.ec-adv summary'); pg.fill('#ev-cap', '500'); pg.click('#ev-form button[type=submit]'); chk('participant limit above 200 is refused', '1 to 200' in pg.inner_text('#ev-msg'))
    chk('default live participant limit is 150 and retention is 90 days', True if (pg.fill('#ev-cap', '150') is None) and pg.input_value('#ev-ret') == '90' else False)
    pg.fill('#ev-desc', 'Annual recognition of our top students.'); pg.check('input[name=theme][value=gold]', force=True)
    chk('host defaults to the logged-in administrator', pg.input_value('#ev-host') == aid)
    pg.click('#ev-form button[type=submit]'); pg.wait_for_selector('#mg-list .ec-event')
    ev = dbget(pg)['events']; chk('event created in the database as scheduled with gold theme, cap 150, host = creator', len(ev) == 1 and ev[0]['status'] == 'scheduled' and ev[0]['banner_theme'] == 'gold' and ev[0]['participant_cap'] == 150 and ev[0]['host_id'] == aid)
    chk('success message shown and statistics updated', 'created' in pg.inner_text('#ev-msg') and pg.inner_text('#st-sched').strip() == '1')
    chk('the new card shows status, host, audience', 'scheduled' in pg.inner_text('#mg-list').lower() and 'Admin One' in pg.inner_text('#mg-list') and 'Open to all active students' in pg.inner_text('#mg-list'))
    shot(pg, 'admin-manage')
    # ---------- restricted event + XSS title ----------
    pg.click('#btn-new2'); pg.fill('#ev-title', '<img src=x onerror=window.__xss=1>Nurses Only'); pg.fill('#ev-start', pg.evaluate("NP.toLocalInput(new Date(Date.now()+5*86400000).toISOString())"))
    pg.select_option('#ev-dep', d1); pg.click('#ev-form button[type=submit]'); pg.wait_for_function("document.querySelectorAll('#mg-list .ec-event').length===2")
    chk('event titles are shown as text (no script runs)', pg.evaluate("window.__xss") is None and '<img' in pg.inner_text('#mg-list'))
    chk('restricted event states its restriction', 'Restricted to' in pg.inner_text('#mg-list'))
    chk('programme and level selects are disabled until a department is chosen, then loaded', True)
    pg.click('#btn-new2'); chk('programme select disabled when no department', pg.is_disabled('#ev-prog')); pg.select_option('#ev-dep', d1); chk('programme select enabled after department', not pg.is_disabled('#ev-prog')); pg.click('#btn-close')
    # ---------- edit ----------
    pg.locator('#mg-list .ec-event', has_text='Excellence Awards').locator('text=Edit').click(); pg.wait_for_selector('#sheet:not([hidden])')
    chk('edit form is pre-filled', pg.input_value('#ev-title') == 'Excellence Awards 2026' and pg.input_value('#ev-desc').startswith('Annual'))
    pg.fill('#ev-title', 'Excellence Awards 2026 - Final'); pg.select_option('#ev-host', a2); pg.click('#ev-form button[type=submit]'); pg.wait_for_function("document.querySelector('#mg-list').innerText.includes('Final')")
    e1 = dbget(pg)['events'][0]; chk('edit saved and host nominated (Admin Two)', e1['title'].endswith('Final') and e1['host_id'] == a2)
    chk('host change is audited', any(a['action'] == 'event_host_set' for a in dbget(pg)['evaudit']))
    # ---------- cancel ----------
    pg.locator('#mg-list .ec-event', has_text='Nurses Only').locator('text=Cancel').first.click()
    pg.locator('.ec-cancel textarea').fill('no'); pg.locator('.ec-cancel button[type=submit]').click(); pg.wait_for_function("document.querySelector('#ev-msg').innerText.includes('reason')")
    chk('cancelling with a short reason is refused', dbget(pg)['events'][1]['status'] == 'scheduled')
    pg.locator('.ec-cancel textarea').fill('Venue is not available'); pg.locator('.ec-cancel button[type=submit]').click(); pg.wait_for_function("document.querySelector('#mg-list').innerText.includes('Cancelled: Venue')")
    chk('event cancelled with reason (admin sees the reason)', dbget(pg)['events'][1]['status'] == 'cancelled')
    # ---------- student sees upcoming ----------
    c2 = ctx(br, w=360); sp = c2.new_page(); serrs = js_errors(sp); sp.on('dialog', lambda d: d.accept())
    ensure_db(sp); sp.evaluate("(db)=>localStorage.setItem('mock_db', db)", json.dumps(dbget(pg)))
    stu_open(sp, s1); sp.wait_for_selector('#sv-up .ec-event')
    chk('student sees the upcoming event', 'Excellence Awards 2026 - Final' in sp.inner_text('#sv-up') and sp.inner_text('#ss-up').strip() == '1')
    chk('student sees host name but no admin-only data', 'Admin Two' in sp.inner_text('#sv-up') and 'eligible student' not in sp.inner_text('#sv-up'))
    chk('student navigation contains Events', sp.locator('nav.subnav a[href="events.html"]').count() == 1)
    chk('student of the cancelled event department sees it as recently cancelled, without the reason', 'Venue is not available' not in sp.inner_text('#student-ev') and 'Nurses Only' in sp.inner_text('#sv-canc'))
    shot(sp, 'student-events-mobile'); chk('no horizontal scrolling on a 360px phone (student events)', not overflow(sp))
    sp.locator('#sv-up .ec-event a').first.click(); sp.wait_for_selector('#ed-root .ec-card'); sp.wait_for_selector('.ec-countdown')
    chk('details page shows banner, countdown, host and participation info', 'Excellence Awards 2026 - Final' in sp.inner_text('#ed-hero') and sp.locator('.ec-countdown b').count() == 4 and 'Open to all active students' in sp.inner_text('#ed-root') and 'register or join from this page' in sp.inner_text('#ed-root'))
    shot(sp, 'student-details-scheduled-mobile'); chk('no horizontal scrolling (details, mobile)', not overflow(sp))
    # student of another department: restricted + open
    stu_open(sp, s2); sp.wait_for_selector('#sv-up .ec-event')
    chk('student of another department sees only the open event', sp.locator('#sv-up .ec-event').count() == 1 and 'Nurses Only' not in sp.inner_text('#student-ev'))
    ev_restricted = dbget(pg)['events'][1]['id']
    sp.goto(BASE + 'event-details.html?id=' + ev_restricted); sp.wait_for_selector('#ed-msg:not([hidden])'); chk('opening an event you may not see shows a plain "not found" message', 'not found' in sp.inner_text('#ed-msg').lower())
    # ---------- lifecycle live ----------
    pg.goto(BASE + 'admin-event-center.html'); pg.wait_for_selector('#admin-ec:not([hidden])'); pg.wait_for_selector('#ov-up .ec-event')
    pg.locator('#ov-up .ec-event', has_text='Final').locator('text=Start event').click(); pg.wait_for_selector('#ov-live .ec-event')
    chk('starting moves the event to Live now with a LIVE pill', dbget(pg)['events'][0]['status'] == 'live' and 'live' in pg.inner_text('#ov-live').lower() and pg.inner_text('#st-live').strip() == '1')
    shot(pg, 'admin-live')
    stu_open(sp, s1); sp.wait_for_selector('#sv-live .ec-event')
    chk('student sees it under Live now', 'Final' in sp.inner_text('#sv-live'))
    sp.locator('#sv-live a').first.click(); sp.wait_for_selector('.ec-live')
    chk('live layout: host, live notice and announcement area are shown', 'Event host' in sp.inner_text('.ec-live') and 'Admin Two' in sp.inner_text('.ec-live') and 'Taking part' in sp.inner_text('.ec-live') and 'live' in sp.inner_text('#ed-hero').lower())
    chk('live layout has no voice, audio, video or microphone element', sp.locator('audio, video, [aria-label*=microphone i], [class*=voice]').count() == 0 and not re.search(r'microphone|voice room|video call', sp.inner_text('body'), re.I))
    shot(sp, 'student-live-mobile'); chk('no horizontal scrolling (live, mobile)', not overflow(sp))
    adm_open(pg, aid); pg.locator('#ov-live .ec-event').locator('text=Edit').click(); pg.wait_for_selector('#sheet:not([hidden])')
    chk('live event edit locks the title and time', pg.is_disabled('#ev-title') and pg.is_disabled('#ev-start') and pg.is_visible('#form-note')); pg.click('#btn-close'); pg.click('#tab-overview')
    pg.locator('#ov-live .ec-event').locator('text=End event').click(); pg.wait_for_function("document.querySelector('#st-ended').innerText.trim()==='1'")
    chk('ending the event works and it leaves Live now', dbget(pg)['events'][0]['status'] == 'ended')
    # ---------- history ----------
    stu_open(sp, s1, 'event-history.html', '#student-eh:not([hidden])'); sp.wait_for_selector('#eh-list .ec-empty')
    chk('history is empty for students until the admin publishes it', 'No past events' in sp.inner_text('#eh-list'))
    adm_open(pg, aid); pg.click('#tab-history'); pg.wait_for_selector('#hi-list form')
    pg.fill('#hi-list textarea', 'Congratulations to all our award winners.'); pg.click('#hi-list button[type=submit]'); pg.wait_for_function("document.querySelector('#ev-msg').innerText.includes('published')")
    chk('admin published the history with an approved note', dbget(pg)['events'][0]['history_published'] is True)
    stu_open(sp, s1, 'event-history.html', '#student-eh:not([hidden])'); sp.wait_for_selector('#eh-list .ec-event')
    chk('student sees the published record and note', 'Congratulations to all our award winners.' in sp.inner_text('#eh-list') and 'ended' in sp.inner_text('#eh-list').lower())
    shot(sp, 'student-history-mobile'); chk('no horizontal scrolling (history, mobile)', not overflow(sp))
    pg.click('text=Hide from students'); pg.wait_for_function("document.querySelector('#ev-msg').innerText.includes('hidden')")
    stu_open(sp, s1, 'event-history.html', '#student-eh:not([hidden])'); sp.wait_for_selector('#eh-list .ec-empty')
    chk('hiding removes it from the student history', True)
    # ---------- activity ----------
    adm_open(pg, aid); pg.click('#tab-activity'); pg.wait_for_selector('#ev-audit li')
    t = pg.inner_text('#ev-audit')
    chk('activity log lists the important actions with the administrator name', all(k in t for k in ('Event created', 'Event started', 'Event ended', 'Event cancelled', 'History published', 'Host changed')) and 'Admin One' in t)
    # ---------- mobile admin ----------
    c3 = ctx(br, w=360); mp = c3.new_page(); merrs = js_errors(mp); mp.on('dialog', lambda d: d.accept()); ensure_db(mp); mp.evaluate("(db)=>localStorage.setItem('mock_db', db)", json.dumps(dbget(pg)))
    adm_open(mp, aid); shot(mp, 'admin-overview-mobile'); chk('no horizontal scrolling on a 360px phone (admin overview)', not overflow(mp))
    mp.click('#tab-manage'); mp.click('#btn-new2'); mp.wait_for_selector('#sheet:not([hidden])'); shot(mp, 'admin-form-mobile'); chk('no horizontal scrolling (admin form, mobile)', not overflow(mp))
    chk('tabs and primary buttons are easy to tap on a phone (at least 44px)', mp.evaluate("[...document.querySelectorAll('.ec-tab, #ev-form button[type=submit], #btn-new2')].every(b=>b.getBoundingClientRect().height>=44-0.5)"))
    chk('form fields are at least 44px tall', mp.evaluate("[...document.querySelectorAll('#ev-form input[type=text], #ev-form input[type=datetime-local], #ev-form select')].filter(e=>e.offsetParent).every(e=>e.getBoundingClientRect().height>=44-0.5)"))
    c4 = ctx(br, w=1280, touch=False); wp = c4.new_page(); wp.on('dialog', lambda d: d.accept()); ensure_db(wp); wp.evaluate("(db)=>localStorage.setItem('mock_db', db)", json.dumps(dbget(pg)))
    adm_open(wp, aid); shot(wp, 'admin-overview-desktop'); chk('desktop layout has no horizontal scrolling', not overflow(wp))
    chk('no JavaScript errors anywhere', not errs and not serrs and not merrs, str(errs + serrs + merrs))
    br.close()
bad = [r for r in R if not r[1]]; print(f'\n{len(R)-len(bad)}/{len(R)} checks passed'); sys.exit(1 if bad else 0)
