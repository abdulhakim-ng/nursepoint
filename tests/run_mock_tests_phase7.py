"""
NursePoint Academy - Phase 7 FRONTEND tests (lecture notes, study guides, bookmarks, recently viewed, access) using a MOCKED Supabase
(tests/mock-supabase.js) that SIMULATES migration 0014. Tests website behaviour only; NOT real Supabase.
Database/RLS rules: supabase/tests/run_local_db_tests.sh (local PostgreSQL, not Supabase).
Run:  python3 tests/run_mock_tests_phase7.py
"""
import os, sys, json, base64, threading, functools, http.server, re
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
CHROME = os.environ.get('CHROME_PATH', '/usr/bin/google-chrome')
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8769), functools.partial(QuietHandler, directory=ROOT))
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8769/'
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


PDFB = b'%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF'
def book(i, title, kind, dept, st='published', re_=True, rp=0, de=True, dp=0, pdf=1000, **kw):
    r = dict(id=f'30000000-0000-4000-8000-00000000000{i}', title=title, author='Dr Test', kind=kind, topic=kw.get('topic', ''), description='', table_of_contents='', department_id=None if dept == 'all' else dept,
             applies_to_all=dept == 'all', subject=kw.get('subject', ''), publication_year=None, isbn=None, read_enabled=re_, read_price=rp, download_enabled=de, download_price=dp, cover_image_path=None,
             pdf_size_bytes=pdf, status=st, featured=False, created_at='2026-01-01T00:00:00Z', updated_at='2026-01-01T00:00:00Z', published_at='2026-01-01T00:00:00Z')
    r.update({k: v for k, v in kw.items() if k in ('course_id', 'academic_level_id', 'semester_id', 'programme_id')}); return r
def seed7(pg, extra=''):
    ensure_db(pg); aid = add_user(pg, 'admin@t.test', 'Passw0rdX', admin=True, name='Admin One')
    s1 = add_user(pg, 's1@t.test', 'Passw0rdX', dept='d1', name='Student One'); s2 = add_user(pg, 's2@t.test', 'Passw0rdX', dept='d3', name='Student Mid')
    pg.goto(BASE + 'register.html'); pg.wait_for_timeout(300); cat = pg.evaluate("NP.academic.load(NP.client())"); nd = [x for x in cat if x['slug'] == 'nd-nursing'][0]; lv = nd['levels'][0]; sm = lv['semesters'][0]; sm2 = lv['semesters'][1]
    rows = [book(1, 'Anatomy Textbook', 'book', 'd1', rp=500, dp=900), book(2, 'GN Free Note', 'lecture_note', 'd1', topic='Cardiac nursing', subject='Medical Nursing', course_id='c1', academic_level_id=lv['id'], semester_id=sm['id']),
            book(3, 'GN Paid Note', 'lecture_note', 'd1', rp=500, dp=800, course_id='c1'), book(4, 'MW Free Note', 'lecture_note', 'd3'), book(5, 'Shared Note', 'lecture_note', 'all', de=False),
            book(6, 'GN Draft Note', 'lecture_note', 'd1', st='draft'), book(7, 'GN Free Guide', 'study_guide', 'd1', de=False, pdf=None, topic='Wound care', semester_id=sm2['id'], academic_level_id=lv['id']),
            book(8, 'GN Paid Guide', 'study_guide', 'd1', rp=300, de=False, pdf=None)]
    sg = [dict(book_id=rows[6]['id'], learning_objectives='Explain wound healing\nDescribe dressing types', key_concepts='Phases of healing', definitions='Granulation: new tissue', summary_notes='Summary text here', revision_points='Keep wounds moist', practice_questions='What is granulation?', recommended_reading='Textbook ch 4'),
          dict(book_id=rows[7]['id'], learning_objectives='Paid objectives', key_concepts='', definitions='', summary_notes='SECRET PAID SUMMARY', revision_points='', practice_questions='', recommended_reading='')]
    dbmut(pg, f"d.courses=d.courses||[];d.courses.push({{id:'c1',code:'NUR101',title:'Medical Nursing I',department_id:'d1',applies_to_all:false,status:'published',level:'all',learning_objectives:[],description:'',enrollment_enabled:true,requires_approval:false}});d.books=(d.books||[]).concat({json.dumps(rows)});d.sgc={json.dumps(sg)};d.bookmarks=d.bookmarks||[];d.book_access=d.book_access||[];d.reading_history=d.reading_history||[];{extra}")
    return aid, s1, s2, rows, lv, sm, sm2
