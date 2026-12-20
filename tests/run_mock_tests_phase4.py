"""
NursePoint Academy - Phase 4 FRONTEND tests (books, bookstore, reader, access) using a MOCKED Supabase (tests/mock-supabase.js).
These test the website's behaviour (forms, lists, search, filters, guards, messages, layout). They do NOT test real Supabase.
Database/RLS rules are tested separately on real PostgreSQL: supabase/tests/run_local_db_tests.sh (not Supabase either).
Run:  python3 tests/run_mock_tests_phase4.py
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


PDFBYTES = b'%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n'
PDF = {'name': 'book.pdf', 'mimeType': 'application/pdf', 'buffer': PDFBYTES}
PDFJS_STUB = """window.pdfjsLib={GlobalWorkerOptions:{},getDocument:function(o){window.__pdfUrl=o.url;return{promise:Promise.resolve({numPages:12,getPage:function(n){return Promise.resolve({getViewport:function(a){return{width:600*a.scale,height:800*a.scale}},render:function(a){window.__rendered=n;var x=a.canvasContext;x.fillStyle='#0a2a5e';x.font='28px sans-serif';x.fillText('Page '+n,30,50);return{promise:Promise.resolve()}}})}})}}};"""
def bid(n): return f'30000000-0000-4000-8000-{n:012d}'
def seed_book(pg, n, title, author='Dr A. Author', dept='d1', allx=False, status='published', re_=True, rp=0, de=True, dp=0, subject='', featured=False, pdf=True, toc='', desc=None, year=None, isbn=None):
    dbmut(pg, f"""d.books=d.books||[];d.storage=d.storage||[];d.books.push({{id:{json.dumps(bid(n))},title:{json.dumps(title)},author:{json.dumps(author)},description:{json.dumps(desc if desc is not None else 'About ' + title)},table_of_contents:{json.dumps(toc)},department_id:{'null' if allx else json.dumps(dept)},applies_to_all:{str(allx).lower()},subject:{json.dumps(subject)},publication_year:{json.dumps(year)},isbn:{json.dumps(isbn)},read_enabled:{str(re_).lower()},read_price:{rp},download_enabled:{str(de).lower()},download_price:{dp},cover_image_path:null,pdf_size_bytes:{1000 if pdf else 'null'},status:{json.dumps(status)},featured:{str(featured).lower()},published_at:new Date().toISOString(),created_at:new Date().toISOString(),updated_at:new Date().toISOString()}});
    if({str(pdf).lower()}){{d.storage.push('book-files:{bid(n)}/read.pdf');d.storage.push('book-files:{bid(n)}/download.pdf');}}""")
def grant(pg, n, student, typ, status='active', expires=None):
    dbmut(pg, f"""d.book_access=d.book_access||[];d.book_access.push({{id:'ga'+(++d.n),student_id:{json.dumps(student)},book_id:{json.dumps(bid(n))},access_type:{json.dumps(typ)},status:{json.dumps(status)},source:'admin_grant',granted_at:new Date().toISOString(),expires_at:{json.dumps(expires)}}});""")
def purchase(pg, n, student, typ, amount, ref):
    dbmut(pg, f"""d.book_purchases=d.book_purchases||[];d.book_purchases.push({{id:'bp'+(++d.n),student_id:{json.dumps(student)},book_id:{json.dumps(bid(n))},purchase_type:{json.dumps(typ)},amount:{amount},currency:'NGN',payment_status:'successful',verification_status:'verified',price_amount:{amount},fee_amount:0,access_status:'granted',transaction_reference:{json.dumps(ref)},purchased_at:new Date().toISOString()}});""")
def setup(br, w=1024, reader=False):
    c = ctx(br, w, touch=False); pg = c.new_page(); errs = js_errors(pg); pg.on('dialog', lambda d: d.accept())
    if reader: c.route(re.compile(r'https://cdn\.jsdelivr\.net/npm/pdfjs-dist.*'), lambda r: r.fulfill(status=200, content_type='application/javascript', body=PDFJS_STUB))
    c.add_init_script("document.addEventListener('click',function(e){var a=e.target.closest&&e.target.closest('a[download]');if(a){e.preventDefault();window.__dl=a.getAttribute('href');}},true);")
    ensure_db(pg); return c, pg, errs
def seed_world(pg):
    add_user(pg, 'admin@example.com', 'AdminPass1', admin=True, name='Admin One', uid='adm1')
    add_user(pg, 'gn@example.com', 'Passw0rdX', dept='d1', name='Gn Student', uid='stu1')
    add_user(pg, 'mw@example.com', 'Passw0rdX', dept='d3', name='Mw Student', uid='stu2')
    add_user(pg, 'cn@example.com', 'Passw0rdX', dept='d2', name='Cn Student', uid='stu3')
def row_of(pg, text): return pg.evaluate("(t)=>{const r=[...document.querySelectorAll('#b-body tr')].find(x=>x.innerText.includes(t));return r?r.innerText.replace(/\\s+/g,' ').trim():''}", text)
def sget(pg, sel, t=4000): pg.wait_for_selector(sel, timeout=t); return pg.inner_text(sel)
def toast(pg, sel): pg.wait_for_function("(s)=>{const e=document.querySelector(s);return e&&e.textContent.trim().length>0}", arg=sel, timeout=5000); return pg.inner_text(sel)

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])

    # ======================= ADMIN: BOOK MANAGEMENT =======================
    c, pg, errs = setup(br); seed_world(pg)
    chk('admin books: anonymous visitor is sent to the admin login', (pg.goto(BASE + 'admin-books.html') or True) and (pg.wait_for_url('**/admin-login.html', timeout=5000) or True))
    login_token(pg, 'stu1', 'gn@example.com'); pg.goto(BASE + 'admin-books.html'); pg.wait_for_url('**/admin-login.html', timeout=5000)
    chk('admin books: a student is refused and signed out', 'admin-login.html' in pg.url and pg.evaluate("localStorage.getItem('sb-mock-auth-token')") is None)
    login_token(pg, 'adm1', 'admin@example.com'); pg.goto(BASE + 'admin-books.html'); pg.wait_for_selector('#admin-books:not([hidden])')
    chk('admin books: department choices are the three departments plus ALL departments', sorted(pg.evaluate("[...document.querySelectorAll('#b-dept option')].map(o=>o.value).filter(Boolean)")) == sorted(['all', 'community-nursing', 'general-nursing', 'midwifery']))
    chk('admin books: empty database shows zero statistics and an empty-state message', pg.inner_text('#bs-total') == '0' and pg.is_visible('#b-empty'))
    def fill_book(title, author, dept, rp='0', dp='0', ron=True, don=True, st='draft', desc='A short description.', toc='Chapter 1\nChapter 2', subject='Anatomy', year='2021', isbn='978-1-234-56789-7', featured=False, pdf=PDF, cover=TINY):
        pg.click('#btn-new'); pg.fill('#b-title', title); pg.fill('#b-author', author); pg.select_option('#b-dept', dept); pg.fill('#b-subject', subject); pg.fill('#b-year', year); pg.fill('#b-isbn', isbn)
        pg.fill('#b-desc', desc); pg.fill('#b-toc', toc); pg.set_checked('#b-read-on', ron); pg.set_checked('#b-dl-on', don)
        if ron: pg.fill('#b-read-price', rp)
        if don: pg.fill('#b-dl-price', dp)
        pg.select_option('#b-status', st); pg.set_checked('#b-featured', featured)
        if pdf: pg.set_input_files('#b-pdf', pdf)
        if cover: pg.set_input_files('#b-cover', cover)
        pg.click('#book-form button[type=submit]')
    fill_book('Anatomy and Physiology', 'Dr Ada Obi', 'general-nursing', rp='500', dp='1,000', st='published', featured=True)
    pg.wait_for_selector('#list-view:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length===1")
    d = dbget(pg); b1 = d['books'][0]
    chk('admin: adds a book with all fields (department, subject, year, ISBN normalised, table of contents, creator)', b1['title'] == 'Anatomy and Physiology' and b1['author'] == 'Dr Ada Obi' and b1['department_id'] == 'd1' and b1['subject'] == 'Anatomy' and b1['publication_year'] == 2021 and b1['isbn'] == '9781234567897' and b1['table_of_contents'] == 'Chapter 1\nChapter 2' and b1['created_by'] == 'adm1', str(b1))
    chk('admin: READ ONLINE and DOWNLOAD prices are saved independently (500 and 1000)', b1['read_price'] == 500 and b1['download_price'] == 1000 and b1['read_enabled'] and b1['download_enabled'], str((b1['read_price'], b1['download_price'])))
    chk('admin: PDF upload stores a private reading copy and a separate download copy', f"book-files:{b1['id']}/read.pdf" in d['storage'] and f"book-files:{b1['id']}/download.pdf" in d['storage'] and b1['pdf_size_bytes'] == len(PDFBYTES), str(d['storage']))
    chk('admin: cover upload stored in the public cover bucket and path saved', b1['cover_image_path'] and f"book-covers:{b1['cover_image_path']}" in d['storage'], str(b1['cover_image_path']))
    chk('admin: published with a PDF, published date set, featured', b1['status'] == 'published' and b1['published_at'] and b1['featured'] and b1['pdf_updated_at'])
    chk('admin: statistics are real (1 total, 1 published, 1 featured)', pg.inner_text('#bs-total') == '1' and pg.inner_text('#bs-published') == '1' and pg.inner_text('#bs-featured') == '1')
    row = rows_text(pg, '#b-body tr')[0]
    chk('admin: list shows both prices (Read online 500 / Download 1,000)', '₦500' in row and '₦1,000' in row, row)
    # equal prices and free
    fill_book('Maternal Health', 'Dr Bola Ade', 'midwifery', rp='700', dp='700', st='draft', isbn='', featured=False)
    pg.wait_for_function("document.querySelectorAll('#b-body tr').length===2")
    b2 = [x for x in dbget(pg)['books'] if x['title'] == 'Maternal Health'][0]
    chk('admin: equal prices (700 / 700) are stored as two separate values; new book is a draft; no ISBN stored', b2['read_price'] == 700 and b2['download_price'] == 700 and b2['status'] == 'draft' and b2['isbn'] is None and b2['department_id'] == 'd3')
    fill_book('Public Health Basics', 'Dr Chi Eze', 'all', rp='0', dp='300', st='published', isbn='', subject='Public health')
    pg.wait_for_function("document.querySelectorAll('#b-body tr').length===3")
    b3 = [x for x in dbget(pg)['books'] if x['title'] == 'Public Health Basics'][0]
    chk('admin: ALL DEPARTMENTS book has no single department; free Read Online with paid Download', b3['applies_to_all'] and b3['department_id'] is None and b3['read_price'] == 0 and b3['download_price'] == 300)
    chk('admin: list shows "Free" for the free product and the price for the paid one', all(x in row_of(pg, 'Public Health Basics') for x in ['Free', '₦300']))
    fill_book('Read Only Notes', 'Dr D. Uche', 'general-nursing', rp='250', don=False, st='published', isbn='', subject='Notes')
    pg.wait_for_function("document.querySelectorAll('#b-body tr').length===4")
    b4 = [x for x in dbget(pg)['books'] if x['title'] == 'Read Only Notes'][0]
    chk('admin: Read Online only - Download is stored as not offered', b4['read_enabled'] and not b4['download_enabled'] and 'Not available' in row_of(pg, 'Read Only Notes'))
    fill_book('Download Only Guide', 'Dr E. Kalu', 'community-nursing', dp='400', ron=False, st='published', isbn='', subject='Guides')
    pg.wait_for_function("document.querySelectorAll('#b-body tr').length===5")
    b5 = [x for x in dbget(pg)['books'] if x['title'] == 'Download Only Guide'][0]
    chk('admin: Download only - Read Online is stored as not offered', b5['download_enabled'] and not b5['read_enabled'] and b5['download_price'] == 400)
    # validation
    pg.click('#btn-new'); pg.fill('#b-title', 'X'); pg.click('#book-form button[type=submit]')
    chk('admin: missing author/department is blocked by form validation', len(dbget(pg)['books']) == 5)
    pg.fill('#b-title', 'Valid Title'); pg.fill('#b-author', 'Valid Author'); pg.select_option('#b-dept', 'midwifery'); pg.fill('#b-isbn', '12345'); pg.click('#book-form button[type=submit]')
    chk('admin: invalid ISBN is refused', 'ISBN' in pg.inner_text('#b-isbn-err') and len(dbget(pg)['books']) == 5)
    pg.fill('#b-isbn', ''); pg.fill('#b-read-price', 'abc'); pg.click('#book-form button[type=submit]')
    chk('admin: invalid price is refused', 'price' in pg.inner_text('#b-read-price-err').lower() and len(dbget(pg)['books']) == 5)
    pg.fill('#b-read-price', '-5'); pg.click('#book-form button[type=submit]'); chk('admin: negative price is refused', 'price' in pg.inner_text('#b-read-price-err').lower() and len(dbget(pg)['books']) == 5)
    pg.fill('#b-read-price', '0'); pg.fill('#b-year', '1800'); pg.click('#book-form button[type=submit]'); chk('admin: invalid year is refused', 'year' in pg.inner_text('#b-year-err').lower() and len(dbget(pg)['books']) == 5)
    pg.fill('#b-year', ''); pg.set_input_files('#b-pdf', {'name': 'notes.txt', 'mimeType': 'text/plain', 'buffer': b'hello'}); chk('admin: a non-PDF file is refused', 'PDF' in pg.inner_text('#b-pdf-err'))
    pg.set_input_files('#b-pdf', {'name': 'huge.pdf', 'mimeType': 'application/pdf', 'buffer': b'%PDF-' + b'0' * (26 * 1024 * 1024)}); chk('admin: a PDF larger than 25 MB is refused', '25 MB' in pg.inner_text('#b-pdf-err'))
    pg.set_input_files('#b-pdf', {'name': 'fake.pdf', 'mimeType': 'application/pdf', 'buffer': b'not really a pdf'}); pg.select_option('#b-status', 'draft'); pg.click('#book-form button[type=submit]')
    pg.wait_for_function("!document.querySelector('#book-form .form-status').textContent.startsWith('Saving')"); s = toast(pg, '#book-form .form-status'); chk('admin: a fake PDF (wrong file signature) is rejected and no half-created book remains', 'not a PDF' in s and len(dbget(pg)['books']) == 5, s)
    pg.set_input_files('#b-pdf', []); pg.select_option('#b-status', 'published'); pg.click('#book-form button[type=submit]')
    chk('admin: cannot publish a book without a PDF', 'Upload the PDF' in pg.inner_text('#b-pdf-err') and len(dbget(pg)['books']) == 5)
    pg.select_option('#b-status', 'draft'); pg.fill('#b-isbn', '978-1-234-56789-7'); pg.click('#book-form button[type=submit]')
    s = toast(pg, '#book-form .form-status'); chk('admin: duplicate ISBN is refused with a clear message', 'ISBN is already used' in s and len(dbget(pg)['books']) == 5, s)
    pg.click('#btn-cancel')
    # edit
    pg.click('#b-body tr:has-text("Maternal Health") >> button:has-text("Edit")'); pg.wait_for_selector('#form-view:not([hidden])')
    chk('admin: edit form is filled with the saved values and shows the PDF status', pg.input_value('#b-title') == 'Maternal Health' and pg.input_value('#b-read-price') == '700' and pg.input_value('#b-dept') == 'midwifery' and 'A PDF is uploaded' in pg.inner_text('#pdf-current'))
    pg.fill('#b-title', 'Maternal Health Care'); pg.fill('#b-read-price', '900'); pg.click('#book-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    b2 = [x for x in dbget(pg)['books'] if x['id'] == b2['id']][0]
    chk('admin: editing changes Read Online price only; Download price is unchanged', b2['title'] == 'Maternal Health Care' and b2['read_price'] == 900 and b2['download_price'] == 700)
    # replace pdf + cover
    pg.click('#b-body tr:has-text("Maternal Health Care") >> button:has-text("Edit")'); pg.wait_for_selector('#form-view:not([hidden])')
    pdf2 = {'name': 'new.pdf', 'mimeType': 'application/pdf', 'buffer': PDFBYTES + b'x' * 500}; pg.set_input_files('#b-pdf', pdf2); pg.set_input_files('#b-cover', TINY); pg.click('#book-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    d = dbget(pg); b2n = [x for x in d['books'] if x['id'] == b2['id']][0]
    chk('admin: replaces the PDF (new size, both private copies present) and adds a cover', b2n['pdf_size_bytes'] == len(PDFBYTES) + 500 and f"book-files:{b2['id']}/read.pdf" in d['storage'] and f"book-files:{b2['id']}/download.pdf" in d['storage'] and b2n['cover_image_path'])
    old_cover = b2n['cover_image_path']
    pg.click('#b-body tr:has-text("Maternal Health Care") >> button:has-text("Edit")'); pg.wait_for_selector('#form-view:not([hidden])'); pg.set_input_files('#b-cover', TINY); pg.click('#book-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    d = dbget(pg); b2n = [x for x in d['books'] if x['id'] == b2['id']][0]
    chk('admin: replacing a cover removes the old picture from storage', b2n['cover_image_path'] != old_cover and f'book-covers:{old_cover}' not in d['storage'] and f"book-covers:{b2n['cover_image_path']}" in d['storage'])
    pg.click('#b-body tr:has-text("Maternal Health Care") >> button:has-text("Edit")'); pg.wait_for_selector('#form-view:not([hidden])'); pg.check('#b-cover-remove'); pg.click('#book-form button[type=submit]'); pg.wait_for_selector('#list-view:not([hidden])')
    d = dbget(pg); b2n = [x for x in d['books'] if x['id'] == b2['id']][0]
    chk('admin: removing a cover clears the path and deletes the file', b2n['cover_image_path'] is None and not [k for k in d['storage'] if k.startswith('book-covers:') and k == f'book-covers:{old_cover}'])
    # publish / unpublish / feature from list
    pg.click('#b-body tr:has-text("Maternal Health Care") >> button:has-text("Publish")'); pg.wait_for_function("document.querySelector('#b-body tr:nth-child(1)')&&[...document.querySelectorAll('#b-body tr')].some(r=>r.innerText.includes('Maternal Health Care')&&r.innerText.includes('Published')&&!r.innerText.includes('Unpublished'))")
    chk('admin: publishes a book from the list', [x for x in dbget(pg)['books'] if x['id'] == b2['id']][0]['status'] == 'published' and pg.inner_text('#bs-published') == '5', pg.inner_text('#bs-published'))
    pg.click('#b-body tr:has-text("Maternal Health Care") >> button:has-text("Unpublish")'); pg.wait_for_function("[...document.querySelectorAll('#b-body tr')].some(r=>r.innerText.includes('Maternal Health Care')&&r.innerText.includes('Unpublished (draft)'))")
    chk('admin: unpublishes a book from the list', [x for x in dbget(pg)['books'] if x['id'] == b2['id']][0]['status'] == 'draft')
    pg.click('#b-body tr:has-text("Maternal Health Care") >> button:has-text("Feature")'); pg.wait_for_function("[...document.querySelectorAll('#b-body tr')].some(r=>r.innerText.includes('Maternal Health Care')&&r.innerText.includes('Featured'))")
    chk('admin: marks a book as featured', [x for x in dbget(pg)['books'] if x['id'] == b2['id']][0]['featured'] and pg.inner_text('#bs-featured') == '2')
    dbmut(pg, "d.books.push({kind:'book',id:'30000000-0000-4000-8000-0000000000aa',title:'Nopdf Draft',author:'Dr N. Pdf',description:'',table_of_contents:'',department_id:'d1',applies_to_all:false,subject:'',publication_year:null,isbn:null,read_enabled:true,read_price:0,download_enabled:true,download_price:0,cover_image_path:null,pdf_size_bytes:null,status:'draft',featured:false,published_at:null,created_at:new Date().toISOString(),updated_at:new Date().toISOString()})")
    pg.reload(); pg.wait_for_selector('#admin-books:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length===6")
    pg.click('#b-body tr:has-text("Nopdf Draft") >> button:has-text("Publish")'); s = toast(pg, '#list-msg')
    chk('admin: publishing a book that has no PDF is refused by the database with a clear message', 'needs an uploaded PDF' in s and [x for x in dbget(pg)['books'] if x['title'] == 'Nopdf Draft'][0]['status'] == 'draft', s)
    # search + filters
    pg.fill('#b-search', 'maternal'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length===1&&document.querySelector('#b-body').innerText.includes('Maternal')"); chk('admin: search by title', 'Maternal' in rows_text(pg, '#b-body tr')[0])
    pg.fill('#b-search', 'dr chi'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length===1&&document.querySelector('#b-body').innerText.includes('Public Health')"); chk('admin: search by author', 'Public Health Basics' in rows_text(pg, '#b-body tr')[0])
    pg.fill('#b-search', ''); pg.wait_for_function("document.querySelectorAll('#b-body tr').length===6")
    pg.select_option('#b-dept-f', 'd1'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length===3&&!document.querySelector('#b-body').innerText.includes('Public Health')"); chk('admin: filter by department (General Nursing)', len(rows_text(pg, '#b-body tr')) == 3)
    pg.select_option('#b-dept-f', 'all'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length===1&&document.querySelector('#b-body').innerText.includes('Public Health')"); chk('admin: filter "for all departments"', 'Public Health Basics' in rows_text(pg, '#b-body tr')[0])
    pg.select_option('#b-dept-f', ''); pg.select_option('#b-status-f', 'draft'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length===2&&![...document.querySelectorAll('#b-body tr')].some(r=>r.innerText.includes('Published'))"); chk('admin: filter by publication status (draft)', all('Unpublished' in r for r in rows_text(pg, '#b-body tr')))
    pg.select_option('#b-status-f', 'published'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length===4&&![...document.querySelectorAll('#b-body tr')].some(r=>r.innerText.includes('Unpublished'))"); chk('admin: filter by publication status (published)', all('Published' in r for r in rows_text(pg, '#b-body tr')))
    pg.select_option('#b-status-f', '')
    # manual access panel
    pg.click('#b-body tr:has-text("Anatomy") >> button:has-text("Edit")'); pg.wait_for_selector('#access-panel:not([hidden])')
    pg.fill('#ac-email', 'nobody@example.com'); pg.click('#ac-grant'); s = toast(pg, '#ac-status'); chk('admin: granting access to an unknown email is refused', 'No student' in s, s)
    pg.fill('#ac-email', 'gn@example.com'); pg.select_option('#ac-type', 'download'); pg.click('#ac-grant'); pg.wait_for_function("document.querySelectorAll('#ac-body li').length===1")
    acc = dbget(pg)['book_access']; chk('admin: grants DOWNLOAD only (no Read Online row is created)', len(acc) == 1 and acc[0]['access_type'] == 'download' and acc[0]['student_id'] == 'stu1' and acc[0]['source'] == 'admin_grant')
    pg.click('#ac-body li >> button:has-text("Revoke")'); pg.wait_for_function("document.querySelector('#ac-body li').innerText.includes('revoked')"); chk('admin: revokes access', dbget(pg)['book_access'][0]['status'] == 'revoked')
    pg.click('#btn-cancel')
    # delete
    pg.click('#b-body tr:has-text("Download Only Guide") >> button:has-text("Edit")'); pg.wait_for_selector('#form-view:not([hidden])'); pg.click('#btn-delete'); pg.wait_for_selector('#list-view:not([hidden])')
    d = dbget(pg); chk('admin: deletes a book and removes its private files', not [x for x in d['books'] if x['id'] == b5['id']] and not [k for k in d['storage'] if b5['id'] in k])
    pg.click('#b-body tr:has-text("Anatomy") >> button:has-text("Edit")'); pg.wait_for_selector('#form-view:not([hidden])'); pg.click('#btn-delete'); s = toast(pg, '#book-form .form-status')
    chk('admin: a book that has access records cannot be deleted (unpublish instead)', 'Unpublish it instead' in s and [x for x in dbget(pg)['books'] if x['id'] == b1['id']], s)
    chk('admin books: no JavaScript errors', not errs, str(errs[:2])); c.close()

    # ======================= STUDENT: BOOKSTORE =======================
    c, pg, errs = setup(br); seed_world(pg)
    seed_book(pg, 1, 'GN Anatomy', 'Dr Ada Obi', dept='d1', rp=500, dp=1000, subject='Anatomy', toc='Chapter 1: Cells\nChapter 2: Tissues', year=2021, isbn='9781234567897', featured=True)
    seed_book(pg, 2, 'All Dept Ethics', 'Dr Chi Eze', allx=True, rp=0, dp=300, subject='Ethics')
    seed_book(pg, 3, 'MW Antenatal', 'Dr Bola Ade', dept='d3', rp=700, dp=700, subject='Midwifery')
    seed_book(pg, 4, 'GN Draft Book', dept='d1', status='draft', rp=100, dp=100)
    seed_book(pg, 5, 'GN Read Only', 'Dr D. Uche', dept='d1', rp=250, de=False, subject='Anatomy')
    seed_book(pg, 6, 'GN Download Only', 'Dr E. Kalu', dept='d1', re_=False, dp=400, subject='Guides')
    seed_book(pg, 7, 'GN Fully Free', 'Dr F. Free', dept='d1', rp=0, dp=0, subject='Guides')
    chk('bookstore: logged-out visitor is sent to login', (pg.goto(BASE + 'books.html') or True) and (pg.wait_for_url('**/login.html?next=books.html', timeout=5000) or True))
    login_token(pg, 'stu1', 'gn@example.com'); pg.goto(BASE + 'books.html'); pg.wait_for_selector('#store:not([hidden])'); pg.wait_for_selector('#book-grid .book-card')
    titles = lambda: sorted(h.replace('\n', ' ') for h in pg.evaluate("[...document.querySelectorAll('#book-grid .book-card h3')].map(e=>e.textContent)"))
    chk('bookstore: a General Nursing student sees own-department + ALL-departments published books only', titles() == sorted(['GN Anatomy', 'All Dept Ethics', 'GN Read Only', 'GN Download Only', 'GN Fully Free']), str(titles()))
    chk('bookstore: draft books and other departments\' books are not shown', 'GN Draft Book' not in titles() and 'MW Antenatal' not in titles())
    txt = pg.inner_text('#book-grid')
    chk('bookstore: cards show separate Read Online and Download prices (500 / 1,000), Free, and Not available', 'Read online: ₦500' in txt and 'Download: ₦1,000' in txt and 'Read online: Free' in txt and 'Download: Not available' in txt and 'Read online: Not available' in txt)
    chk('bookstore: no fake/sample books are shown', 'SAMPLE' not in pg.inner_text('body') and 'Author to be added' not in pg.inner_text('body'))
    pg.fill('#book-search', 'anatomy'); chk('bookstore: search by title', titles() == ['GN Anatomy'], str(titles()))
    pg.fill('#book-search', 'chi eze'); chk('bookstore: search by author', titles() == ['All Dept Ethics'], str(titles()))
    pg.fill('#book-search', 'zzzz'); chk('bookstore: empty result shows a message', pg.is_visible('#book-empty')); pg.fill('#book-search', '')
    pg.select_option('#book-subject', 'Guides'); chk('bookstore: filter by subject', titles() == ['GN Download Only', 'GN Fully Free'], str(titles())); pg.select_option('#book-subject', '')
    pg.select_option('#book-dept', 'midwifery'); chk('bookstore: department filter keeps ALL-department books and hides other departments', titles() == ['All Dept Ethics'], str(titles())); pg.select_option('#book-dept', 'all')
    acts = lambda t: pg.evaluate("(t)=>[...document.querySelectorAll('#book-grid .book-card')].filter(c=>c.querySelector('h3').textContent.includes(t))[0].querySelector('.book-actions').innerText.replace(/\\s+/g,' ')", t)
    chk('bookstore: card without access has only "View details"; free-read card also has "Read"', acts('GN Anatomy') == 'View details' and acts('All Dept Ethics') == 'View details Read', acts('GN Anatomy') + ' | ' + acts('All Dept Ethics'))
    # details
    pg.goto(BASE + 'book.html?id=' + bid(1)); pg.wait_for_selector('#book:not([hidden])'); dt = pg.inner_text('#book')
    chk('details: shows title, author, department, subject, year, ISBN, description and table of contents', all(x in dt for x in ['GN Anatomy', 'Dr Ada Obi', 'General Nursing', 'Anatomy', '2021', '9781234567897', 'About GN Anatomy', 'Chapter 2: Tissues']))
    chk('details: paid book without access shows prices, a clear message, and NO Read/Download buttons (a Buy link is shown instead)', '₦500' in dt and '₦1,000' in dt and 'Paystack' in dt and not pg.query_selector('#bk-products a[href^="reader.html"]') and not pg.query_selector('#bk-products button'))
    pg.goto(BASE + 'book.html?id=' + bid(2)); pg.wait_for_selector('#book:not([hidden])')
    chk('details: free Read Online shows Read button; paid Download (300) shows no download button', pg.query_selector('#bk-products a.btn') is not None and not pg.query_selector('#bk-products button') and 'Download' in pg.inner_text('#bk-products') and '₦300' in pg.inner_text('#bk-products'))
    pg.goto(BASE + 'book.html?id=' + bid(5)); pg.wait_for_selector('#book:not([hidden])'); chk('details: Download not offered shows "not available" and no download button', 'Download is not available' in pg.inner_text('#bk-products') and not pg.query_selector('#bk-products button'))
    pg.goto(BASE + 'book.html?id=' + bid(7)); pg.wait_for_selector('#book:not([hidden])'); chk('details: fully free book offers both Read and Download', pg.query_selector('#bk-products a.btn') is not None and pg.query_selector('#bk-products button') is not None)
    pg.click('#bk-products button'); pg.wait_for_function("document.querySelector('#bk-status').textContent.includes('starting')")
    sg = dbget(pg)['signed']; chk('download (free book): a 60-second signed link for download.pdf is requested, with a file name', sg[-1]['path'] == bid(7) + '/download.pdf' and sg[-1]['secs'] == 60 and sg[-1]['download'] == 'GN Fully Free.pdf', str(sg[-1]))
    pg.goto(BASE + 'book.html?id=' + bid(3)); pg.wait_for_selector('#guard-msg:not([hidden])'); chk('details: another department\'s book is not available to the student', 'not found or is not available' in pg.inner_text('#guard-msg'))
    pg.goto(BASE + 'book.html?id=' + bid(4)); pg.wait_for_selector('#guard-msg:not([hidden])'); chk('details: a draft book is not available to a student', 'not found or is not available' in pg.inner_text('#guard-msg'))
    pg.goto(BASE + 'book.html?id=not-a-uuid'); pg.wait_for_selector('#guard-msg:not([hidden])'); chk('details: invalid link is refused', 'not valid' in pg.inner_text('#guard-msg'))
    # entitlements
    grant(pg, 1, 'stu1', 'download'); grant(pg, 5, 'stu1', 'read_online'); grant(pg, 6, 'stu1', 'download', status='revoked')
    pg.goto(BASE + 'book.html?id=' + bid(1)); pg.wait_for_selector('#book:not([hidden])')
    chk('Download-only entitlement: Download button shown, Read button NOT shown (download does not include read)', pg.query_selector('#bk-products button') is not None and pg.query_selector('#bk-products a[href*="reader.html"]') is None)
    pg.click('#bk-products button'); pg.wait_for_function("document.querySelector('#bk-status').textContent.includes('starting')"); sg = dbget(pg)['signed']
    chk('Download entitlement: server issues a signed link for download.pdf only', sg[-1]['path'] == bid(1) + '/download.pdf')
    pg.goto(BASE + 'book.html?id=' + bid(5)); pg.wait_for_selector('#book:not([hidden])')
    chk('Read-only entitlement: Read button shown; no Download button', pg.query_selector('#bk-products a.btn') is not None and pg.query_selector('#bk-products button') is None)
    r = pg.evaluate("(id)=>NP.client().storage.from('book-files').createSignedUrl(id+'/download.pdf',60).then(r=>({d:r.data,e:r.error&&r.error.message}))", bid(5))
    chk('SECURITY: Read-only student cannot get a signed link for the Download file (even by calling storage directly)', r['d'] is None and r['e'], str(r))
    r = pg.evaluate("(id)=>NP.client().storage.from('book-files').createSignedUrl(id+'/read.pdf',60).then(r=>({d:r.data,e:r.error&&r.error.message}))", bid(5)); chk('Read-only student CAN get the reading copy', r['d'] and r['d']['signedUrl'])
    r = pg.evaluate("(id)=>NP.client().storage.from('book-files').createSignedUrl(id+'/read.pdf',60).then(r=>({d:r.data,e:r.error&&r.error.message}))", bid(1)); chk('SECURITY: Download-only student cannot get the reading copy of a paid book', r['d'] is None)
    r = pg.evaluate("(id)=>NP.client().storage.from('book-files').createSignedUrl(id+'/read.pdf',60).then(r=>({d:r.data,e:r.error&&r.error.message}))", bid(3)); chk('SECURITY: cannot get files of another department\'s book', r['d'] is None)
    r = pg.evaluate("(id)=>NP.client().storage.from('book-files').createSignedUrl(id+'/read.pdf',60).then(r=>({d:r.data,e:r.error&&r.error.message}))", bid(4)); chk('SECURITY: cannot get files of an unpublished book', r['d'] is None)
    r = pg.evaluate("(id)=>NP.client().storage.from('book-files').createSignedUrl(id+'/download.pdf',60).then(r=>({d:r.data,e:r.error&&r.error.message}))", bid(6)); chk('SECURITY: a revoked entitlement gives no file', r['d'] is None)
    r = pg.evaluate("(id)=>NP.client().storage.from('book-files').upload(id+'/read.pdf',new Blob(['%PDF-x'],{type:'application/pdf'}),{upsert:true}).then(r=>({d:r.data,e:r.error&&r.error.message}))", bid(7)); chk('SECURITY: a student cannot upload or replace PDFs', r['d'] is None and r['e'])
    # writes denied
    r = table(pg, 'books', 'update', {'read_price': 0}); chk('SECURITY: student cannot change a book price', (r['d'] in (None, []) ) and (r['e'] is not None or r['d'] == []), str(r))
    r = table(pg, 'books', 'insert', {'title': 'Hack Book', 'author': 'Hacker', 'applies_to_all': True}); chk('SECURITY: student cannot add a book', r['e'] is not None and r['e']['code'] == '42501', str(r))
    r = table(pg, 'book_purchases', 'insert', {'student_id': 'stu1', 'book_id': bid(1), 'purchase_type': 'download', 'amount': 0, 'payment_status': 'successful'}); chk('SECURITY: student cannot create a fake purchase record', r['e'] is not None and r['e']['code'] == '42501', str(r))
    r = table(pg, 'book_access', 'insert', {'student_id': 'stu1', 'book_id': bid(1), 'access_type': 'read_online', 'status': 'active'}); chk('SECURITY: student cannot create a fake access entitlement', r['e'] is not None and r['e']['code'] == '42501', str(r))
    r = table(pg, 'book_access', 'update', {'status': 'active'}); chk('SECURITY: student cannot re-activate a revoked entitlement', r['e'] is not None and r['e']['code'] == '42501', str(r))
    r = rpc(pg, 'admin_grant_book_access', {'p_book_id': bid(1), 'p_email': 'gn@example.com', 'p_type': 'read_online'}); chk('SECURITY: student cannot call the admin grant function', r['e'] and r['e']['code'] == '42501', str(r))
    r = rpc(pg, 'admin_book_stats', {}); chk('SECURITY: student cannot read admin book statistics', r['e'] and r['e']['code'] == '42501')
    chk('bookstore (student): no JavaScript errors', not errs, str(errs[:2])); c.close()

    # ======================= READER =======================
    c, pg, errs = setup(br, 390, reader=True); seed_world(pg)
    seed_book(pg, 1, 'GN Anatomy', dept='d1', rp=500, dp=1000); seed_book(pg, 2, 'All Dept Ethics', allx=True, rp=0, dp=300); seed_book(pg, 3, 'MW Antenatal', dept='d3', rp=700, dp=700)
    login_token(pg, 'stu1', 'gn@example.com')
    pg.goto(BASE + 'reader.html?id=' + bid(1)); pg.wait_for_selector('#reader:not([hidden])'); pg.wait_for_selector('#rd-deny:not([hidden])')
    chk('reader: paid book without Read Online access shows a clear message and no file is requested', 'do not have Read Online access' in pg.inner_text('#rd-deny') and not (dbget(pg).get('signed')), str(dbget(pg).get('signed')))
    grant(pg, 1, 'stu1', 'download'); pg.reload(); pg.wait_for_selector('#rd-deny:not([hidden])'); chk('reader: Download-only entitlement does NOT open the reader', pg.is_visible('#rd-deny') and not (dbget(pg).get('signed')))
    pg.goto(BASE + 'reader.html?id=' + bid(3)); pg.wait_for_selector('#guard-msg:not([hidden])'); chk('reader: another department\'s book is not available', 'not found or is not available' in pg.inner_text('#guard-msg'))
    pg.goto(BASE + 'reader.html?id=xyz'); pg.wait_for_selector('#guard-msg:not([hidden])'); chk('reader: invalid link is refused', 'not valid' in pg.inner_text('#guard-msg'))
    pg.goto(BASE + 'reader.html?id=' + bid(2)); pg.wait_for_function("document.querySelector('#rd-total').textContent.includes('12')")
    pg.wait_for_function("window.__rendered===1")
    chk('reader: shows the book title and author, and opens page 1 of 12', pg.inner_text('#rd-title') == 'All Dept Ethics' and 'by ' in pg.inner_text('#rd-author') and pg.input_value('#rd-page') == '1')
    sg = dbget(pg)['signed']; chk('reader: asks the server for a short-lived signed link to the READING copy only (read.pdf), never download.pdf', all(x['path'].endswith('/read.pdf') for x in sg) and sg[-1]['secs'] <= 300, str(sg))
    chk('reader: PDF is loaded from a signed link (no public storage URL)', '/object/sign/' in pg.evaluate('window.__pdfUrl') and '/object/public/' not in pg.evaluate('window.__pdfUrl'))
    pg.click('#rd-next'); pg.wait_for_function("window.__rendered===2"); chk('reader: next page', pg.input_value('#rd-page') == '2')
    pg.fill('#rd-page', '9'); pg.dispatch_event('#rd-page', 'change'); pg.wait_for_function("window.__rendered===9"); chk('reader: jump to a page number', pg.input_value('#rd-page') == '9')
    pg.click('#rd-prev'); pg.wait_for_function("window.__rendered===8"); chk('reader: previous page', pg.input_value('#rd-page') == '8')
    pg.fill('#rd-page', '99'); pg.dispatch_event('#rd-page', 'change'); pg.wait_for_function("window.__rendered===12"); chk('reader: page number is limited to the last page', pg.input_value('#rd-page') == '12' and pg.is_disabled('#rd-next'))
    w0 = pg.evaluate("document.querySelector('#rd-canvas').getBoundingClientRect().width"); pg.click('#rd-zoom-in'); pg.wait_for_timeout(400); w1 = pg.evaluate("document.querySelector('#rd-canvas').getBoundingClientRect().width")
    chk('reader: zoom in enlarges the page and shows the zoom level', w1 > w0 and '%' in pg.inner_text('#rd-zoom-label'), f'{w0} {w1}'); pg.click('#rd-zoom-out'); pg.click('#rd-zoom-out'); pg.wait_for_timeout(400)
    w2 = pg.evaluate("document.querySelector('#rd-canvas').getBoundingClientRect().width"); chk('reader: zoom out shrinks the page', w2 < w1); pg.click('#rd-fit'); pg.wait_for_timeout(300); chk('reader: fit-width button works', pg.inner_text('#rd-zoom-label') == 'Fit')
    pg.wait_for_timeout(1700); h = dbget(pg)['reading_history']; chk('reader: reading progress is saved on the server (page 12 of 12)', len(h) == 1 and h[0]['student_id'] == 'stu1' and h[0]['last_page'] == 12 and h[0]['page_count'] == 12, str(h))
    pg.reload(); pg.wait_for_function("window.__rendered===12 && document.querySelector('#rd-total').textContent.includes('12')"); chk('reader: re-opening the book resumes at the last page read', pg.input_value('#rd-page') == '12')
    chk('reader: "Back" links return to the book and to the books list', pg.get_attribute('#rd-back', 'href') == 'book.html?id=' + bid(2) and any(a == 'books.html' for a in pg.evaluate("[...document.querySelectorAll('.reader-bar a')].map(a=>a.getAttribute('href'))")))
    chk('reader: no horizontal scrolling on a 390px phone', pg.evaluate('document.documentElement.scrollWidth') <= 390)
    pg.screenshot(path=os.path.join(HERE, 'screenshot-reader-390.png'), full_page=False)
    chk('reader: no JavaScript errors', not errs, str(errs[:2])); c.close()

    # ======================= MY BOOKS, DASHBOARDS, HOME =======================
    c, pg, errs = setup(br); seed_world(pg)
    seed_book(pg, 1, 'GN Anatomy', dept='d1', rp=500, dp=1000, featured=True); seed_book(pg, 2, 'All Dept Ethics', allx=True, rp=0, dp=300, featured=True); seed_book(pg, 3, 'MW Antenatal', dept='d3', rp=700, dp=700, featured=True)
    grant(pg, 1, 'stu1', 'download'); grant(pg, 3, 'stu2', 'read_online'); purchase(pg, 1, 'stu1', 'download', 1000, 'REF-GN-1'); purchase(pg, 3, 'stu2', 'read_online', 700, 'REF-MW-9')
    dbmut(pg, f"d.reading_history=[{{id:'h1',student_id:'stu1',book_id:'{bid(1)}',last_page:5,page_count:40,last_read_at:new Date().toISOString()}}]")
    login_token(pg, 'stu1', 'gn@example.com'); pg.goto(BASE + 'my-books.html'); pg.wait_for_selector('#mybooks:not([hidden])'); pg.wait_for_selector('#mb-list .book-card')
    t = pg.inner_text('#mybooks')
    chk('My Books: lists the student\'s own entitlement (Download active) with reading progress', 'GN Anatomy' in t and 'Download:' in t and 'Active' in t and 'page 5 of 40' in t and 'MW Antenatal' not in t, t[:300])
    chk('My Books: purchase history shows own purchase with amount, payment and access status', 'REF-GN-1' in t and '1,000' in t and 'Successful' in t and 'Granted' in t)
    chk('SECURITY: My Books never shows another student\'s purchase or reference', 'REF-MW-9' not in t)
    r = pg.evaluate("NP.client().from('book_purchases').select('id,student_id')").__class__ if False else None
    rr = pg.evaluate("NP.client().from('book_purchases').select('id,student_id').then(r=>r.data)"); chk('SECURITY: database returns only this student\'s purchase rows', len(rr) == 1 and rr[0]['student_id'] == 'stu1')
    rr = pg.evaluate("NP.client().from('book_access').select('id,student_id').then(r=>r.data)"); chk('SECURITY: database returns only this student\'s access rows', all(x['student_id'] == 'stu1' for x in rr) and len(rr) == 1)
    rr = pg.evaluate("NP.client().from('reading_history').select('student_id').then(r=>r.data)"); chk('SECURITY: reading history is private to the student', all(x['student_id'] == 'stu1' for x in rr))
    login_token(pg, 'stu2', 'mw@example.com'); pg.goto(BASE + 'my-books.html'); pg.wait_for_selector('#mybooks:not([hidden])'); t2 = pg.inner_text('#mybooks'); chk('My Books: a different student sees only their own books and purchases', 'MW Antenatal' in t2 and 'Read Online' in t2 and 'REF-MW-9' in t2 and 'REF-GN-1' not in t2)
    login_token(pg, 'stu3', 'cn@example.com'); pg.goto(BASE + 'my-books.html'); pg.wait_for_selector('#mybooks:not([hidden])'); chk('My Books: empty states are shown for a student with no access or purchases', pg.is_visible('#mb-empty') and pg.is_visible('#ph-empty'))
    login_token(pg, 'stu1', 'gn@example.com'); pg.goto(BASE + 'dashboard.html'); pg.wait_for_selector('#dash:not([hidden])'); pg.wait_for_function("document.querySelector('#db-available').textContent!=='–'")
    chk('student dashboard: real book figures (2 available: own dept + all depts; 1 with access)', pg.inner_text('#db-available') == '2' and pg.inner_text('#db-access') == '1', pg.inner_text('#db-available') + '/' + pg.inner_text('#db-access'))
    login_token(pg, 'adm1', 'admin@example.com'); pg.goto(BASE + 'admin-dashboard.html'); pg.wait_for_selector('#admin:not([hidden])'); pg.wait_for_function("document.querySelector('#bk-total').textContent!=='–'")
    chk('admin dashboard: real book statistics (3 total, 3 published, 0 unpublished, 3 featured)', [pg.inner_text(x) for x in ['#bk-total', '#bk-published', '#bk-unpub', '#bk-featured']] == ['3', '3', '0', '3'])
    chk('admin dashboard: link to Book Management and the "not built" list no longer lists books', pg.query_selector('a[href="admin-books.html"]') is not None and 'Book management' not in pg.inner_text('.later'))
    # home featured
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + 'index.html'); pg.wait_for_selector('#featured-msg:not([hidden])')
    chk('home: logged-out visitors see a log-in prompt, not fake books', 'Log in or register' in pg.inner_text('#featured-msg') and pg.evaluate("document.querySelectorAll('#featured-books .book-card').length") == 0 and 'SAMPLE' not in pg.inner_text('body'))
    login_token(pg, 'stu1', 'gn@example.com'); pg.goto(BASE + 'index.html'); pg.wait_for_selector('#featured-books .book-card')
    ft = sorted(pg.evaluate("[...document.querySelectorAll('#featured-books .book-card h3')].map(e=>e.textContent)")); chk('home: logged-in student sees featured books they may access (own department + all)', ft == ['All Dept Ethics', 'GN Anatomy'], str(ft))
    chk('home: no JavaScript errors', not errs, str(errs[:2])); c.close()

    # ======================= LOGIN RETURNS TO BOOKS =======================
    c, pg, errs = setup(br); seed_world(pg)
    pg.goto(BASE + 'books.html'); pg.wait_for_url('**/login.html?next=books.html', timeout=5000); pg.fill('#l-email', 'gn@example.com'); pg.fill('#l-pw', 'Passw0rdX'); submit(pg); pg.wait_for_url('**/books.html', timeout=5000)
    chk('login: after logging in from the Books page the student returns to Books', pg.url.endswith('books.html')); c.close()

    # ======================= LAYOUT / RESPONSIVE =======================
    over = []
    for w in (360, 390, 430, 768, 1024, 1440):
        c, pg, errs = setup(br, w, reader=True); seed_world(pg)
        long_title = 'Comprehensive Textbook of Medical-Surgical Nursing and Patient Care Management'
        for i, (t, d_, allx) in enumerate([(long_title, 'd1', False), ('All Dept Ethics', None, True), ('GN Read Only', 'd1', False), ('GN Fully Free', 'd1', False), ('GN Anatomy', 'd1', False)], start=1):
            seed_book(pg, i, t, 'Dr Author With A Fairly Long Name', dept=d_ or 'd1', allx=allx, rp=500 if i != 4 else 0, dp=1000 if i != 3 else 0, de=(i != 3), subject='Anatomy', toc='Chapter 1\nChapter 2\nChapter 3', desc='A fairly long description of the book that should wrap nicely on small screens without causing any horizontal scrolling at all. ' * 2, featured=(i < 4))
        grant(pg, 1, 'stu1', 'read_online'); grant(pg, 1, 'stu1', 'download'); purchase(pg, 1, 'stu1', 'download', 1000, 'REF-LONG-REFERENCE-123456')
        def width(name):
            pg.wait_for_timeout(300); sw = pg.evaluate('document.documentElement.scrollWidth')
            if sw > w: over.append((name, w, sw))
        def tap(name):
            small = pg.evaluate("""()=>[...document.querySelectorAll('main button,main a.btn,main input:not([type=file]):not([type=checkbox]),main select')].filter(e=>{const r=e.getBoundingClientRect();return r.width>0&&r.height>0&&r.height<36}).map(e=>e.id||e.textContent.trim().slice(0,20))""")
            if w < 500 and small: over.append(('small tap targets (' + name + ')', w, small))
        login_token(pg, 'stu1', 'gn@example.com')
        pg.goto(BASE + 'books.html'); pg.wait_for_selector('#book-grid .book-card'); width('books.html'); tap('books')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-bookstore-{w}.png'), full_page=True)
        pg.goto(BASE + 'book.html?id=' + bid(1)); pg.wait_for_selector('#book:not([hidden])'); width('book.html'); tap('book details')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-book-details-{w}.png'), full_page=True)
        pg.goto(BASE + 'reader.html?id=' + bid(1)); pg.wait_for_function("window.__rendered===1"); width('reader.html'); tap('reader')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-reader-{w}.png'), full_page=False)
        pg.goto(BASE + 'my-books.html'); pg.wait_for_selector('#mb-list .book-card'); width('my-books.html'); tap('my books')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-my-books-{w}.png'), full_page=True)
        pg.goto(BASE + 'dashboard.html'); pg.wait_for_selector('#dash:not([hidden])'); pg.wait_for_function("document.querySelector('#db-available').textContent!=='–'"); width('dashboard.html')
        pg.goto(BASE + 'index.html'); pg.wait_for_selector('#featured-books .book-card'); width('index.html')
        login_token(pg, 'adm1', 'admin@example.com')
        pg.goto(BASE + 'admin-books.html'); pg.wait_for_selector('#admin-books:not([hidden])'); pg.wait_for_function("document.querySelectorAll('#b-body tr').length>0"); width('admin-books.html')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-admin-books-{w}.png'), full_page=True)
        pg.click('#btn-new'); width('admin-books.html (form)'); tap('admin book form')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-admin-book-form-{w}.png'), full_page=True)
        pg.click('#btn-cancel'); pg.click('#b-body tr:nth-child(1) >> button:has-text("Edit")'); pg.wait_for_selector('#access-panel:not([hidden])'); width('admin-books.html (edit + access panel)')
        pg.goto(BASE + 'admin-dashboard.html'); pg.wait_for_selector('#admin:not([hidden])'); width('admin-dashboard.html')
        chk(f'layout {w}px: no JavaScript errors on the book pages', not errs, str(errs[:2])); c.close()
    chk('layout: no horizontal scrolling / tiny tap targets at 360, 390, 430, 768, 1024, 1440 px on Books, book details, reader, My Books, dashboards, home, admin Books (list, form, access panel)', not over, str(over[:6]))
    br.close()

passed = sum(1 for _, ok, _ in R if ok)
print(f'\nMOCK-SUPABASE PHASE 4 FRONTEND TESTS: {passed} passed, {len(R) - passed} failed, {len(R)} total')
sys.exit(0 if passed == len(R) else 1)
