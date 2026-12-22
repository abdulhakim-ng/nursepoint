"""
NursePoint Academy - Stage 3 FRONTEND tests (certificates, QR verification, Hall of Fame) using a MOCKED Supabase
(tests/mock-supabase.js) that SIMULATES migrations 0019/0020. Tests website behaviour only; NOT real Supabase.
Database/RLS rules: supabase/tests/run_local_db_tests.sh (local PostgreSQL, not Supabase).
Run:  python3 tests/run_mock_tests_stage3.py
"""
import os, sys, json, base64, threading, functools, http.server, re
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
CHROME = os.environ.get('CHROME_PATH', '/usr/bin/google-chrome')
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8773), functools.partial(QuietHandler, directory=ROOT))
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8773/'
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





import subprocess, tempfile, shutil
import numpy as np, cv2
TMP = tempfile.mkdtemp()

def seed3(pg):
    ensure_db(pg); aid = add_user(pg, 'admin@t.test', 'Passw0rdX', admin=True, name='Admin One')
    ids = {}
    for key, name, dept in (('s1', 'Amina Yusuf', 'd1'), ('s2', 'Bala Garba', 'd1'), ('s3', 'Chidi Okoro', 'd3'), ('s4', 'Dara Bello', 'd1'), ('s5', 'Efe Musa', 'd1')):
        ids[key] = add_user(pg, key + '@t.test', 'Passw0rdX', dept=dept, name=name)
    dbmut(pg, f"""const now=Date.now(), iso=x=>new Date(x).toISOString();
    d.exams=d.exams||[]; d.exres=d.exres||[]; d.exatt=d.exatt||[];
    d.exams.push({{id:'ex1',title:'Medical Nursing Final Exam',status:'published',start_at:iso(now-3*864e5),end_at:iso(now-2*864e5),late_window_enabled:false,late_window_hours:0,release_at:iso(now-864e5),results_hold:false,pass_mark:50,total_marks:100,duration_minutes:30,max_attempts:1,scoring_rule:'latest',certificate_enabled:false,hof_enabled:false,hof_published:false}});
    d.exams.push({{id:'ex2',title:'Upcoming Release Exam',status:'published',start_at:iso(now-3*864e5),end_at:iso(now-2*864e5),late_window_enabled:false,late_window_hours:0,release_at:iso(now+864e5),results_hold:false,pass_mark:50,total_marks:100,duration_minutes:30,max_attempts:1,scoring_rule:'latest',certificate_enabled:true,hof_enabled:true,hof_published:true}});
    const R=(ex,sid,pct,att)=>d.exres.push({{exam_id:ex,student_id:sid,attempt_id:att===false?null:'at-'+ex+sid,attempts_count:1,total:10,correct:Math.round(pct/10),score:pct,percentage:pct,passed:pct>=50,corrected:false}});
    R('ex1',{json.dumps(ids['s1'])},90); R('ex1',{json.dumps(ids['s2'])},90); R('ex1',{json.dumps(ids['s3'])},40); R('ex1',{json.dumps(ids['s4'])},80);
    R('ex2',{json.dumps(ids['s1'])},95);""")
    return aid, ids
