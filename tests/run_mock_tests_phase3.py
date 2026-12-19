"""
NursePoint Academy - Phase 3 FRONTEND tests (courses, enrollment) using a MOCKED Supabase (tests/mock-supabase.js).
These test the website's behaviour (forms, lists, search, filters, guards, messages, layout). They do NOT test real Supabase.
Database/RLS rules are tested separately on real PostgreSQL: supabase/tests/run_local_db_tests.sh (not Supabase either).
Run:  python3 tests/run_mock_tests_phase3.py
"""
"""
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


def seed_course(pg, id, code, title, dept='d1', allx=False, status='published', enroll=True, approval=False, objs=None, desc=''):
    dbmut(pg, f"""d.courses=d.courses||[];d.courses.push({{id:{json.dumps(id)},code:{json.dumps(code)},title:{json.dumps(title)},description:{json.dumps(desc or ('About ' + title))},department_id:{'null' if allx else json.dumps(dept)},applies_to_all:{str(allx).lower()},level:'year-1',duration_weeks:8,cover_image_path:null,learning_objectives:{json.dumps(objs or [])},status:{json.dumps(status)},enrollment_enabled:{str(enroll).lower()},requires_approval:{str(approval).lower()},published_at:new Date().toISOString(),created_by:'adm1',created_at:new Date().toISOString(),updated_at:new Date().toISOString()}})""")
def rpc(pg, name, args):
    return pg.evaluate("([n,a])=>NP.client().rpc(n,a).then(r=>({d:r.data,e:r.error&&{code:r.error.code,message:r.error.message}}))", [name, args])
def table(pg, t, op, payload=None):
    return pg.evaluate("""([t,op,p])=>{const q=NP.client().from(t);const x=op==='insert'?q.insert(p).select('id'):op==='update'?q.update(p).select('id'):op==='delete'?q.delete().select('id'):q.select('id');return x.then(r=>({d:r.data,e:r.error&&{code:r.error.code,message:r.error.message}}))}""", [t, op, payload])
def rows_text(pg, sel): return pg.evaluate("(s)=>[...document.querySelectorAll(s)].map(e=>e.innerText.replace(/\\s+/g,' ').trim())", sel)
TINY = {'name': 'cover.png', 'mimeType': 'image/png', 'buffer': PNG}

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])

    # ======================= ADMIN: COURSES MANAGEMENT =======================
    c = ctx(br, 1024, touch=False); pg = c.new_page(); errs = js_errors(pg); ensure_db(pg)
    pg.on('dialog', lambda d: d.accept())
    add_user(pg, 'admin@example.com', 'AdminPass1', admin=True, name='Admin One', uid='adm1')
    add_user(pg, 'gn@example.com', 'Passw0rdX', dept='d1', name='Gn Student', uid='stu1')
    add_user(pg, 'mw@example.com', 'Passw0rdX', dept='d3', name='Mw Student', uid='stu2')
    add_user(pg, 'cn@example.com', 'Passw0rdX', dept='d2', name='Cn Student', uid='stu3')
    login_token(pg, 'adm1', 'admin@example.com'); pg.goto(BASE + 'admin-courses.html'); pg.wait_for_selector('#admin-courses:not([hidden])')
    chk('admin courses: department choices are the three departments plus "all departments"', sorted(pg.evaluate("[...document.querySelectorAll('#c-dept option')].map(o=>o.value).filter(Boolean)")) == sorted(['community-nursing', 'general-nursing', 'midwifery', 'all']))
    chk('admin courses: empty database shows zero statistics and an empty-state message', pg.inner_text('#cs-total') == '0' and pg.is_visible('#c-empty'))
    def newcourse(title, code, dept, level='year-1', dur='12', desc='A description of the course.', objs='', st='draft', enroll=True, approval=False):
        pg.click('#btn-new'); pg.fill('#c-title', title); pg.fill('#c-code', code); pg.select_option('#c-dept', dept); pg.select_option('#c-level', level)
        pg.fill('#c-duration', dur); pg.fill('#c-desc', desc); pg.fill('#c-obj', objs); pg.select_option('#c-status', st)
        pg.set_checked('#c-enroll', enroll); pg.set_checked('#c-approval', approval); pg.click('#course-form button[type=submit]')
    newcourse('Fundamentals of Nursing', 'gns 101', 'general-nursing', objs='Explain basic nursing care\n\n   \nPerform vital signs checks')
    pg.wait_for_selector('#list-view:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#c-body tr').length===1")
    d = dbget(pg); c1 = d['courses'][0]
    chk('admin: creates a course for one department (code upper-cased, department assigned, draft, creator recorded)', c1['code'] == 'GNS 101' and c1['department_id'] == 'd1' and c1['status'] == 'draft' and not c1['applies_to_all'] and c1['created_by'] == 'adm1')
    chk('admin: blank objective lines are dropped', c1['learning_objectives'] == ['Explain basic nursing care', 'Perform vital signs checks'], str(c1['learning_objectives']))
    chk('admin: success message shown and statistics update (1 total, 1 unpublished)', 'saved' in pg.inner_text('#list-msg') and pg.inner_text('#cs-total') == '1' and pg.inner_text('#cs-unpublished') == '1')
    newcourse('Professional Ethics', 'ETH100', 'all', level='all', st='published', dur='')
    pg.wait_for_function("document.querySelectorAll('#c-body tr').length===2")
    c2 = [x for x in dbget(pg)['courses'] if x['code'] == 'ETH100'][0]
    chk('admin: assigns a course to ALL departments (no single department, published date recorded)', c2['applies_to_all'] and c2['department_id'] is None and c2['status'] == 'published' and c2['published_at'] and c2['duration_weeks'] is None)
    newcourse('Duplicate Code Course', 'GNS101'.replace('GNS101', 'gns 101'), 'midwifery')
    s = status(pg, '#course-form .form-status')
    chk('admin: duplicate course code is refused with a clear message', 'already used' in s and len(dbget(pg)['courses']) == 2, s)
    pg.fill('#c-code', 'MW 101'); pg.fill('#c-duration', 'abc'); pg.click('#course-form button[type=submit]')
    chk('admin: invalid duration is refused', 'whole number' in pg.inner_text('#c-duration-err') and len(dbget(pg)['courses']) == 2)
    pg.fill('#c-duration', '10'); pg.fill('#c-title', ''); pg.click('#course-form button[type=submit]')
    chk('admin: missing title is blocked by form validation', 'required' in pg.inner_text('#c-title-err').lower() and len(dbget(pg)['courses']) == 2)
    pg.fill('#c-title', 'Antenatal Care'); pg.select_option('#c-status', 'published'); pg.click('#course-form button[type=submit]')
    pg.wait_for_function("document.querySelectorAll('#c-body tr').length===3")
    newcourse('Community Health', 'CN 101', 'community-nursing', st='draft'); pg.wait_for_function("document.querySelectorAll('#c-body tr').length===4")
    chk('admin: four courses stored with correct departments', sorted([(x['code'], x['department_id']) for x in dbget(pg)['courses']], key=lambda z: z[0]) == [('CN 101', 'd2'), ('ETH100', None), ('GNS 101', 'd1'), ('MW 101', 'd3')])
    # edit
    pg.click('#c-body tr:has-text("GNS 101") >> button:has-text("Edit")'); pg.wait_for_selector('#form-view:not([hidden])')
    chk('admin: edit form is filled with the saved values', pg.input_value('#c-title') == 'Fundamentals of Nursing' and pg.input_value('#c-code') == 'GNS 101' and pg.input_value('#c-dept') == 'general-nursing' and 'Perform vital signs' in pg.input_value('#c-obj'))
    pg.fill('#c-title', 'Fundamentals of Nursing I'); pg.fill('#c-duration', '14'); pg.click('#course-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    c1 = [x for x in dbget(pg)['courses'] if x['code'] == 'GNS 101'][0]
    chk('admin: edits course information (title, duration, updated date)', c1['title'] == 'Fundamentals of Nursing I' and c1['duration_weeks'] == 14 and c1['updated_at'] >= c1['created_at'])
    # publish / unpublish
    pg.click('#c-body tr:has-text("GNS 101") >> button:has-text("Publish")'); pg.wait_for_function("document.querySelector('#c-body tr:nth-child(1)')&&!![...document.querySelectorAll('#c-body tr')].find(r=>r.innerText.includes('GNS 101')&&r.innerText.includes('Published'))")
    chk('admin: publishes a course', [x for x in dbget(pg)['courses'] if x['code'] == 'GNS 101'][0]['status'] == 'published')
    pg.click('#c-body tr:has-text("GNS 101") >> button:has-text("Unpublish")'); pg.wait_for_function("!![...document.querySelectorAll('#c-body tr')].find(r=>r.innerText.includes('GNS 101')&&r.innerText.includes('Unpublished'))")
    chk('admin: unpublishes a course (kept as draft)', [x for x in dbget(pg)['courses'] if x['code'] == 'GNS 101'][0]['status'] == 'draft')
    pg.click('#c-body tr:has-text("GNS 101") >> button:has-text("Publish")'); pg.wait_for_function("!![...document.querySelectorAll('#c-body tr')].find(r=>r.innerText.includes('GNS 101')&&r.innerText.includes('Published'))")
    # search / filter
    pg.fill('#c-search', 'ethics'); pg.wait_for_function("document.querySelectorAll('#c-body tr').length===1&&document.querySelector('#c-body').innerText.includes('ETH100')")
    chk('admin: search by title', 'ETH100' in rows_text(pg, '#c-body tr')[0])
    pg.fill('#c-search', 'cn 1'); pg.wait_for_function("document.querySelectorAll('#c-body tr').length===1&&document.querySelector('#c-body').innerText.includes('CN 101')")
    chk('admin: search by code', 'Community Health' in rows_text(pg, '#c-body tr')[0])
    pg.fill('#c-search', ''); pg.wait_for_function("document.querySelectorAll('#c-body tr').length===4")
    pg.select_option('#c-dept-f', 'd1'); pg.wait_for_function("document.querySelectorAll('#c-body tr').length===1&&document.querySelector('#c-body').innerText.includes('GNS 101')")
    chk('admin: filter by department', 'GNS 101' in rows_text(pg, '#c-body tr')[0])
    pg.select_option('#c-dept-f', 'all'); pg.wait_for_function("document.querySelectorAll('#c-body tr').length===1&&document.querySelector('#c-body').innerText.includes('ETH100')")
    chk('admin: filter "courses for all departments"', 'ETH100' in rows_text(pg, '#c-body tr')[0])
    pg.select_option('#c-dept-f', ''); pg.select_option('#c-status-f', 'draft'); pg.wait_for_function("document.querySelectorAll('#c-body tr').length===1&&document.querySelector('#c-body').innerText.includes('CN 101')")
    chk('admin: filter by status (draft)', 'CN 101' in rows_text(pg, '#c-body tr')[0]); pg.select_option('#c-status-f', ''); pg.wait_for_function("document.querySelectorAll('#c-body tr').length===4")
    # cover image
    pg.click('#c-body tr:has-text("MW 101") >> button:has-text("Edit")'); pg.set_input_files('#c-cover', files=[TINY]); pg.wait_for_selector('#cv-preview img')
    pg.click('#course-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    d = dbget(pg); mw = [x for x in d['courses'] if x['code'] == 'MW 101'][0]
    chk('admin: uploads a cover image (shrunk JPEG stored, path saved on the course)', mw['cover_image_path'] and mw['cover_image_path'].endswith('.jpg') and mw['cover_image_path'] in d['storage'], str(mw['cover_image_path']))
    pg.click('#c-body tr:has-text("MW 101") >> button:has-text("Edit")'); pg.check('#c-cover-remove'); pg.click('#course-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    d = dbget(pg); mw = [x for x in d['courses'] if x['code'] == 'MW 101'][0]
    chk('admin: removes a cover image (path cleared and file deleted)', mw['cover_image_path'] is None and d['storage'] == [])
    pg.click('#c-body tr:has-text("MW 101") >> button:has-text("Edit")'); pg.set_input_files('#c-cover', files=[{'name': 'x.txt', 'mimeType': 'text/plain', 'buffer': b'hello'}])
    chk('admin: a non-image file is refused', 'JPG, PNG or WebP' in pg.inner_text('#c-cover-err')); pg.click('#btn-cancel')
    # archive + delete
    pg.click('#c-body tr:has-text("CN 101") >> button:has-text("Edit")'); pg.select_option('#c-status', 'archived'); pg.click('#course-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    chk('admin: archives a course', [x for x in dbget(pg)['courses'] if x['code'] == 'CN 101'][0]['status'] == 'archived' and pg.inner_text('#cs-archived') == '1')
    pg.click('#c-body tr:has-text("CN 101") >> button:has-text("Edit")'); pg.click('#btn-delete'); pg.wait_for_selector('#list-view:not([hidden])')
    chk('admin: deletes a course that has no enrollments', [x['code'] for x in dbget(pg)['courses']].count('CN 101') == 0 and len(dbget(pg)['courses']) == 3)
    chk('admin dashboard statistics come from the database (total 3, published 3)', pg.inner_text('#cs-total') == '3' and pg.inner_text('#cs-published') == '3')
    chk('admin courses: no JavaScript errors', not errs, str(errs[:3])); c.close()

    # ======================= STUDENT: VISIBILITY, SEARCH, FILTER, ENROLLMENT =======================
    c = ctx(br, 1024, touch=False); pg = c.new_page(); errs = js_errors(pg); ensure_db(pg)
    pg.on('dialog', lambda d: d.accept())
    add_user(pg, 'admin@example.com', 'AdminPass1', admin=True, name='Admin One', uid='adm1')
    add_user(pg, 'gn@example.com', 'Passw0rdX', dept='d1', name='Gn Student', uid='stu1')
    add_user(pg, 'mw@example.com', 'Passw0rdX', dept='d3', name='Mw Student', uid='stu2')
    add_user(pg, 'cn@example.com', 'Passw0rdX', dept='d2', name='Cn Student', uid='stu3')
    seed_course(pg, '00000000-0000-4000-8000-000000000001', 'GNS 101', 'Fundamentals of Nursing', dept='d1', objs=['Explain basic nursing care', 'Perform vital signs checks'], desc='First line.\nSecond line.')
    seed_course(pg, '00000000-0000-4000-8000-000000000002', 'ETH100', 'Professional Ethics', allx=True)
    seed_course(pg, '00000000-0000-4000-8000-000000000003', 'MW 101', 'Antenatal Care', dept='d3')
    seed_course(pg, '00000000-0000-4000-8000-000000000004', 'GNS 999', 'Unpublished General Course', dept='d1', status='draft')
    seed_course(pg, '00000000-0000-4000-8000-000000000005', 'CN 101', 'Community Health', dept='d2')
    seed_course(pg, '00000000-0000-4000-8000-000000000006', 'GNS 000', 'Archived General Course', dept='d1', status='archived')
    seed_course(pg, '00000000-0000-4000-8000-000000000007', 'GNS 102', 'Closed Enrollment Course', dept='d1', enroll=False)
    seed_course(pg, '00000000-0000-4000-8000-000000000008', 'GNS 103', 'Approval Course', dept='d1', approval=True)
    login_token(pg, 'stu1', 'gn@example.com'); pg.goto(BASE + 'my-courses.html'); pg.wait_for_selector('#mc:not([hidden])'); pg.wait_for_selector('#mc-grid .course-card')
    titles = sorted(rows_text(pg, '#mc-grid .course-card h3'))
    chk('student GN: sees only published GN courses and all-department courses', titles == sorted(['Fundamentals of Nursing', 'Professional Ethics', 'Closed Enrollment Course', 'Approval Course']), str(titles))
    chk('student GN: does not see unpublished, archived, Midwifery or Community courses', not any(t in titles for t in ['Unpublished General Course', 'Archived General Course', 'Antenatal Care', 'Community Health']))
    chk('student: course cards show code, department, level and duration', all(x in pg.inner_text('#mc-grid') for x in ['GNS 101', 'General Nursing', 'All departments', 'Year 1', '8 weeks']))
    pg.fill('#mc-search', 'ethic'); chk('student: search by title', rows_text(pg, '#mc-grid .course-card h3') == ['Professional Ethics'])
    pg.fill('#mc-search', 'gns 101'); chk('student: search by code', rows_text(pg, '#mc-grid .course-card h3') == ['Fundamentals of Nursing'])
    pg.fill('#mc-search', 'zzz'); chk('student: no match shows an empty message', pg.is_visible('#mc-empty') and 'No courses match' in pg.inner_text('#mc-empty')); pg.fill('#mc-search', '')
    pg.select_option('#mc-dept', 'all'); chk('student: filter by courses for all departments', rows_text(pg, '#mc-grid .course-card h3') == ['Professional Ethics'])
    pg.select_option('#mc-dept', 'dept'); chk('student: filter by my department', len(rows_text(pg, '#mc-grid .course-card h3')) == 3 and 'General Nursing' in pg.inner_text('#mc-dept option[value=dept]'))
    pg.select_option('#mc-dept', '')
    chk('student: closed course shows "Enrollment closed" and no enroll button', pg.locator('.course-card:has-text("Closed Enrollment Course") button').count() == 0 and 'Enrollment closed' in pg.inner_text('.course-card:has-text("Closed Enrollment Course")'))
    pg.click('.course-card:has-text("Fundamentals of Nursing") button:has-text("Enroll")'); pg.wait_for_selector('.course-card:has-text("Fundamentals of Nursing") .status-pill.active')
    en = dbget(pg)['enrollments']
    chk('enrollment: student enrolls (active, date recorded, one row)', len(en) == 1 and en[0]['status'] == 'active' and en[0]['student_id'] == 'stu1' and en[0]['enrolled_at'])
    r = rpc(pg, 'enroll_in_course', {'p_course_id': '00000000-0000-4000-8000-000000000001'}); chk('enrollment: duplicate enrollment is refused', r['e'] and 'already_enrolled' in r['e']['message'] and len(dbget(pg)['enrollments']) == 1)
    pg.click('.course-card:has-text("Approval Course") button:has-text("Request")'); pg.wait_for_selector('.course-card:has-text("Approval Course") .status-pill.pending')
    chk('enrollment: approval-required course starts as Pending', [e for e in dbget(pg)['enrollments'] if e['course_id'] == '00000000-0000-4000-8000-000000000008'][0]['status'] == 'pending' and 'sent' in pg.inner_text('#mc-msg'))
    chk('security: enrolling in another department is refused', 'wrong_department' in rpc(pg, 'enroll_in_course', {'p_course_id': '00000000-0000-4000-8000-000000000003'})['e']['message'])
    chk('security: enrolling in an unpublished course is refused', 'course_not_available' in rpc(pg, 'enroll_in_course', {'p_course_id': '00000000-0000-4000-8000-000000000004'})['e']['message'])
    chk('security: enrolling in an archived course is refused', 'course_not_available' in rpc(pg, 'enroll_in_course', {'p_course_id': '00000000-0000-4000-8000-000000000006'})['e']['message'])
    chk('security: enrolling where enrollment is closed is refused', 'enrollment_closed' in rpc(pg, 'enroll_in_course', {'p_course_id': '00000000-0000-4000-8000-000000000007'})['e']['message'])
    chk('security: student cannot insert an enrollment directly', table(pg, 'course_enrollments', 'insert', {'course_id': '00000000-0000-4000-8000-000000000002', 'student_id': 'stu1', 'status': 'completed'})['e']['code'] == '42501')
    chk('security: student cannot change enrollment status directly', table(pg, 'course_enrollments', 'update', {'status': 'completed'})['e']['code'] == '42501')
    chk('security: student cannot create / edit / delete courses', table(pg, 'courses', 'insert', {'code': 'HACK', 'title': 'Hack', 'applies_to_all': True})['e']['code'] == '42501'
        and table(pg, 'courses', 'update', {'status': 'published'})['d'] == [] and table(pg, 'courses', 'delete')['d'] == [] and len(dbget(pg)['courses']) == 8)
    chk('security: student cannot read the course the other department owns, even by id', pg.evaluate("NP.client().from('courses').select('id').eq('id','00000000-0000-4000-8000-000000000003').maybeSingle().then(r=>r.data)") is None)
    chk('security: student cannot use admin functions', rpc(pg, 'admin_set_enrollment_status', {'p_enrollment_id': 'x', 'p_status': 'active'})['e']['code'] == '42501' and rpc(pg, 'admin_course_stats', {})['e']['code'] == '42501')
    pg.click('#tab-mine'); pg.wait_for_function("document.querySelectorAll('#mc-grid .course-card').length===2")
    chk('student: "My enrolled courses" tab lists only enrolled courses', sorted(rows_text(pg, '#mc-grid .course-card h3')) == ['Approval Course', 'Fundamentals of Nursing'])
    # details page
    pg.goto(BASE + 'course.html?id=00000000-0000-4000-8000-000000000001'); pg.wait_for_selector('#cd:not([hidden])')
    chk('course details: shows title, code, department, level, duration, description, objectives and enrollment status',
        pg.inner_text('#cd-title') == 'Fundamentals of Nursing' and pg.inner_text('#cd-code') == 'GNS 101' and pg.inner_text('#cd-dept') == 'General Nursing' and pg.inner_text('#cd-level') == 'Year 1'
        and pg.inner_text('#cd-duration') == '8 weeks' and pg.locator('#cd-desc p').count() == 2 and rows_text(pg, '#cd-obj li') == ['Explain basic nursing care', 'Perform vital signs checks'] and 'Active' in pg.inner_text('#cd-status'))
    pg.click('#btn-cancel'); pg.wait_for_selector('#btn-enroll')
    chk('enrollment: student cancels own enrollment (status Cancelled, button changes to Enroll again)', [e for e in dbget(pg)['enrollments'] if e['course_id'] == '00000000-0000-4000-8000-000000000001'][0]['status'] == 'cancelled' and 'Enroll again' in pg.inner_text('#btn-enroll'))
    pg.click('#btn-enroll'); pg.wait_for_selector('#btn-cancel')
    chk('enrollment: re-enrolling re-opens the same row (no duplicate)', len([e for e in dbget(pg)['enrollments'] if e['course_id'] == '00000000-0000-4000-8000-000000000001']) == 1 and [e for e in dbget(pg)['enrollments'] if e['course_id'] == '00000000-0000-4000-8000-000000000001'][0]['status'] == 'active')
    pg.goto(BASE + 'course.html?id=00000000-0000-4000-8000-000000000003'); pg.wait_for_function("document.querySelector('#guard-msg').textContent.includes('not available')")
    chk('course details: another department\'s course is not available', pg.is_hidden('#cd'))
    pg.goto(BASE + 'course.html?id=00000000-0000-4000-8000-000000000004'); pg.wait_for_function("document.querySelector('#guard-msg').textContent.includes('not available')"); chk('course details: unpublished course is not available', pg.is_hidden('#cd'))
    pg.goto(BASE + 'course.html?id=not-an-id'); pg.wait_for_function("document.querySelector('#guard-msg').textContent.includes('not valid')"); chk('course details: malformed id is rejected', pg.is_hidden('#cd'))
    pg.goto(BASE + 'dashboard.html'); pg.wait_for_selector('#dash:not([hidden])'); pg.wait_for_function("document.querySelector('#dc-available').textContent!=='–'")
    chk('student dashboard: real course figures (4 available, 2 enrolled, 1 active, 0 completed, 1 pending)', [pg.inner_text(x) for x in ('#dc-available', '#dc-enrolled', '#dc-active', '#dc-completed', '#dc-pending')] == ['4', '2', '1', '0', '1'], str([pg.inner_text(x) for x in ('#dc-available', '#dc-enrolled', '#dc-active', '#dc-completed', '#dc-pending')]))
    chk('student dashboard: lists enrolled courses with links', pg.locator('#dc-list a').count() == 2 and pg.get_attribute('#dc-list a >> nth=0', 'href').startswith('course.html?id='))
    chk('student dashboard: existing sections still present (profile, department, edit form, coming-soon cards)', pg.is_visible('#d-name') and pg.is_visible('#d-dept-big') and pg.is_visible('#p-name') and pg.locator('.soon-grid .mod').count() == 7)
    # midwifery / community students
    login_token(pg, 'stu2', 'mw@example.com'); pg.goto(BASE + 'my-courses.html'); pg.wait_for_selector('#mc-grid .course-card')
    chk('student MW: sees Midwifery and all-department courses only', sorted(rows_text(pg, '#mc-grid .course-card h3')) == ['Antenatal Care', 'Professional Ethics'], str(rows_text(pg, '#mc-grid .course-card h3')))
    login_token(pg, 'stu3', 'cn@example.com'); pg.goto(BASE + 'my-courses.html'); pg.wait_for_selector('#mc-grid .course-card')
    chk('student CN: sees Community and all-department courses only', sorted(rows_text(pg, '#mc-grid .course-card h3')) == ['Community Health', 'Professional Ethics'])
    # access control of pages
    login_token(pg, 'stu1', 'gn@example.com'); pg.goto(BASE + 'admin-courses.html'); pg.wait_for_url('**/admin-login.html*')
    chk('security: student is refused at the admin courses page (and signed out)', 'admin-login' in pg.url)
    login_token(pg, 'stu1', 'gn@example.com'); pg.goto(BASE + 'admin-enrollments.html'); pg.wait_for_url('**/admin-login.html*'); chk('security: student is refused at the admin enrollments page', 'admin-login' in pg.url)
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + 'my-courses.html'); pg.wait_for_url('**/login.html*'); chk('security: logged-out visitor is sent to login from My Courses', 'login.html' in pg.url)
    pg.goto(BASE + 'course.html?id=00000000-0000-4000-8000-000000000001'); pg.wait_for_url('**/login.html*'); chk('security: logged-out visitor is sent to login from course details', 'login.html' in pg.url)
    chk('student pages: no JavaScript errors', not errs, str(errs[:3])); c.close()

    # ======================= ADMIN: ENROLLMENT MANAGEMENT =======================
    c = ctx(br, 1024, touch=False); pg = c.new_page(); errs = js_errors(pg); ensure_db(pg)
    pg.on('dialog', lambda d: d.accept())
    add_user(pg, 'admin@example.com', 'AdminPass1', admin=True, name='Admin One', uid='adm1')
    add_user(pg, 'gn@example.com', 'Passw0rdX', dept='d1', name='Gn Student', uid='stu1'); add_user(pg, 'mw@example.com', 'Passw0rdX', dept='d3', name='Mw Student', uid='stu2')
    seed_course(pg, '00000000-0000-4000-8000-000000000001', 'GNS 101', 'Fundamentals of Nursing', dept='d1'); seed_course(pg, '00000000-0000-4000-8000-000000000003', 'MW 101', 'Antenatal Care', dept='d3', approval=True)
    login_token(pg, 'stu1', 'gn@example.com'); pg.goto(BASE + 'course.html?id=00000000-0000-4000-8000-000000000001'); pg.wait_for_selector('#btn-enroll'); pg.click('#btn-enroll'); pg.wait_for_selector('#btn-cancel')
    login_token(pg, 'stu2', 'mw@example.com'); pg.goto(BASE + 'course.html?id=00000000-0000-4000-8000-000000000003'); pg.wait_for_selector('#btn-enroll'); pg.click('#btn-enroll'); pg.wait_for_selector('#btn-cancel')
    chk('course details: approval course shows Pending after requesting', 'Pending' in pg.inner_text('#cd-status'))
    login_token(pg, 'adm1', 'admin@example.com'); pg.goto(BASE + 'admin-enrollments.html'); pg.wait_for_selector('#admin-enr:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#en-body tr').length===2")
    txt = pg.inner_text('#en-body')
    chk('admin enrollments: lists enrolled students with name, email, department, course and status', all(x in txt for x in ['Gn Student', 'mw@example.com', 'Midwifery', 'GNS 101', 'Pending', 'Active']))
    chk('admin enrollments: statistics come from real rows (2 total, 1 pending, 1 active)', [pg.inner_text(x) for x in ('#es-total', '#es-pending', '#es-active', '#es-completed', '#es-cancelled')] == ['2', '1', '1', '0', '0'])
    pg.click('#en-body tr:has-text("Mw Student") >> button:has-text("Approve")'); pg.wait_for_function("!![...document.querySelectorAll('#en-body tr')].find(r=>r.innerText.includes('Mw Student')&&r.innerText.includes('Active'))")
    chk('admin enrollments: approves a pending enrollment', [e for e in dbget(pg)['enrollments'] if e['student_id'] == 'stu2'][0]['status'] == 'active' and pg.inner_text('#es-pending') == '0' and pg.inner_text('#es-active') == '2')
    pg.click('#en-body tr:has-text("Gn Student") >> button:has-text("Mark completed")'); pg.wait_for_function("!![...document.querySelectorAll('#en-body tr')].find(r=>r.innerText.includes('Gn Student')&&r.innerText.includes('Completed'))")
    chk('admin enrollments: marks an enrollment completed', [e for e in dbget(pg)['enrollments'] if e['student_id'] == 'stu1'][0]['status'] == 'completed')
    pg.click('#en-body tr:has-text("Mw Student") >> button:has-text("Deactivate")'); pg.wait_for_function("!![...document.querySelectorAll('#en-body tr')].find(r=>r.innerText.includes('Mw Student')&&r.innerText.includes('Cancelled'))")
    chk('admin enrollments: deactivates (cancels) an enrollment', [e for e in dbget(pg)['enrollments'] if e['student_id'] == 'stu2'][0]['status'] == 'cancelled')
    pg.click('#en-body tr:has-text("Mw Student") >> button:has-text("Re-activate")'); pg.wait_for_function("!![...document.querySelectorAll('#en-body tr')].find(r=>r.innerText.includes('Mw Student')&&r.innerText.includes('Active'))")
    chk('admin enrollments: re-activates an enrollment', [e for e in dbget(pg)['enrollments'] if e['student_id'] == 'stu2'][0]['status'] == 'active')
    pg.fill('#en-search', 'gn stu'); pg.wait_for_function("document.querySelectorAll('#en-body tr').length===1&&document.querySelector('#en-body').innerText.includes('Gn Student')"); chk('admin enrollments: search by student name', 'Gn Student' in pg.inner_text('#en-body')); pg.fill('#en-search', ''); pg.wait_for_function("document.querySelectorAll('#en-body tr').length===2")
    pg.select_option('#en-course', '00000000-0000-4000-8000-000000000003'); pg.wait_for_function("document.querySelectorAll('#en-body tr').length===1&&document.querySelector('#en-body').innerText.includes('MW 101')"); chk('admin enrollments: filter by course', 'MW 101' in pg.inner_text('#en-body')); pg.select_option('#en-course', '')
    pg.select_option('#en-status', 'completed'); pg.wait_for_function("document.querySelectorAll('#en-body tr').length===1&&document.querySelector('#en-body').innerText.includes('Completed')"); chk('admin enrollments: filter by status', 'Gn Student' in pg.inner_text('#en-body')); pg.select_option('#en-status', '')
    # course with enrollments cannot be deleted; unpublishing hides it from the student
    pg.goto(BASE + 'admin-courses.html'); pg.wait_for_selector('#admin-courses:not([hidden])'); pg.click('#c-body tr:has-text("GNS 101") >> button:has-text("Edit")'); pg.click('#btn-delete')
    s = status(pg, '#course-form .form-status'); chk('admin: a course with enrolled students cannot be deleted (told to archive instead)', 'Archived' in s and len(dbget(pg)['courses']) == 2, s)
    pg.click('#btn-cancel'); pg.click('#c-body tr:has-text("GNS 101") >> button:has-text("Unpublish")'); pg.wait_for_function("!![...document.querySelectorAll('#c-body tr')].find(r=>r.innerText.includes('GNS 101')&&r.innerText.includes('Unpublished'))")
    login_token(pg, 'stu1', 'gn@example.com'); pg.goto(BASE + 'my-courses.html'); pg.wait_for_selector('#mc:not([hidden])'); pg.click('#tab-mine')
    chk('student: a course the admin unpublished disappears from the student (enrollment record is kept)', rows_text(pg, '#mc-grid .course-card') == [] and len(dbget(pg)['enrollments']) == 2)
    login_token(pg, 'adm1', 'admin@example.com'); pg.goto(BASE + 'admin-dashboard.html'); pg.wait_for_selector('#admin:not([hidden])'); pg.wait_for_function("document.querySelector('#cs-total').textContent!=='–'")
    chk('admin dashboard: course and enrollment statistics are real (2 courses, 1 published, 1 unpublished; 2 enrollments)', [pg.inner_text(x) for x in ('#cs-total', '#cs-published', '#cs-unpub', '#ce-total')] == ['2', '1', '1', '2'] and 'Midwifery courses' in pg.inner_text('#cs-depts'))
    chk('admin dashboard: existing student management still works (student table loads)', pg.locator('#stu-body tr').count() == 2)
    chk('admin enrollments: no JavaScript errors', not errs, str(errs[:3])); c.close()

    # ======================= LAYOUT AT SIX WIDTHS =======================
    over = []
    for w in (360, 390, 430, 768, 1024, 1440):
        c = ctx(br, w); pg = c.new_page(); errs = js_errors(pg); ensure_db(pg)
        add_user(pg, 'admin@example.com', 'AdminPass1', admin=True, name='Admin One With A Rather Long Name', uid='adm1')
        add_user(pg, 'gn@example.com', 'Passw0rdX', dept='d1', name='Gn Student With Long Name', uid='stu1')
        for i in range(12):
            seed_course(pg, f'00000000-0000-4000-9000-{i:012d}', f'GNS {200+i}', f'A Course With A Fairly Long Title Number {i} For Layout Checks', dept='d1', approval=i % 3 == 0, desc='This is a long description for layout testing. ' * 6)
            if i % 2 == 0: dbmut(pg, f"d.enrollments=d.enrollments||[];d.enrollments.push({{id:'ee{i}',course_id:'00000000-0000-4000-9000-{i:012d}',student_id:'stu1',status:['pending','active','completed','cancelled'][{i}%4],enrolled_at:new Date().toISOString()}})")
        def width(name):
            pg.wait_for_timeout(300); sw = pg.evaluate('document.documentElement.scrollWidth')
            if sw > w: over.append((name, w, sw))
        login_token(pg, 'adm1', 'admin@example.com')
        pg.goto(BASE + 'admin-courses.html'); pg.wait_for_selector('#admin-courses:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#c-body tr').length>0"); width('admin-courses.html')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-admin-courses-{w}.png'), full_page=True)
        pg.click('#btn-new'); width('admin-courses.html (form)')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-admin-course-form-{w}.png'), full_page=True)
        small = pg.evaluate("""()=>[...document.querySelectorAll('main button,main a.btn,main input:not([type=file]):not([type=checkbox]),main select')].filter(e=>{const r=e.getBoundingClientRect();return r.width>0&&r.height>0&&r.height<36&&!e.closest('[hidden]')}).map(e=>e.id||e.textContent.trim()).slice(0,4)""")
        if w < 500 and small: over.append(('small tap targets (admin course form)', w, small))
        pg.goto(BASE + 'admin-enrollments.html'); pg.wait_for_selector('#admin-enr:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#en-body tr').length>0"); width('admin-enrollments.html')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-admin-enrollments-{w}.png'), full_page=True)
        pg.goto(BASE + 'admin-dashboard.html'); pg.wait_for_selector('#admin:not([hidden])'); width('admin-dashboard.html')
        login_token(pg, 'stu1', 'gn@example.com')
        pg.goto(BASE + 'my-courses.html'); pg.wait_for_selector('#mc:not([hidden])'); pg.wait_for_selector('#mc-grid .course-card'); width('my-courses.html')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-my-courses-{w}.png'), full_page=True)
        small = pg.evaluate("""()=>[...document.querySelectorAll('main button,main a.btn,main input,main select')].filter(e=>{const r=e.getBoundingClientRect();return r.width>0&&r.height>0&&r.height<36&&!e.closest('[hidden]')}).map(e=>e.id||e.textContent.trim()).slice(0,4)""")
        if w < 500 and small: over.append(('small tap targets (my courses)', w, small))
        pg.goto(BASE + 'course.html?id=00000000-0000-4000-9000-000000000001'); pg.wait_for_selector('#cd:not([hidden])'); width('course.html')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-course-details-{w}.png'), full_page=True)
        pg.goto(BASE + 'dashboard.html'); pg.wait_for_selector('#dash:not([hidden])'); pg.wait_for_function("document.querySelector('#dc-available').textContent!=='–'"); width('dashboard.html')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-dashboard-courses-{w}.png'), full_page=True)
        chk(f'layout {w}px: no JavaScript errors on the course pages', not errs, str(errs[:2])); c.close()
    chk('layout: no horizontal scrolling / tiny tap targets at 360, 390, 430, 768, 1024, 1440 px on admin courses (list and form), admin enrollments, admin dashboard, My Courses, course details, student dashboard', not over, str(over))
    br.close()

passed = sum(1 for _, ok, _ in R if ok)
print(f'\nMOCK-SUPABASE PHASE 3 FRONTEND TESTS: {passed} passed, {len(R) - passed} failed, {len(R)} total')
sys.exit(0 if passed == len(R) else 1)
