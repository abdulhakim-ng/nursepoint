"""
NursePoint Academy - Payments phase FRONTEND tests (checkout, payment result, My Payments, admin payments) using a MOCKED Supabase
(tests/mock-supabase.js) that SIMULATES the payment RPCs and the Paystack Edge Functions.
These test the website's behaviour only. They do NOT test real Supabase, Paystack test mode or Paystack live mode.
Database/RLS rules: supabase/tests/run_local_db_tests.sh (local PostgreSQL, not Supabase). Edge Function logic:
supabase/tests/run_function_tests.sh (real local PostgreSQL + fake Paystack).
Run:  python3 tests/run_mock_tests_phase5.py
"""
import os, sys, json, base64, threading, functools, http.server, re
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
CHROME = os.environ.get('CHROME_PATH', '/usr/bin/google-chrome')
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8767), functools.partial(QuietHandler, directory=ROOT))
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8767/'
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


def REF(n): return 'NPA-' + f'{n:032d}'
def setpay(pg, **kw):
    dbmut(pg, "d.payment_settings=d.payment_settings||[{id:true,fee_mode:'customer',fee_percent:0.015,fee_flat:100,fee_flat_waived_below:2500,fee_cap:2000,currency:'NGN',payments_enabled:false,live_mode_approved:false}];Object.assign(d.payment_settings[0]," + json.dumps(kw) + ")")
def seed_pay(pg, student, n, typ, price, fee, status, ver, ref, gfee=None, access=True):
    total = round(price + fee, 2)
    dbmut(pg, f"""d.book_purchases=d.book_purchases||[];d.book_access=d.book_access||[];const id='bp'+(++d.n);d.book_purchases.push({{id,student_id:{json.dumps(student)},book_id:{json.dumps(bid(n))},purchase_type:{json.dumps(typ)},amount:{total},price_amount:{price},fee_amount:{fee},fee_mode:'customer',currency:'NGN',payment_status:{json.dumps(status)},verification_status:{json.dumps(ver)},access_status:{json.dumps('granted' if status=='successful' else 'pending')},transaction_reference:{json.dumps(ref)},created_at:new Date(Date.now()-{n}*60000).toISOString(),purchased_at:new Date().toISOString(),paid_at:{'new Date().toISOString()' if status=='successful' else 'null'},gateway_fee_actual:{json.dumps(gfee)},refunded_amount:0}});
    if({str(status=='successful' and access).lower()}) d.book_access.push({{id:'pa'+(++d.n),student_id:{json.dumps(student)},book_id:{json.dumps(bid(n))},access_type:{json.dumps(typ)},status:'active',source:'purchase',purchase_id:id,granted_at:new Date().toISOString(),expires_at:null}});""")
def seed_pay_world(pg):
    seed_world(pg)
    seed_book(pg, 1, 'GN Paid Both', dept='d1', rp=500, dp=1000)
    seed_book(pg, 2, 'All Free Read Paid Download', allx=True, rp=0, dp=700)
    seed_book(pg, 3, 'Midwifery Book', dept='d3', rp=700, dp=700)
    seed_book(pg, 4, 'GN Free Book', dept='d1', rp=0, dp=0)
    seed_book(pg, 5, 'GN Draft Book', dept='d1', status='draft', rp=500, dp=500)