def adm3(pg, tok, page, sel): login_token(pg, tok, 'admin@t.test'); pg.goto(BASE + page); pg.wait_for_selector(sel)
def stu3(pg, tok, em, page, sel): login_token(pg, tok, em); pg.goto(BASE + page); pg.wait_for_selector(sel)
def pdf_to_qr(path):
    out = os.path.join(TMP, 'pg'); subprocess.run(['pdftoppm', '-r', '110', '-png', '-singlefile', path, out], check=True)
    img = cv2.imread(out + '.png'); h, w = img.shape[:2]; det = cv2.QRCodeDetector()
    for crop in (img[int(h*.55):, int(w*.6):], img):
        v, _, _ = det.detectAndDecode(crop)
        if v: return v, w, h
    return '', w, h

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])
    c = ctx(br); pg = c.new_page(); errs = js_errors(pg); aid, S = seed3(pg)
    PROMPTS = []
    def on_dialog(dlg):
        try:
            if dlg.type == 'prompt': dlg.accept(PROMPTS.pop(0) if PROMPTS else '')
            else: dlg.accept()
        except Exception: pass
    pg.on('dialog', on_dialog)

    # ---- access control ----
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')")
    for page in ('my-certificates.html',):
        pg.goto(BASE + page); pg.wait_for_url(re.compile('login'), timeout=5000); chk('anonymous visitor to my-certificates is sent to log in', 'login' in pg.url)
    for page, sel in (('admin-certificates.html', '#admin-ac'), ('admin-certificate-records.html', '#admin-cr'), ('admin-hall-of-fame.html', '#admin-ah')):
        pg.goto(BASE + page); pg.wait_for_timeout(700); chk(f'anonymous visitor cannot see {page}', not pg.is_visible(sel))
        login_token(pg, S['s1'], 's1@t.test'); pg.goto(BASE + page); pg.wait_for_timeout(900); chk(f'student cannot see {page}', not pg.is_visible(sel)); pg.evaluate("localStorage.removeItem('sb-mock-auth-token')")

    # ---- navigation ----
    stu3(pg, S['s1'], 's1@t.test', 'dashboard.html', 'body'); pg.wait_for_timeout(600)
    chk('student dashboard has Certificates and Hall of Fame card with 3 links', all(pg.is_visible(f'a.btn[href="{h}"]') for h in ('my-certificates.html', 'hall-of-fame.html', 'verify-certificate.html')))
    stu3(pg, S['s1'], 's1@t.test', 'my-certificates.html', '#mycerts:not([hidden])')
    chk('student sub-navigation has My Certificates / Hall of Fame / Verify', all(pg.is_visible(f'nav.subnav a[href="{h}"]') for h in ('my-certificates.html', 'hall-of-fame.html', 'verify-certificate.html')))
    chk('student with no certificates sees the empty state', pg.is_visible('#mc-empty'))
    adm3(pg, aid, 'admin-certificates.html', '#admin-ac:not([hidden])')
    chk('admin sub-navigation has Certificates / Certificate Records / Hall of Fame', all(pg.is_visible(f'nav.subnav a[href="{h}"]') for h in ('admin-certificates.html', 'admin-certificate-records.html', 'admin-hall-of-fame.html')))

    # ---- admin: settings + issue ----
    pg.wait_for_selector('#ac-body tr'); rows = pg.locator('#ac-body tr'); chk('both published exams listed', rows.count() == 2)
    r1 = rows.filter(has_text='Medical Nursing Final Exam')
    chk('certificates default OFF, Issue button disabled', not r1.locator('input[type=checkbox]').is_checked() and r1.locator('button:has-text("Issue")').is_disabled())
    r1.locator('input[type=checkbox]').check(); r1.locator('input[type=text]').fill('150'); r1.locator('button:has-text("Save")').click()
    chk('minimum score over 100 refused', 'whole number from 1 to 100' in pg.inner_text('#ac-msg'))
    r1.locator('input[type=text]').fill(''); r1.locator('button:has-text("Save")').click(); pg.wait_for_function("document.querySelector('#ac-msg').textContent.indexOf('saved')>-1")
    chk('certificates enabled for the exam', dbget(pg)['exams'][0]['certificate_enabled'] is True)
    r1 = pg.locator('#ac-body tr').filter(has_text='Medical Nursing Final Exam'); chk('3 eligible students (90, 90, 80); failed one not counted', r1.inner_text().count('3') >= 2 and r1.locator('button:has-text("Issue (3)")').is_enabled())
    r2 = pg.locator('#ac-body tr').filter(has_text='Upcoming Release Exam'); chk('unreleased exam has nothing to issue', r2.locator('button:has-text("Issue (0)")').is_disabled())
    r1.locator('button:has-text("Issue (3)")').click(); pg.wait_for_function("document.querySelector('#ac-msg').textContent.indexOf('3 certificate')>-1")
    certs = dbget(pg)['certs']; owners = sorted(x['student_id'] for x in certs)
    chk('exactly the 3 passing students received certificates, the failed student did not', len(certs) == 3 and owners == sorted([S['s1'], S['s2'], S['s4']]))
    chk('tokens are 64-hex and numbers NPA-YYYY-XXXXXXXXXX', all(re.fullmatch(r'[0-9a-f]{64}', x['verification_token']) and re.fullmatch(r'NPA-\d{4}-[0-9A-F]{10}', x['certificate_no']) for x in certs))
    pg.wait_for_function("document.querySelectorAll('#ac-lbody tr').length===3"); chk('issued certificates are listed', pg.locator('#ac-lbody tr').count() == 3)
    chk('Issue button now disabled (no duplicates)', pg.locator('#ac-body tr').filter(has_text='Medical Nursing Final Exam').locator('button:has-text("Issue")').is_disabled())
    pg.fill('#ac-search', 'bala'); pg.wait_for_function("document.querySelectorAll('#ac-lbody tr').length===1"); chk('search filters the list', 'Bala Garba' in pg.inner_text('#ac-lbody')); pg.fill('#ac-search', ''); pg.wait_for_function("document.querySelectorAll('#ac-lbody tr').length===3")

    # ---- certificate drawing + PDF + QR round-trip ----
    pg.locator('#ac-lbody tr').filter(has_text='Amina Yusuf').locator('button:has-text("Preview")').click(); pg.wait_for_selector('#ac-preview img')
    chk('certificate preview image drawn', pg.evaluate("document.querySelector('#ac-preview img').src.startsWith('data:image/jpeg')") and pg.evaluate("document.querySelector('#ac-preview img').naturalWidth") > 1000)
    with pg.expect_download() as dl: pg.click('#ac-pdf')
    f = os.path.join(TMP, 'cert.pdf'); dl.value.save_as(f); raw = open(f, 'rb').read()
    chk('PDF downloads with a valid header, DCT image and %%EOF', raw.startswith(b'%PDF-1.4') and b'/DCTDecode' in raw and raw.rstrip().endswith(b'%%EOF') and len(raw) > 30000)
    chk('PDF file name uses the certificate number', re.fullmatch(r'NURSEPOINT-Certificate-NPA-\d{4}-[0-9A-F]{10}\.pdf', dl.value.suggested_filename) is not None)
    info = subprocess.run(['pdfinfo', f], capture_output=True, text=True).stdout
    chk('PDF is one A4 landscape page', re.search(r'Pages:\s+1\b', info) is not None and re.search(r'Page size:\s+842 x 595', info) is not None, info)
    qr, w, h = pdf_to_qr(f); a1 = [x for x in certs if x['student_id'] == S['s1']][0]
    chk('QR code in the PDF scans and points to the verification page with this certificate token', qr.endswith('verify-certificate.html?c=' + a1['verification_token']), qr)
    cv = os.path.join(TMP, 'pg.png'); chk('QR is large enough (page raster was decodable at 110 dpi)', bool(qr))
    shutil.copy(cv, os.path.join(HERE, 'screenshot-stage3-certificate-pdf.png'))

    # ---- student view ----
    stu3(pg, S['s1'], 's1@t.test', 'my-certificates.html', '#mycerts:not([hidden])'); pg.wait_for_selector('.cert-card')
    chk('student sees only their own certificate', pg.locator('.cert-card').count() == 1 and 'Medical Nursing Final Exam' in pg.inner_text('#mc-list'))
    chk('student page shows no other student or e-mail data', 'Bala' not in pg.inner_text('body') and '@' not in pg.inner_text('#mc-list'))
    pg.click('.cert-card button'); pg.wait_for_selector('#mc-preview img'); chk('student can view the certificate', pg.is_visible('#mc-actions'))
    with pg.expect_download() as dl2: pg.click('#mc-pdf')
    f2 = os.path.join(TMP, 'cert2.pdf'); dl2.value.save_as(f2); chk('student can download the PDF', open(f2, 'rb').read(8).startswith(b'%PDF-1.4'))
    qr2, _, _ = pdf_to_qr(f2); chk('student PDF QR matches own token', qr2.endswith(a1['verification_token']), qr2)
    pg.evaluate("window.__printed=0; window.print=function(){window.__printed++; window.__hasRoot=!!document.getElementById('print-root') && document.body.classList.contains('printing-cert');}; 1")
    pg.click('#mc-print'); pg.wait_for_function("window.__printed===1", timeout=4000); chk('Print prepares only the certificate (print root + print class)', pg.evaluate("window.__hasRoot"))
    pg.evaluate("window.dispatchEvent(new Event('afterprint'))"); pg.wait_for_timeout(200); chk('print layout is removed after printing', pg.evaluate("!document.getElementById('print-root') && !document.body.classList.contains('printing-cert')"))
    other = [x for x in certs if x['student_id'] == S['s2']][0]
    r = pg.evaluate("(id)=>NP.client().rpc('get_my_certificate',{p_id:id}).then(x=>x.error&&x.error.message)", other['id']); chk('student cannot open another student\'s certificate by id (URL manipulation)', r == 'certificate_not_found', r)
    chk('student cannot issue, revoke or list admin data', all(pg.evaluate("(a)=>NP.client().rpc(a[0],a[1]).then(x=>x.error&&x.error.code)", [n, ar]) == '42501' for n, ar in (('admin_issue_certificates', {'p_exam': 'ex1'}), ('admin_revoke_certificate', {'p_id': other['id'], 'p_reason': 'trying it out'}), ('admin_certificates', {}), ('admin_certificate_audit', {}))))
    stu3(pg, S['s3'], 's3@t.test', 'my-certificates.html', '#mycerts:not([hidden])'); chk('failed student has no certificate', pg.is_visible('#mc-empty'))

    # ---- public verification ----
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')")
    pg.goto(BASE + 'verify-certificate.html?c=' + a1['verification_token']); pg.wait_for_selector('#vc-result:not([hidden]) .vc-status')
    t = pg.inner_text('#vc-result'); chk('valid QR link shows VALID', pg.inner_text('.vc-status') == 'VALID')
    chk('valid page shows name, number, exam, programme, issue date', all(x in t for x in ('Amina Yusuf', a1['certificate_no'], 'Medical Nursing Final Exam', 'Programme', 'Issue date')))
    chk('valid page shows no e-mail, phone or score', not re.search(r'@|0801|90%|percent', t, re.I))
    pg.goto(BASE + 'verify-certificate.html?c=' + '0' * 64); pg.wait_for_selector('.vc-status'); chk('unknown token shows INVALID', pg.inner_text('.vc-status') == 'INVALID')
    pg.goto(BASE + 'verify-certificate.html?c=hello'); pg.wait_for_selector('.vc-status'); chk('malformed code shows INVALID', pg.inner_text('.vc-status') == 'INVALID')
    pg.goto(BASE + 'verify-certificate.html'); chk('no token: nothing shown, form available', not pg.is_visible('#vc-result') and pg.is_visible('#vc-form'))
    pg.fill('#vc-code', 'see https://x.test/nursepoint/verify-certificate.html?c=' + other['verification_token'].upper() + ' thanks'); pg.click('#vc-form button'); pg.wait_for_selector('.vc-status'); chk('pasting a whole link works', pg.inner_text('.vc-status') == 'VALID')
    chk('verification page needs no login and shows brand', 'NURSEPOINT ACADEMY' in pg.inner_text('#vc-result'))
    dbmut(pg, "const x=d.certs[0]; x.status='valid';")

    # ---- admin: revoke + reissue ----
    adm3(pg, aid, 'admin-certificates.html', '#admin-ac:not([hidden])'); pg.wait_for_selector('#ac-lbody tr')
    row = pg.locator('#ac-lbody tr').filter(has_text='Bala Garba'); PROMPTS.append('no'); row.locator('button:has-text("Revoke")').click(); pg.wait_for_timeout(300)
    chk('revoke with a too-short reason is refused', 'reason' in pg.inner_text('#ac-msg').lower() and next(x for x in dbget(pg)['certs'] if x['id'] == other['id'])['status'] == 'valid')
    PROMPTS.append('Issued in error, checked by registry'); pg.locator('#ac-lbody tr').filter(has_text='Bala Garba').locator('button:has-text("Revoke")').click(); pg.wait_for_function("document.querySelector('#ac-msg').textContent.indexOf('revoked')>-1")
    rv = next(x for x in dbget(pg)['certs'] if x['id'] == other['id']); chk('revoked with date, admin and reason recorded', rv['status'] == 'revoked' and rv['revoked_by'] == aid and rv['revoke_reason'].startswith('Issued in error') and rv['revoked_at'])
    pg.wait_for_selector('#ac-lbody tr'); chk('list shows Revoked status and reason', 'Revoked' in pg.inner_text('#ac-lbody') and 'Issued in error' in pg.inner_text('#ac-lbody'))
    pg.goto(BASE + 'verify-certificate.html?c=' + other['verification_token']); pg.wait_for_selector('.vc-status'); chk('revoked QR shows REVOKED', pg.inner_text('.vc-status') == 'REVOKED')
    chk('REVOKED page hides student name and exam', 'Bala' not in pg.inner_text('#vc-result') and 'Medical' not in pg.inner_text('#vc-result'))
    stu3(pg, S['s2'], 's2@t.test', 'my-certificates.html', '#mycerts:not([hidden])'); pg.wait_for_selector('.cert-card'); pg.click('.cert-card button'); pg.wait_for_selector('#mc-preview img')
    chk('student sees revoked certificate flagged and cannot download it', 'Revoked' in pg.inner_text('.cert-card') and not pg.is_visible('#mc-actions') and pg.is_visible('#mc-revoked'))
    adm3(pg, aid, 'admin-certificates.html', '#admin-ac:not([hidden])'); pg.wait_for_selector('#ac-lbody tr')
    PROMPTS.append('Registry confirmed the result'); pg.locator('#ac-lbody tr').filter(has_text='Bala Garba').locator('button:has-text("Reissue")').first.click(); pg.wait_for_function("document.querySelector('#ac-msg').textContent.indexOf('reissued')>-1")
    bl = [x for x in dbget(pg)['certs'] if x['student_id'] == S['s2']]
    chk('reissue creates a new valid certificate (v2) and keeps the revoked one', len(bl) == 2 and sorted(x['status'] for x in bl) == ['revoked', 'valid'] and max(x['version'] for x in bl) == 2 and len({x['verification_token'] for x in bl}) == 2)
    pg.goto(BASE + 'verify-certificate.html?c=' + other['verification_token']); pg.wait_for_selector('.vc-status'); chk('old token still REVOKED after reissue', pg.inner_text('.vc-status') == 'REVOKED')
    newtok = next(x for x in dbget(pg)['certs'] if x['student_id'] == S['s2'] and x['status'] == 'valid')['verification_token']
    pg.goto(BASE + 'verify-certificate.html?c=' + newtok); pg.wait_for_selector('.vc-status'); chk('new token is VALID', pg.inner_text('.vc-status') == 'VALID')

    # ---- result correction makes the student ineligible ----
    dbmut(pg, f"d.exres.filter(r=>r.exam_id==='ex1'&&r.student_id==={json.dumps(S['s4'])})[0].passed=false;")
    adm3(pg, aid, 'admin-certificates.html', '#admin-ac:not([hidden])'); pg.wait_for_selector('#ac-lbody tr'); chk('admin sees a "Result changed" flag when a corrected result no longer qualifies', 'Result changed' in pg.locator('#ac-lbody tr').filter(has_text='Dara Bello').inner_text())
    dbmut(pg, f"d.exres.filter(r=>r.exam_id==='ex1'&&r.student_id==={json.dumps(S['s4'])})[0].passed=true;")

    # ---- records page ----
    adm3(pg, aid, 'admin-certificate-records.html', '#admin-cr:not([hidden])'); pg.wait_for_selector('#cr-abody tr')
    at = pg.inner_text('#cr-abody'); chk('audit history lists issue, revoke and reissue with the reason', all(x in at for x in ('Issued', 'Revoked', 'Reissued', 'Issued in error')))
    chk('verification records show real counts', int(pg.inner_text('#cr-checks')) >= 3 and pg.locator('#cr-vbody tr').count() >= 3)
    chk('records never contain the verification token', not re.search(r'[0-9a-f]{64}', pg.inner_text('#admin-cr')))

    # ---- Hall of Fame ----
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + 'hall-of-fame.html'); pg.wait_for_selector('#hf-empty:not([hidden])')
    chk('Hall of Fame empty until published; privacy notice visible', pg.is_visible('#hf-empty') and 'Privacy notice' in pg.inner_text('body'))
    adm3(pg, aid, 'admin-hall-of-fame.html', '#admin-ah:not([hidden])'); pg.wait_for_selector('#ah-body tr')
    h1 = pg.locator('#ah-body tr').filter(has_text='Medical Nursing Final Exam')
    h1.locator('input[type=checkbox]').nth(1).check(); h1.locator('button:has-text("Save")').click(); pg.wait_for_function("document.querySelector('#ah-msg').textContent.indexOf('Switch the Hall')>-1")
    chk('cannot publish without enabling', 'Switch the Hall of Fame on' in pg.inner_text('#ah-msg'))
    h1 = pg.locator('#ah-body tr').filter(has_text='Medical Nursing Final Exam'); h1.locator('input[type=checkbox]').nth(0).check(); h1.locator('input[type=text]').fill('0'); h1.locator('button:has-text("Save")').click(); chk('top N outside 1-100 refused', 'from 1 to 100' in pg.inner_text('#ah-msg'))
    h1.locator('input[type=text]').fill('5'); h1.locator('button:has-text("Save")').click(); pg.wait_for_function("document.querySelector('#ah-msg').textContent.indexOf('PUBLISHED')>-1")
    e1 = dbget(pg)['exams'][0]; chk('Hall of Fame enabled + published, anonymous by default, top 5', e1['hof_enabled'] and e1['hof_published'] and e1['hof_name_mode'] == 'anonymous' and e1['hof_top_n'] == 5)
    pg.locator('#ah-body tr').filter(has_text='Medical Nursing Final Exam').locator('button:has-text("Preview")').click(); pg.wait_for_selector('#ah-pbody tr')
    pv = pg.inner_text('#ah-pbody'); chk('admin preview shows real names (admin only) and public names', 'Amina Yusuf' in pv and 'Student ' in pv and pg.locator('#ah-pbody tr').count() == 3)
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + 'hall-of-fame.html'); pg.wait_for_selector('.hof-card')
    rk = pg.eval_on_selector_all('.hof-card tbody tr td.hof-rank', 'e=>e.map(x=>x.textContent.replace(/[^0-9]/g,""))'); chk('ranks are 1,1,3 (tie shares the rank)', rk == ['1', '1', '3'], str(rk))
    pt = pg.inner_text('#hf-list'); chk('anonymous mode: no real names or e-mail on the public page', not re.search(r'Amina|Bala|Dara|Chidi|@', pt) and len(re.findall(r'Student [0-9A-F]{8}', pt)) == 3)
    chk('failed student and unreleased exam excluded from the public page', 'Upcoming Release Exam' not in pt and pt.count('Medical Nursing Final Exam') == 1)
    chk('public entries show score, programme/department columns', '90 / 100' in pt and 'Department' in pt)
    pg.select_option('#hf-dept', index=1); pg.wait_for_timeout(300); chk('department filter keeps matching rows', pg.locator('.hof-card tbody tr').count() == 3)
    pg.click('#hf-reset'); pg.wait_for_timeout(300); chk('clear filters restores the list', pg.locator('.hof-card tbody tr').count() == 3)
    adm3(pg, aid, 'admin-hall-of-fame.html', '#admin-ah:not([hidden])'); pg.wait_for_selector('#ah-body tr'); h1 = pg.locator('#ah-body tr').filter(has_text='Medical Nursing Final Exam'); h1.locator('select').select_option('full'); h1.locator('button:has-text("Save")').click(); pg.wait_for_function("document.querySelector('#ah-msg').textContent.indexOf('saved')>-1")
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + 'hall-of-fame.html'); pg.wait_for_selector('.hof-card'); chk('full-name mode shows full names', all(n in pg.inner_text('#hf-list') for n in ('Amina Yusuf', 'Bala Garba', 'Dara Bello')) and 'Chidi' not in pg.inner_text('#hf-list'))
    adm3(pg, aid, 'admin-hall-of-fame.html', '#admin-ah:not([hidden])'); pg.wait_for_selector('#ah-body tr'); h1 = pg.locator('#ah-body tr').filter(has_text='Medical Nursing Final Exam'); h1.locator('select').select_option('display'); h1.locator('button:has-text("Save")').click(); pg.wait_for_function("document.querySelector('#ah-msg').textContent.indexOf('saved')>-1")
    h1.locator('button:has-text("Preview")').click(); pg.wait_for_selector('#ah-pbody tr'); pr = pg.locator('#ah-pbody tr').filter(has_text='Amina Yusuf'); pr.locator('input[type=text]').fill('me@mail.com'); pr.locator('button:has-text("Save name")').click(); pg.wait_for_function("document.querySelector('#ah-msg').textContent.indexOf('e-mail')>-1")
    chk('display name with an e-mail address is refused', 'must not contain an e-mail' in pg.inner_text('#ah-msg'))
    pr = pg.locator('#ah-pbody tr').filter(has_text='Amina Yusuf'); pr.locator('input[type=text]').fill('Amina Y.'); pr.locator('button:has-text("Save name")').click(); pg.wait_for_function("document.querySelector('#ah-msg').textContent.indexOf('Saved for')>-1")
    pr = pg.locator('#ah-pbody tr').filter(has_text='Dara Bello'); pr.locator('input[type=checkbox]').check(); pr.locator('button:has-text("Save name")').click(); pg.wait_for_function("document.querySelector('#ah-pbody tr')&&document.querySelectorAll('#ah-pbody tr').length===2")
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + 'hall-of-fame.html'); pg.wait_for_selector('.hof-card'); pt = pg.inner_text('#hf-list')
    chk('display-name mode: approved name shown, others anonymous, hidden student removed', 'Amina Y.' in pt and 'Dara' not in pt and len(re.findall(r'Student [0-9A-F]{8}', pt)) == 1 and pg.locator('.hof-card tbody tr').count() == 2)
    adm3(pg, aid, 'admin-hall-of-fame.html', '#admin-ah:not([hidden])'); pg.wait_for_selector('#ah-body tr'); h1 = pg.locator('#ah-body tr').filter(has_text='Medical Nursing Final Exam'); h1.locator('button:has-text("Unpublish")').click(); pg.wait_for_function("document.querySelector('#ah-msg').textContent.indexOf('not published')>-1")
    pg.evaluate("localStorage.removeItem('sb-mock-auth-token')"); pg.goto(BASE + 'hall-of-fame.html'); pg.wait_for_selector('#hf-empty:not([hidden])'); chk('unpublished Hall of Fame disappears', pg.is_visible('#hf-empty'))
    chk('Hall of Fame never changed any stored score', [x['score'] for x in dbget(pg)['exres'] if x['exam_id'] == 'ex1'] == [90, 90, 40, 80])

    # ---- mobile layout + errors ----
    for page, tok, em, sel in (('verify-certificate.html?c=' + newtok, None, None, '.vc-status'), ('hall-of-fame.html', None, None, '#hf-empty'), ('my-certificates.html', S['s1'], 's1@t.test', '#mycerts:not([hidden])'),
                               ('admin-certificates.html', aid, 'admin@t.test', '#admin-ac:not([hidden])'), ('admin-hall-of-fame.html', aid, 'admin@t.test', '#admin-ah:not([hidden])'), ('admin-certificate-records.html', aid, 'admin@t.test', '#admin-cr:not([hidden])')):
        c2 = ctx(br, 390); p2 = c2.new_page(); e2 = js_errors(p2); p2.goto(BASE + 'login.html'); p2.evaluate("(x)=>localStorage.setItem('mock_db',x)", pg.evaluate("localStorage.getItem('mock_db')"))
        if tok: login_token(p2, tok, em)
        p2.goto(BASE + page); p2.wait_for_selector(sel); p2.wait_for_timeout(500); chk(f'no horizontal scrolling at 390px on {page.split("?")[0]}', not overflow(p2)); errs += e2; c2.close()
    c3 = ctx(br, 390); p3 = c3.new_page(); p3.goto(BASE + 'login.html'); p3.evaluate("(x)=>localStorage.setItem('mock_db',x)", pg.evaluate("localStorage.getItem('mock_db')")); p3.goto(BASE + 'verify-certificate.html?c=' + newtok); p3.wait_for_selector('.vc-status')
    p3.screenshot(path=os.path.join(HERE, 'screenshot-stage3-verify-390.png'), full_page=True)
    chk('verify page buttons meet the mobile tap target size', p3.evaluate("(()=>{const b=document.querySelector('#vc-form button');return b.getBoundingClientRect().height>=44})()"))
    c3.close()
    chk('no JavaScript errors on any Stage 3 page', not errs, str(errs[:3]))
    br.close()
p_ = sum(1 for _, ok, _ in R if ok); print(f'\n{p_}/{len(R)} checks passed'); sys.exit(0 if p_ == len(R) else 1)