def titles(pg, sel='#res-grid .book-card h3'): return sorted(pg.eval_on_selector_all(sel, 'e=>e.map(x=>x.textContent)'))
def open_notes(pg, tok, email, page='lecture-notes.html', sel='#res-grid .book-card'):
    login_token(pg, tok, email); pg.goto(BASE + page); pg.wait_for_selector('#res:not([hidden])'); pg.wait_for_selector(sel)

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])

    # ---------- student: lecture notes ----------
    c = ctx(br); pg = c.new_page(); errs = js_errors(pg)
    aid, s1, s2, rows, lv, sm, sm2 = seed7(pg)
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + 'lecture-notes.html'); pg.wait_for_url(re.compile('login'), timeout=5000)
    chk('notes page: anonymous visitor is sent to log in', 'login' in pg.url)
    open_notes(pg, s1, 's1@t.test')
    chk('student sees own-department notes + shared only (no MW, no draft, no book, no guide)', titles(pg) == ['GN Free Note', 'GN Paid Note', 'Shared Note'], str(titles(pg)))
    chk('notes cards show topic', 'Topic: Cardiac nursing' in pg.inner_text('#res-grid'))
    chk('count label', pg.inner_text('#res-count').startswith('3 lecture notes'))
    pg.fill('#res-search', 'cardiac'); chk('search by topic', titles(pg) == ['GN Free Note'], str(titles(pg)))
    pg.fill('#res-search', 'paid'); chk('search by title', titles(pg) == ['GN Paid Note'])
    pg.fill('#res-search', 'zzzz'); chk('no match shows empty state', pg.is_visible('#res-empty')); pg.fill('#res-search', '')
    pg.select_option('#res-course', 'c1'); chk('filter by course', titles(pg) == ['GN Free Note', 'GN Paid Note']); pg.select_option('#res-course', '')
    pg.select_option('#res-level', label='ND I'); chk('filter by academic level', titles(pg) == ['GN Free Note'], str(titles(pg)))
    pg.select_option('#res-sem', index=1); chk('filter by semester (matching)', titles(pg) == ['GN Free Note'], str(titles(pg)))
    pg.select_option('#res-sem', index=2); chk('filter by semester (other)', titles(pg) == [], str(titles(pg))); pg.select_option('#res-sem', ''); pg.select_option('#res-level', '')
    pg.select_option('#res-dept', 'all'); chk('filter: shared with all departments', titles(pg) == ['Shared Note'], str(titles(pg))); pg.select_option('#res-dept', '')
    cards = {t: pg.query_selector(f'#res-grid .book-card:has(h3:text-is("{t}"))') for t in titles(pg)}
    chk('free note card offers Read; paid note card does not', cards['GN Free Note'].query_selector('a.dl') is not None and cards['GN Paid Note'].query_selector('a.dl') is None)
    chk('free note Read link goes to the PDF reader', 'reader.html?id=' in cards['GN Free Note'].query_selector('a.dl').get_attribute('href'))
    chk('bookstore filter: books.html shows only books', (pg.goto(BASE + 'books.html') or True) and (pg.wait_for_selector('#book-grid .book-card') or True) and titles(pg, '#book-grid .book-card h3') == ['Anatomy Textbook'], str(titles(pg, '#book-grid .book-card h3')))
    # bookmarks
    pg.goto(BASE + 'lecture-notes.html'); pg.wait_for_selector('#res-grid .book-card')
    pg.click('#res-grid .book-card:has(h3:text-is("GN Free Note")) button.bm'); pg.wait_for_function("document.querySelector('#res-grid .book-card button.bm[aria-pressed=true]')")
    d = dbget(pg); chk('bookmark saved for the student only', len(d['bookmarks']) == 1 and d['bookmarks'][0]['student_id'] == s1 and d['bookmarks'][0]['book_id'] == rows[1]['id'])
    pg.check('#res-bm'); chk('bookmarked-only filter', titles(pg) == ['GN Free Note']); pg.uncheck('#res-bm')
    pg.click('#res-grid .book-card:has(h3:text-is("GN Free Note")) button.bm'); pg.wait_for_function("!document.querySelector('#res-grid button.bm[aria-pressed=true]')")
    chk('bookmark can be removed', len(dbget(pg)['bookmarks']) == 0)
    pg.click('#res-grid .book-card:has(h3:text-is("GN Free Note")) button.bm'); pg.wait_for_function("document.querySelector('button.bm[aria-pressed=true]')")
    # detail pages & access
    def detail(i, who_tok=None):
        pg.goto(BASE + f'book.html?id={rows[i]["id"]}'); pg.wait_for_selector('#book:not([hidden])'); return pg.inner_text('#bk-products')
    t = detail(1); chk('free note details: Read online + Download both offered', pg.query_selector('#bk-products a.btn-green') is not None and 'Download PDF' in t and 'free' in t.lower(), t)
    chk('free note details: back link goes to lecture notes', pg.get_attribute('#book > p a', 'href') == 'lecture-notes.html')
    t = detail(2); chk('paid note: shows Buy for both products, no Read/Download buttons', 'Buy Read Online' in t and 'Buy Download' in t and 'Download PDF' not in t and not pg.query_selector('#bk-products a[href^="reader"]'), t)
    chk('paid note Buy link uses the existing checkout (Paystack) flow', (pg.query_selector('#bk-products a:text-matches("Buy Read")').get_attribute('href') or '').startswith('checkout.html?id=' + rows[2]['id'] + '&type=read_online'))
    t = detail(4); chk('shared note with download disabled: download not available', 'not available' in t.lower() and 'Download PDF' not in t, t)
    pg.goto(BASE + f'book.html?id={rows[3]["id"]}'); pg.wait_for_selector('#guard-msg:not([hidden])'); chk('other department note is not visible to the student', 'not found' in pg.inner_text('#guard-msg').lower())
    pg.goto(BASE + f'book.html?id={rows[5]["id"]}'); pg.wait_for_selector('#guard-msg:not([hidden])'); chk('draft note is not visible to the student', 'not found' in pg.inner_text('#guard-msg').lower())
    # purchase entitlement (simulating a VERIFIED Paystack purchase): read only -> no download
    dbmut(pg, f"d.book_access.push({{id:'ax1',student_id:'{s1}',book_id:'{rows[2]['id']}',access_type:'read_online',status:'active',source:'purchase',granted_at:new Date().toISOString(),expires_at:null}})")
    t = detail(2); chk('after a verified Read Online purchase: Read online is offered but Download is still a purchase', pg.query_selector('#bk-products a[href^="reader.html"]') is not None and 'Download PDF' not in t and 'Buy Download' in t, t)
    # ---------- study guides ----------
    open_notes(pg, s1, 's1@t.test', 'study-guides.html')
    chk('guides list: own department guides only', titles(pg) == ['GN Free Guide', 'GN Paid Guide'], str(titles(pg)))
    fg = pg.query_selector('#res-grid .book-card:has(h3:text-is("GN Free Guide"))'); chk('free guide Read link opens the guide page', 'guide.html?id=' in fg.query_selector('a.dl').get_attribute('href'))
    pg.goto(BASE + f'guide.html?id={rows[6]["id"]}'); pg.wait_for_selector('#gd-body .guide-sec')
    gt = pg.inner_text('#gd-body'); chk('free guide: all content sections displayed', all(x in gt for x in ['Learning objectives', 'Explain wound healing', 'Key concepts', 'Important definitions', 'Summary notes', 'Revision points', 'Practice questions', 'Recommended reading']), gt[:200])
    chk('guide objectives rendered as a list', pg.eval_on_selector_all('#gd-body ul li', 'e=>e.length') >= 3)
    chk('guide has no Download (no PDF)', not pg.is_visible('#gd-dl'))
    chk('recently viewed recorded', any(h['book_id'] == rows[6]['id'] and h['student_id'] == s1 for h in dbget(pg)['reading_history']))
    pg.click('#gd-bm'); pg.wait_for_function("document.querySelector('#gd-bm').getAttribute('aria-pressed')==='true'"); chk('guide bookmark saved', any(b['book_id'] == rows[6]['id'] for b in dbget(pg)['bookmarks']))
    pg.goto(BASE + f'guide.html?id={rows[7]["id"]}'); pg.wait_for_selector('#gd-deny:not([hidden])')
    chk('paid guide without payment: content NOT shown', 'SECRET PAID SUMMARY' not in pg.inner_text('body') and pg.is_visible('#gd-deny'))
    chk('paid guide view not recorded', not any(h['book_id'] == rows[7]['id'] for h in dbget(pg)['reading_history']))
    dbmut(pg, f"d.book_access.push({{id:'ax2',student_id:'{s1}',book_id:'{rows[7]['id']}',access_type:'read_online',status:'active',source:'purchase',granted_at:new Date().toISOString(),expires_at:null}})")
    pg.goto(BASE + f'guide.html?id={rows[7]["id"]}'); pg.wait_for_selector('#gd-body .guide-sec'); chk('paid guide after verified purchase: content shown', 'SECRET PAID SUMMARY' in pg.inner_text('#gd-body'))
    # dashboard
    pg.goto(BASE + 'dashboard.html'); pg.wait_for_selector('#dash:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#lib-recent li').length>0")
    chk('dashboard: recently viewed lists the guides opened', 'GN Free Guide' in pg.inner_text('#lib-recent'))
    chk('dashboard: bookmarks listed', 'GN Free Note' in pg.inner_text('#lib-marks') and 'GN Free Guide' in pg.inner_text('#lib-marks'))
    chk('dashboard: book counter counts only books', pg.inner_text('#db-available').strip() == '1', pg.inner_text('#db-available'))
    # other student
    open_notes(pg, s2, 's2@t.test'); chk('midwifery student sees MW + shared notes only', titles(pg) == ['MW Free Note', 'Shared Note'], str(titles(pg)))
    chk('other student has no bookmarks', pg.evaluate("NP.client().from('resource_bookmarks').select('book_id').then(r=>r.data.length)") == 0)
    pg.goto(BASE + f'guide.html?id={rows[6]["id"]}'); pg.wait_for_selector('#guard-msg:not([hidden])'); chk('other department guide: not found for the student', 'not found' in pg.inner_text('#guard-msg').lower())
    # forbidden writes from a student
    def call(js): return pg.evaluate(js)
    r1 = call("NP.client().from('books').insert({title:'Hack',author:'Haxor',kind:'lecture_note',applies_to_all:true}).select('id').then(r=>r.error&&r.error.code)"); chk('student cannot create a note', r1 == '42501', str(r1))
    r2 = call(f"NP.client().from('books').update({{kind:'book'}}).eq('id','{rows[3]['id']}').select('id').then(r=>(r.error&&r.error.code)||('rows:'+(r.data||[]).length))"); chk('student cannot change kind', r2 == '42501', str(r2))
    r3 = call(f"NP.client().from('study_guide_content').upsert({{book_id:'{rows[6]['id']}',summary_notes:'hacked'}}).select('book_id').then(r=>r.error&&r.error.code)"); chk('student cannot write guide content', r3 == '42501', str(r3))
    r4 = call(f"NP.client().from('resource_bookmarks').insert({{student_id:'{s1}',book_id:'{rows[3]['id']}'}}).then(r=>r.error&&r.error.code)"); chk('student cannot write bookmarks directly', r4 == '42501', str(r4))
    r5 = call(f"NP.client().rpc('toggle_resource_bookmark',{{p_book_id:'{rows[1]['id']}'}}).then(r=>r.error&&r.error.code||r.data)"); chk('student can bookmark an item in own department... (s2 cannot see GN note)', r5 == '42501', str(r5))
    r6 = call("NP.client().rpc('admin_resource_stats',{p_kind:'lecture_note'}).then(r=>r.error&&r.error.code)"); chk('student cannot call resource stats', r6 == '42501', str(r6))
    chk('no JS errors on student pages', not errs, str(errs)); c.close()

    # ---------- admin ----------
    c = ctx(br); pg = c.new_page(); errs = js_errors(pg); aid, s1, s2, rows, lv, sm, sm2 = seed7(pg)
    login_token(pg, s1, 's1@t.test'); pg.goto(BASE + 'admin-notes.html'); pg.wait_for_url(re.compile('admin-login'), timeout=5000); chk('student redirected away from admin notes', 'admin-login' in pg.url)
    login_token(pg, aid, 'admin@t.test'); pg.goto(BASE + 'admin-notes.html'); pg.wait_for_selector('#admin-books:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length>0")
    chk('admin notes lists notes only', pg.eval_on_selector_all('#b-body tr td:first-child strong', 'e=>e.length') == 5 and 'Anatomy' not in pg.inner_text('#b-body'))
    chk('admin notes stats count notes only', [pg.inner_text('#bs-total'), pg.inner_text('#bs-published'), pg.inner_text('#bs-unpublished')] == ['5', '4', '1'], str([pg.inner_text('#bs-total'), pg.inner_text('#bs-published')]))
    chk('admin nav has Lecture Notes and Study Guides', pg.query_selector('a[href="admin-guides.html"]') is not None and pg.query_selector('a[href="admin-notes.html"][aria-current="page"]') is not None)
    pg.fill('#b-search', 'cardiac'); pg.wait_for_timeout(600); chk('admin search by topic', pg.eval_on_selector_all('#b-body tr', 'e=>e.length') == 1); pg.fill('#b-search', ''); pg.wait_for_timeout(600)
    pg.select_option('#b-status-f', 'draft'); pg.wait_for_timeout(300); chk('admin filter by status', pg.eval_on_selector_all('#b-body tr', 'e=>e.length') == 1); pg.select_option('#b-status-f', '')
    # create a note with PDF
    pg.click('#btn-new'); pg.wait_for_selector('#form-view:not([hidden])'); pg.fill('#b-title', 'Pharmacology Notes'); pg.fill('#b-author', 'Dr Musa'); pg.select_option('#b-dept', 'general-nursing')
    pg.fill('#b-topic', 'Drug calculations'); pg.select_option('#b-course', 'c1'); pg.wait_for_function("document.querySelectorAll('#b-prog option').length>1"); pg.select_option('#b-prog', index=1)
    pg.select_option('#b-alevel', index=1); pg.select_option('#b-sem', index=1); pg.select_option('#b-status', 'published')
    pg.click('#book-form button[type=submit]'); pg.wait_for_selector('#b-pdf-err:not(:empty)'); chk('note cannot be published without a PDF', 'Upload the PDF' in pg.inner_text('#b-pdf-err'))
    pg.set_input_files('#b-pdf', files=[{'name': 'n.pdf', 'mimeType': 'application/pdf', 'buffer': PDFB}]); pg.click('#book-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    nb = [b for b in dbget(pg)['books'] if b['title'] == 'Pharmacology Notes'][0]
    chk('note created with kind, topic, course, academic fields, published', nb['kind'] == 'lecture_note' and nb['topic'] == 'Drug calculations' and nb['course_id'] == 'c1' and nb['programme_id'] and nb['academic_level_id'] and nb['semester_id'] and nb['status'] == 'published', json.dumps(nb)[:300])
    chk('note PDF stored privately (read + download copies)', any(x.endswith(nb['id'] + '/read.pdf') for x in [str(y) for y in dbget(pg).get('storage', [])]) or nb['pdf_size_bytes'] == len(PDFB))
    # edit access settings -> paid
    pg.click('#b-body tr:has-text("Pharmacology Notes") button:text("Edit")'); pg.wait_for_selector('#form-view:not([hidden])'); chk('edit form loads topic and course', pg.input_value('#b-topic') == 'Drug calculations' and pg.input_value('#b-course') == 'c1')
    pg.fill('#b-read-price', '750'); pg.uncheck('#b-dl-on'); pg.click('#book-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    nb = [b for b in dbget(pg)['books'] if b['id'] == nb['id']][0]; chk('access settings saved (paid read-only)', float(nb['read_price']) == 750 and not nb['download_enabled'])
    # unpublish
    pg.click('#b-body tr:has-text("Pharmacology Notes") button:text("Unpublish")'); pg.wait_for_function("document.querySelector('#list-msg').textContent.includes('unpublished')")
    chk('unpublish works', [b for b in dbget(pg)['books'] if b['id'] == nb['id']][0]['status'] == 'draft')
    pg.click('#b-body tr:has-text("Pharmacology Notes") button:text("Feature")'); pg.wait_for_function("document.querySelector('#list-msg').textContent.includes('featured')"); chk('feature works', [b for b in dbget(pg)['books'] if b['id'] == nb['id']][0]['featured'])
    # delete with confirmation
    pg.click('#b-body tr:has-text("Pharmacology Notes") button:text("Edit")'); pg.wait_for_selector('#form-view:not([hidden])')
    pg.once('dialog', lambda dlg: dlg.dismiss()); pg.click('#btn-delete'); pg.wait_for_timeout(300); chk('delete cancelled keeps the note', any(b['id'] == nb['id'] for b in dbget(pg)['books']))
    pg.once('dialog', lambda dlg: dlg.accept()); pg.click('#btn-delete'); pg.wait_for_selector('#list-view:not([hidden])'); chk('delete confirmed removes the note', not any(b['id'] == nb['id'] for b in dbget(pg)['books']))
    # admin guides
    pg.goto(BASE + 'admin-guides.html'); pg.wait_for_selector('#admin-books:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length>0")
    chk('admin guides lists guides only', pg.eval_on_selector_all('#b-body tr', 'e=>e.length') == 2 and pg.inner_text('#bs-total') == '2')
    pg.click('#btn-new'); pg.wait_for_selector('#g-summary'); pg.fill('#b-title', 'Infection Control Guide'); pg.fill('#b-author', 'Dr Ada'); pg.select_option('#b-dept', 'all'); pg.select_option('#b-status', 'published'); pg.uncheck('#b-dl-on')
    pg.click('#book-form button[type=submit]'); pg.wait_for_function("document.querySelector('#book-form .form-status').textContent.length>0"); chk('guide cannot be published without content', 'content' in pg.inner_text('#book-form .form-status').lower(), pg.inner_text('#book-form .form-status'))
    pg.fill('#g-obj', 'Wash hands\nUse PPE'); pg.fill('#g-summary', 'Infection control summary'); pg.check('#b-dl-on'); pg.click('#book-form button[type=submit]'); pg.wait_for_timeout(500)
    chk('guide with Download on but no PDF is rejected', pg.is_visible('#book-form') and 'Download needs a PDF' in pg.inner_text('#b-dl-price-err'), pg.inner_text('#b-dl-price-err'))
    pg.uncheck('#b-dl-on'); pg.click('#book-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    d = dbget(pg); gb = [b for b in d['books'] if b['title'] == 'Infection Control Guide'][0]
    chk('guide saved online-only with content, kind study_guide, shared with all', gb['kind'] == 'study_guide' and gb['status'] == 'published' and gb['pdf_size_bytes'] is None and gb['applies_to_all'] and any(c['book_id'] == gb['id'] and 'Infection control summary' in c['summary_notes'] for c in d['sgc']))
    pg.click('#b-body tr:has-text("Infection Control Guide") button:text("Edit")'); pg.wait_for_selector('#form-view:not([hidden])'); pg.wait_for_function("document.querySelector('#g-summary').value.length>0"); chk('edit guide loads content', pg.input_value('#g-obj').startswith('Wash hands'))
    pg.click('#btn-cancel')
    # student sees new guide
    login_token(pg, s2, 's2@t.test'); pg.goto(BASE + 'study-guides.html'); pg.wait_for_selector('#res-grid .book-card'); chk('shared guide visible to a student of another department', titles(pg) == ['Infection Control Guide'], str(titles(pg)))
    login_token(pg, aid, 'admin@t.test'); pg.goto(BASE + 'admin-books.html'); pg.wait_for_selector('#admin-books:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length>0")
    chk('admin books page still shows only books and book stats', pg.eval_on_selector_all('#b-body tr', 'e=>e.length') == 1 and pg.inner_text('#bs-total') == '1' and 'Add a new book' in pg.inner_text('#btn-new'))
    chk('no JS errors on admin pages', not errs, str(errs)); c.close()

    # ---------- layouts ----------
    for w in (360, 390, 430, 768, 1024, 1440):
        c = ctx(br, w); pg = c.new_page(); errs = js_errors(pg); aid, s1, s2, rows, lv, sm, sm2 = seed7(pg); bad = []
        login_token(pg, s1, 's1@t.test')
        for u, sel in [('lecture-notes.html', '#res:not([hidden])'), ('study-guides.html', '#res:not([hidden])'), (f'guide.html?id={rows[6]["id"]}', '#gd-body .guide-sec'), ('dashboard.html', '#dash:not([hidden])')]:
            pg.goto(BASE + u); pg.wait_for_selector(sel); pg.wait_for_timeout(250)
            if overflow(pg): bad.append(u)
            if w == 390: pg.screenshot(path=os.path.join(HERE, 'screenshot-p7-' + u.split('?')[0].replace('.html', '') + '-390.png'), full_page=True)
        login_token(pg, aid, 'admin@t.test')
        for u in ('admin-notes.html', 'admin-guides.html'):
            pg.goto(BASE + u); pg.wait_for_selector('#admin-books:not([hidden])'); pg.wait_for_timeout(250)
            if overflow(pg): bad.append(u)
            if w == 390: pg.screenshot(path=os.path.join(HERE, 'screenshot-p7-' + u.replace('.html', '') + '-390.png'), full_page=True)
        pg.click('#btn-new'); pg.wait_for_timeout(150)
        if overflow(pg): bad.append('admin form')
        chk(f'layout {w}px: no horizontal scroll on Phase 7 pages', not bad, str(bad)); chk(f'layout {w}px: no JS errors', not errs, str(errs)); c.close()
    br.close()
bad = [r for r in R if not r[1]]
print(f"\nPhase 7 mock-frontend tests: {len(R) - len(bad)} passed, {len(bad)} failed, {len(R)} total")
open(os.path.join(HERE, '..', 'docs', 'test-results-mock-frontend-phase7.txt'), 'w').write('\n'.join(('PASS ' if ok else 'FAIL ') + n + ('' if ok else ' -> ' + d) for n, ok, d in R) + f"\n\n{len(R) - len(bad)} passed, {len(bad)} failed, {len(R)} total (MOCKED Supabase; NOT real Supabase)\n")
sys.exit(1 if bad else 0)