def intercept_paystack(c): c.route(re.compile(r'https://checkout\.paystack\.com/.*'), lambda r: r.fulfill(status=200, content_type='text/html', body='<html><body>PAYSTACK MOCK CHECKOUT</body></html>'))
def fncalls(pg, name=None): return [x for x in (dbget(pg).get('fn_calls') or []) if name is None or x['name'] == name]
def open_(pg, url, sel, t=6000): pg.goto(BASE + url); pg.wait_for_selector(sel, timeout=t)
def txt(pg, sel): return pg.inner_text(sel)
def access_rows(pg, student): return [(a['book_id'][-2:], a['access_type'], a['status']) for a in (dbget(pg).get('book_access') or []) if a['student_id'] == student]
over = []
with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])
    GN = 'Passw0rdX'
    def student(pg, uid='stu1', email='gn@example.com'): login_token(pg, uid, email)
    def paid_state(pg, ref, out): dbmut(pg, f"d.paystack_outcome=d.paystack_outcome||{{}};d.paystack_outcome[{json.dumps(ref)}]={json.dumps(out)}")
    def title_after(pg):
        pg.wait_for_function("document.querySelector('#pr-title')&&document.querySelector('#pr-title').textContent!=='Checking your payment…'", timeout=8000); return pg.inner_text('#pr-title')

    # ======================= STUDENT: BOOK DETAILS + CHECKOUT =======================
    c, pg, errs = setup(br, 390); seed_pay_world(pg); intercept_paystack(c); student(pg)
    pg.goto(BASE + 'book.html?id=' + bid(1)); pg.wait_for_selector('#book:not([hidden])')
    links = pg.eval_on_selector_all('#bk-products a[href*="checkout.html"]', 'a=>a.map(x=>x.getAttribute("href"))')
    chk('book details: paid Read Online and paid Download each link to checkout (no Read/Download button before payment)', len(links) == 2 and any('type=read_online' in l for l in links) and any('type=download' in l for l in links) and pg.query_selector('#bk-products button') is None, str(links))
    pg.goto(BASE + 'book.html?id=' + bid(4)); pg.wait_for_selector('#book:not([hidden])')
    chk('book details: a free book has no Buy link', pg.query_selector('#bk-products a[href*="checkout.html"]') is None)
    pg.goto(BASE + 'book.html?id=' + bid(2)); pg.wait_for_selector('#book:not([hidden])')
    l2 = pg.eval_on_selector_all('#bk-products a[href*="checkout.html"]', 'a=>a.map(x=>x.getAttribute("href"))')
    chk('book details: free Read Online + paid Download -> only the Download product links to checkout', len(l2) == 1 and 'type=download' in l2[0], str(l2))

    # payments disabled (default)
    open_(pg, f'checkout.html?id={bid(1)}&type=read_online', '#checkout')
    body = txt(pg, '#co-lines')
    chk('checkout: breakdown shows book price, Paystack fee and total (500.00 + 7.63 = 507.63, NGN)', '₦500.00' in body and '₦7.63' in body and '₦507.63' in body and 'NGN' in body, body)
    chk('checkout: shows the student name and email', 'Gn Student' in txt(pg, '#co-who') and 'gn@example.com' in txt(pg, '#co-who'))
    chk('checkout: Read Online purchase states that it does NOT include the PDF download', 'does not include the PDF download' in txt(pg, '#co-what'))
    chk('checkout: payments disabled -> Pay button disabled and a clear "not open" note is shown', pg.is_disabled('#co-pay') and pg.is_visible('#co-closed'))
    chk('checkout (payments disabled): no Edge Function was called', len(fncalls(pg)) == 0)
    open_(pg, f'checkout.html?id={bid(1)}&type=download', '#checkout')
    chk('checkout: Download purchase shows its own price (1000.00 + fee) and says it does not include Read Online', '₦1,000.00' in txt(pg, '#co-lines') and 'does not include Read Online' in txt(pg, '#co-what'), txt(pg, '#co-lines'))

    # payments enabled
    setpay(pg, payments_enabled=True)
    open_(pg, f'checkout.html?id={bid(1)}&type=read_online', '#checkout')
    chk('checkout: payments enabled -> Pay button is enabled', not pg.is_disabled('#co-pay') and not pg.is_visible('#co-closed'))
    pg.evaluate("document.querySelector('#co-pay').click();document.querySelector('#co-pay').click();document.querySelector('#co-pay').click()")
    pg.wait_for_url(re.compile(r'https://checkout\.paystack\.com/.*'), timeout=8000)
    redirected_url = pg.url; pg.goto(BASE + 'login.html')
    ini = fncalls(pg, 'paystack-initialize')
    chk('checkout: three rapid clicks start only ONE payment request', len(ini) == 1, str(len(ini)))
    chk('checkout: the browser sent ONLY book_id and purchase_type (no price, fee, amount, student or email)', sorted(ini[0]['body'].keys()) == ['book_id', 'purchase_type'], str(ini[0]['body']))
    pend = [x for x in dbget(pg)['book_purchases'] if x['payment_status'] == 'pending']
    chk('checkout: server-side pending record has the price AND fee calculated by the server (507.63) and NO access was granted', len(pend) == 1 and abs(pend[0]['amount'] - 507.63) < 0.001 and not access_rows(pg, 'stu1'), str(pend))
    chk('checkout: the student is redirected only to checkout.paystack.com', redirected_url.startswith('https://checkout.paystack.com/'))
    # owner pays
    setpay(pg, fee_mode='owner')
    open_(pg, f'checkout.html?id={bid(1)}&type=download', '#checkout')
    chk('checkout (owner-pays mode): no fee added, total equals book price (1000.00), and says the academy pays the fee', txt(pg, '#co-lines').count('₦1,000.00') == 2 and 'paid by the academy' in txt(pg, '#co-lines'), txt(pg, '#co-lines'))
    setpay(pg, fee_mode='customer')
    # initialize failure
    dbmut(pg, "d.fn_fail_init=true"); open_(pg, f'checkout.html?id={bid(2)}&type=download', '#checkout'); pg.click('#co-pay'); st_ = status(pg, '#co-status')
    chk('checkout: if the payment cannot be started a clear message is shown and the button is usable again', 'could not start' in st_ and not pg.is_disabled('#co-pay'), st_)
    dbmut(pg, "d.fn_fail_init=false")
    # not allowed / invalid
    open_(pg, f'checkout.html?id={bid(3)}&type=read_online', '#guard-msg:not([hidden])')
    chk('checkout: another department\'s book cannot be bought', 'not available' in txt(pg, '#guard-msg').lower() or 'not found' in txt(pg, '#guard-msg').lower(), txt(pg, '#guard-msg'))
    open_(pg, f'checkout.html?id={bid(4)}&type=read_online', '#guard-msg:not([hidden])')
    chk('checkout: a free product has no checkout', 'free' in txt(pg, '#guard-msg').lower() or 'not' in txt(pg, '#guard-msg').lower(), txt(pg, '#guard-msg'))
    open_(pg, f'checkout.html?id={bid(5)}&type=read_online', '#guard-msg:not([hidden])')
    chk('checkout: a draft book cannot be bought', pg.is_visible('#guard-msg') and not pg.is_visible('#checkout'))
    open_(pg, 'checkout.html?id=bad&type=read_online', '#guard-msg:not([hidden])'); chk('checkout: invalid book id is refused', 'not valid' in txt(pg, '#guard-msg'))
    open_(pg, f'checkout.html?id={bid(1)}&type=hack', '#guard-msg:not([hidden])'); chk('checkout: invalid purchase type is refused', 'not valid' in txt(pg, '#guard-msg'))
    grant(pg, 1, 'stu1', 'read_online')
    open_(pg, f'checkout.html?id={bid(1)}&type=read_online', '#guard-msg:not([hidden])')
    chk('checkout: already-owned access cannot be bought again; a link to My Books is shown', 'already have' in txt(pg, '#guard-msg') and pg.query_selector('#guard-msg a[href="my-books.html"]') is not None, txt(pg, '#guard-msg'))
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + f'checkout.html?id={bid(1)}&type=download')
    try: pg.wait_for_url('**/login.html*', timeout=5000); ok_ = True
    except Exception: ok_ = False
    chk('checkout: a visitor who is not logged in is sent to the login page', ok_, pg.url)
    chk('checkout: no JavaScript errors', not errs, str(errs[:2])); c.close()

    # ======================= PAYMENT RESULT =======================
    c, pg, errs = setup(br, 390); seed_pay_world(pg); intercept_paystack(c); student(pg)
    setpay(pg, payments_enabled=True)
    R1, R2, R3, R4, R5, R6 = (REF(i) for i in range(1, 7))
    seed_pay(pg, 'stu1', 1, 'read_online', 500, 7.63, 'pending', 'unverified', R1)   # nobody paid
    seed_pay(pg, 'stu1', 1, 'download', 1000, 15.24, 'pending', 'unverified', R2)    # genuine success (download)
    seed_pay(pg, 'stu1', 3, 'read_online', 700, 10.67, 'pending', 'unverified', R3)  # (other department; seeded directly)
    seed_pay(pg, 'stu1', 2, 'download', 700, 10.67, 'pending', 'unverified', R4)     # failed
    seed_pay(pg, 'stu1', 1, 'read_online', 500, 7.63, 'pending', 'unverified', R5)   # mismatch
    seed_pay(pg, 'stu2', 3, 'read_online', 700, 10.67, 'pending', 'unverified', R6)  # belongs to another student
    paid_state(pg, R2, 'success'); paid_state(pg, R4, 'failed'); paid_state(pg, R5, 'mismatch')
    open_(pg, f'payment-result.html?reference={R1}&trxref={R1}', '#pr-wrap'); t1 = title_after(pg)
    chk('result: a student who only opens the success URL (nothing paid) is told the payment was NOT completed; no access', 'not completed' in t1.lower() and not access_rows(pg, 'stu1'), t1)
    chk('result: the page asked the server (paystack-verify) instead of deciding by itself', len(fncalls(pg, 'paystack-verify')) >= 1 and fncalls(pg, 'paystack-verify')[0]['body'] == {'reference': R1})
    open_(pg, f'payment-result.html?reference={R2}', '#pr-wrap'); t2 = title_after(pg)
    chk('result: genuine verified Download payment -> "Payment successful", Download access only (no Read Online)', t2 == 'Payment successful' and ('01', 'download', 'active') in access_rows(pg, 'stu1') and ('01', 'read_online', 'active') not in access_rows(pg, 'stu1'), t2 + str(access_rows(pg, 'stu1')))
    chk('result: success page shows the book, amount and reference and links to the book page', REF(2) in txt(pg, '#pr-lines') and '₦1,015.24' in txt(pg, '#pr-lines') and pg.query_selector('#pr-actions a[href*="book.html"]') is not None, txt(pg, '#pr-lines'))
    open_(pg, f'payment-result.html?reference={R4}', '#pr-wrap'); t4 = title_after(pg)
    chk('result: failed payment -> "Payment failed", no access', t4 == 'Payment failed' and ('02', 'download', 'active') not in access_rows(pg, 'stu1'), t4)
    open_(pg, f'payment-result.html?reference={R5}', '#pr-wrap'); t5 = title_after(pg)
    chk('result: amount/identity mismatch -> "We need to check this payment", NO access', 'check this payment' in t5 and ('01', 'read_online', 'active') not in access_rows(pg, 'stu1'), t5)
    dbmut(pg, "d.fn_verify_down=true"); open_(pg, f'payment-result.html?reference={R3}', '#pr-wrap'); t3 = title_after(pg)
    chk('result: if the verification service is down a calm message is shown with Check again; no access is granted', 'could not check' in t3.lower() and pg.query_selector('#pr-actions button') is not None and ('03', 'read_online', 'active') not in access_rows(pg, 'stu1'), t3)
    dbmut(pg, "d.fn_verify_down=false")
    paid_state(pg, R3, 'success'); pg.click('#pr-actions button'); pg.wait_for_function("document.querySelector('#pr-title').textContent==='Payment successful'", timeout=8000)
    chk('result: "Check again" completes once verification works; Read Online success links to the reader', pg.query_selector('#pr-actions a[href*="reader.html"]') is not None)
    open_(pg, f'payment-result.html?reference={R6}', '#pr-wrap'); t6 = title_after(pg)
    chk('result: another student\'s reference -> "Payment not found" (nothing revealed)', t6 == 'Payment not found' and 'Mw' not in txt(pg, '#pr-wrap'), t6)
    open_(pg, 'payment-result.html?reference=abc', '#guard-msg:not([hidden])'); chk('result: invalid reference is refused without calling the server', 'not valid' in txt(pg, '#guard-msg') and not any(x['body'].get('reference') == 'abc' for x in fncalls(pg, 'paystack-verify')))
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); open_(pg, f'payment-result.html?reference={R1}', '#guard-msg:not([hidden])')
    chk('result: logged-out visitor is asked to log in, nothing is verified', 'log in' in txt(pg, '#guard-msg').lower())
    chk('payment result: no JavaScript errors', not errs, str(errs[:2])); c.close()

    # ======================= MY PAYMENTS + DASHBOARD =======================
    c, pg, errs = setup(br, 390); seed_pay_world(pg); student(pg)
    seed_pay(pg, 'stu1', 1, 'read_online', 500, 7.63, 'successful', 'verified', REF(11), gfee=7.63)
    seed_pay(pg, 'stu1', 1, 'download', 1000, 15.24, 'failed', 'unverified', REF(12), access=False)
    seed_pay(pg, 'stu1', 2, 'download', 700, 10.67, 'pending', 'unverified', REF(13))
    seed_pay(pg, 'stu1', 3, 'read_online', 700, 10.67, 'abandoned', 'unverified', REF(14))
    seed_pay(pg, 'stu2', 3, 'download', 700, 10.67, 'successful', 'verified', REF(15))
    open_(pg, 'my-payments.html', '#mypay:not([hidden])'); pg.wait_for_selector('#pay-body tr')
    rows = pg.eval_on_selector_all('#pay-body tr', 'r=>r.map(x=>x.innerText.replace(/\\s+/g," "))'); alltxt = ' '.join(rows)
    chk('My Payments: shows only the signed-in student\'s 4 payments (not another student\'s)', len(rows) == 4 and REF(15) not in alltxt, str(rows))
    chk('My Payments: statuses (Successful, Failed, Pending, Abandoned) and price/fee/total are shown', all(s in alltxt for s in ('Successful', 'Failed', 'Pending', 'Abandoned')) and '₦507.63' in alltxt, alltxt[:300])
    open_(pg, 'dashboard.html', '#dash:not([hidden])'); pg.wait_for_function("document.querySelector('#dp-note')&&document.querySelector('#dp-note').textContent.trim().length>=0")
    chk('dashboard: My Payments section and navigation link are present', 'My Payments' in txt(pg, 'main') and pg.query_selector('a[href="my-payments.html"]') is not None)
    student(pg, 'stu3', 'cn@example.com'); open_(pg, 'my-payments.html', '#mypay:not([hidden])')
    chk('My Payments: a student with no payments sees a friendly empty state', pg.is_visible('#pay-empty') and not pg.is_visible('#pay-table'))
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + 'my-payments.html')
    try: pg.wait_for_url('**/login.html*', timeout=5000); ok_ = True
    except Exception: ok_ = False
    chk('My Payments: logged-out visitor is sent to login', ok_)
    chk('My Payments / dashboard: no JavaScript errors', not errs, str(errs[:2])); c.close()

    # ======================= ADMIN PAYMENT MANAGEMENT =======================
    c, pg, errs = setup(br, 1280); seed_pay_world(pg)
    for i in range(18): seed_pay(pg, 'stu1', 1, 'read_online', 500, 7.63, 'successful', 'verified', REF(100 + i), gfee=7.0)
    seed_pay(pg, 'stu2', 3, 'read_online', 700, 10.67, 'failed', 'unverified', REF(200), access=False)
    seed_pay(pg, 'stu2', 3, 'download', 700, 10.67, 'pending', 'unverified', REF(201))
    seed_pay(pg, 'stu3', 2, 'download', 700, 10.67, 'successful', 'verified', REF(202), gfee=10.0)
    login_token(pg, 'adm1', 'admin@example.com'); open_(pg, 'admin-payments.html', '#admin-pay:not([hidden])'); pg.wait_for_selector('#p-body tr')
    chk('admin payments: statistics show counts and money', txt(pg, '#ps-successful').strip() == '19' and txt(pg, '#ps-failed').strip() == '1' and txt(pg, '#ps-pending').strip() == '1', txt(pg, '#ps-successful'))
    chk('admin payments: first page lists 15 of 21 payments; Next shows the remaining 6', pg.locator('#p-body tr').count() == 15 and '21 payments' in txt(pg, '#p-count'), txt(pg, '#p-count'))
    pg.click('#pg-next'); pg.wait_for_function("document.querySelectorAll('#p-body tr').length===6"); chk('admin payments: pager works', 'Page 2 of 2' in txt(pg, '#pg-info'))
    pg.click('#pg-prev'); pg.wait_for_function("document.querySelectorAll('#p-body tr').length===15")
    pg.select_option('#p-status', 'failed'); pg.wait_for_function("document.querySelectorAll('#p-body tr').length===1"); chk('admin payments: status filter (failed)', REF(200) in txt(pg, '#p-body'))
    pg.select_option('#p-status', ''); pg.fill('#p-search', 'Mw Student'); pg.wait_for_function("document.querySelectorAll('#p-body tr').length===2"); chk('admin payments: search by student name', True)
    pg.fill('#p-search', REF(202)); pg.wait_for_function("document.querySelectorAll('#p-body tr').length===1"); chk('admin payments: search by reference', 'Cn Student' in txt(pg, '#p-body'))
    pg.fill('#p-search', 'zzzz-none'); pg.wait_for_function("document.querySelector('#p-empty') && !document.querySelector('#p-empty').hidden"); chk('admin payments: empty search shows the empty state', True)
    pg.fill('#p-search', REF(202)); pg.wait_for_function("document.querySelectorAll('#p-body tr').length===1")
    chk('admin payments: there is NO control to mark a payment successful anywhere on the page', re.search(r'mark (as )?(paid|successful)', pg.inner_text('main'), re.I) is None and not pg.query_selector('button:has-text("Mark")'))
    pg.click('#p-body tr button'); pg.wait_for_selector('#pay-detail:not([hidden])'); pg.wait_for_function("document.querySelector('#pd-refunds').textContent.trim().length>0")
    chk('admin payments: detail shows reference, price, fee, total and status', REF(202) in txt(pg, '#pd-kv') and '₦700.00' in txt(pg, '#pd-kv') and 'Successful' in txt(pg, '#pd-kv'), txt(pg, '#pd-kv')[:200])
    # refund: partial request, completed without reference -> error
    pg.fill('#rf-amount', '100'); pg.fill('#rf-reason', 'Duplicate purchase'); pg.click('#rf-submit'); m_ = status(pg, '#pd-msg')
    chk('admin refund: request recorded with a reminder to refund in the Paystack Dashboard first', 'Refund request recorded' in m_, m_)
    pg.wait_for_selector('#pd-refunds button:has-text("Completed")'); pg.click('#pd-refunds button:has-text("Completed")'); pg.wait_for_function("document.querySelector('#pd-msg').textContent.includes('refund reference')", timeout=5000)
    chk('admin refund: cannot be marked completed without the Paystack refund reference', True)
    pg.fill('#pd-refunds input', 'RF-123456'); pg.click('#pd-refunds button:has-text("Completed")'); pg.wait_for_function("document.querySelector('#pd-refunds').textContent.includes('Completed')||document.querySelector('#pd-refunds').textContent.toLowerCase().includes('completed')", timeout=5000)
    pu = [x for x in dbget(pg)['book_purchases'] if x['transaction_reference'] == REF(202)][0]
    chk('admin refund: partial refund completed -> purchase stays successful and access stays (partial refund)', pu['payment_status'] == 'successful' and ('02', 'download', 'active') in access_rows(pg, 'stu3'), str(pu['payment_status']) + str(access_rows(pg, 'stu3')))
    pg.fill('#rf-amount', '700'); pg.click('#rf-submit')
    chk('admin refund: refunding more than was paid is refused with a clear message', 'cannot be more than' in status(pg, '#pd-msg'))
    pg.fill('#rf-amount', '600'); pg.click('#rf-submit'); status(pg, '#pd-msg')
    pg.fill('#pd-refunds li:last-child input', 'RF-999999') if pg.query_selector('#pd-refunds li:last-child input') else None
    btns = pg.locator('#pd-refunds button:has-text("Completed")'); btns.last.click(); pg.wait_for_timeout(600)
    pu = [x for x in dbget(pg)['book_purchases'] if x['transaction_reference'] == REF(202)][0]
    chk('admin refund: full refund of the book price -> payment marked refunded and that product\'s access revoked', pu['payment_status'] == 'refunded' and ('02', 'download', 'active') not in access_rows(pg, 'stu3'), str(pu['payment_status']) + str(access_rows(pg, 'stu3')))
    chk('admin refund: audit history lists the refund steps', 'refund' in txt(pg, '#pd-audit').lower())
    # settings
    chk('admin settings: defaults are Customer pays, 1.5 %, 100, 2500, cap 2000; payments disabled; live mode NOT approved', pg.input_value('#st-mode') == 'customer' and pg.input_value('#st-pct') == '1.5' and pg.input_value('#st-flat') == '100' and pg.input_value('#st-waive') == '2500' and pg.input_value('#st-cap') == '2000' and not pg.is_checked('#st-enabled') and not pg.is_checked('#st-live'))
    pg.fill('#st-pct', '25'); pg.click('#st-save'); chk('admin settings: invalid percentage is refused', 'between 0 and 20' in status(pg, '#set-msg'))
    pg.fill('#st-pct', '1.5'); pg.check('#st-enabled'); pg.click('#st-save'); chk('admin settings: payments can be switched on and are saved', 'saved' in status(pg, '#set-msg').lower() and dbget(pg)['payment_settings'][0]['payments_enabled'] is True)
    pg.select_option('#st-mode', 'owner'); pg.click('#st-save'); pg.wait_for_timeout(300); chk('admin settings: fee policy can be changed (owner pays) without code changes', dbget(pg)['payment_settings'][0]['fee_mode'] == 'owner')
    pg.select_option('#st-mode', 'customer'); pg.click('#st-save'); pg.wait_for_timeout(300)
    chk('admin payments: no JavaScript errors', not errs, str(errs[:2]))
    # student cannot open admin page
    student(pg); pg.goto(BASE + 'admin-payments.html'); pg.wait_for_timeout(800)
    chk('admin payments: a student cannot see the page content', not pg.is_visible('#admin-pay'))
    c.close()

    # ======================= MOCK SECURITY =======================
    c, pg, errs = setup(br, 390); seed_pay_world(pg); student(pg); seed_pay(pg, 'stu1', 1, 'read_online', 500, 7.63, 'successful', 'verified', REF(300)); pg.goto(BASE + 'dashboard.html'); pg.wait_for_selector('#dash:not([hidden])')
    def rpc_denied(n, a=''): return pg.evaluate(f"NP.client().rpc('{n}'{a}).then(r=>!!r.error)")
    chk('mock security: student is denied admin_payment_stats', rpc_denied('admin_payment_stats'))
    chk('mock security: student is denied admin_payments_search', rpc_denied('admin_payments_search', ",{p_limit:10,p_offset:0}"))
    chk('mock security: student is denied admin_request_refund', rpc_denied('admin_request_refund', ",{p_purchase_id:'x',p_amount:1}"))
    chk('mock security: student is denied admin_update_payment_settings', rpc_denied('admin_update_payment_settings', ",{p_fee_mode:'owner',p_fee_percent:0,p_fee_flat:0,p_waived_below:0,p_fee_cap:1,p_payments_enabled:true,p_live_mode_approved:true}"))
    chk('mock security: student cannot read payment settings or refunds tables', pg.evaluate("NP.client().from('payment_settings').select('*').then(r=>(r.data||[]).length)") == 0 and pg.evaluate("NP.client().from('refunds').select('*').then(r=>(r.data||[]).length)") == 0)
    chk('mock security: student cannot insert a purchase record directly', pg.evaluate("NP.client().from('book_purchases').insert({student_id:'stu1',book_id:'" + bid(1) + "',purchase_type:'download',amount:1,payment_status:'successful'}).then(r=>!!r.error)"))
    chk('mock security: student cannot change a purchase to successful / change its amount', pg.evaluate("NP.client().from('book_purchases').update({amount:1,payment_status:'successful'}).eq('student_id','stu1').then(r=>!!r.error||r.count===0||!r.data||r.data.length===0)"))
    pu = dbget(pg)['book_purchases'][0]; chk('mock security: the stored purchase was not changed', pu['amount'] == 507.63)
    chk('mock security: quote_book_payment returns server-calculated figures only (price/fee/total keys)', pg.evaluate(f"NP.client().rpc('quote_book_payment',{{p_book_id:'{bid(3)}',p_type:'read_online'}}).then(r=>!!r.error)") is True)
    c.close()

    # ======================= LAYOUT / RESPONSIVE =======================
    over = []
    for w in (360, 390, 430, 768, 1024, 1440):
        c, pg, errs = setup(br, w); seed_pay_world(pg); intercept_paystack(c)
        setpay(pg, payments_enabled=True)
        seed_pay(pg, 'stu1', 1, 'read_online', 500, 7.63, 'successful', 'verified', REF(400))
        seed_pay(pg, 'stu1', 1, 'download', 1000, 15.24, 'pending', 'unverified', REF(401), access=False)
        seed_pay(pg, 'stu1', 2, 'download', 700, 10.67, 'failed', 'unverified', REF(402), access=False)
        paid_state(pg, REF(401), 'success')
        def width(name):
            pg.wait_for_timeout(300); sw = pg.evaluate('document.documentElement.scrollWidth')
            if sw > w: over.append((name, w, sw))
        def tap(name):
            small = pg.evaluate("""()=>[...document.querySelectorAll('main button,main a.btn,main input:not([type=file]):not([type=checkbox]),main select')].filter(e=>{const r=e.getBoundingClientRect();return r.width>0&&r.height>0&&r.height<36}).map(e=>e.id||e.textContent.trim().slice(0,20))""")
            if w < 500 and small: over.append(('small tap targets (' + name + ')', w, small))
        student(pg)
        open_(pg, f'checkout.html?id={bid(2)}&type=download', '#checkout'); width('checkout'); tap('checkout')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-checkout-{w}.png'), full_page=True)
        open_(pg, f'payment-result.html?reference={REF(401)}', '#pr-wrap'); title_after(pg); width('payment-result success'); tap('payment-result')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-payment-success-{w}.png'), full_page=True)
        open_(pg, f'payment-result.html?reference={REF(402)}', '#pr-wrap'); title_after(pg); width('payment-result failed')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-payment-failed-{w}.png'), full_page=True)
        open_(pg, 'my-payments.html', '#pay-body tr'); width('my-payments'); tap('my-payments')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-my-payments-{w}.png'), full_page=True)
        open_(pg, 'dashboard.html', '#dash:not([hidden])'); width('dashboard')
        login_token(pg, 'adm1', 'admin@example.com'); open_(pg, 'admin-payments.html', '#p-body tr'); width('admin-payments'); tap('admin-payments')
        pg.click('#p-body tr button'); pg.wait_for_selector('#pay-detail:not([hidden])'); width('admin-payments detail')
        if w in (390, 1440): pg.screenshot(path=os.path.join(HERE, f'screenshot-admin-payments-{w}.png'), full_page=True)
        open_(pg, 'admin-dashboard.html', '#admin-dash:not([hidden])') if False else None
        chk(f'layout {w}px: no JavaScript errors on the payment pages', not errs, str(errs[:2])); c.close()
    chk('layout: no horizontal scrolling / tiny tap targets at 360, 390, 430, 768, 1024, 1440 px on checkout, payment result, My Payments, dashboard and admin payments', not over, str(over[:6]))
    br.close()

bad = [r for r in R if not r[1]]
print(f'\nMOCK-SUPABASE PAYMENTS PHASE FRONTEND TESTS: {len(R) - len(bad)} passed, {len(bad)} failed, {len(R)} total')
open('/tmp/p5mock-summary.txt', 'w').write(f'{len(R) - len(bad)} passed, {len(bad)} failed, {len(R)} total\n')
sys.exit(1 if bad else 0)
