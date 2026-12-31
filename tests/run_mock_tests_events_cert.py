"""
NursePoint Academy - EVENT CERTIFICATE enhancement (0030) BROWSER tests: real Chromium + the real pages, with the Supabase JS client MOCKED (tests/mock-supabase.js)
for auth/session only. Every Event Center database call is routed to a REAL local PostgreSQL (NOT Supabase) that has migrations 0001-0030 applied, so the
database rules (RLS, SECURITY DEFINER, eligibility, cap, rate limit, awards, certificates...) are the real SQL. Realtime is simulated by a mock channel; the
database's own broadcasts (realtime.send) are captured from the local stub and replayed to the pages. Live Supabase Realtime is NOT tested.
Run as root:  python3 tests/run_mock_tests_events_e2e7.py        (SHOTS=/dir for screenshots)
"""
import os, sys, json, re, base64, threading, functools, http.server, datetime
from playwright.sync_api import sync_playwright
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE); sys.path.insert(0, HERE)
import pgbridge as pgb

CHROME = os.environ.get('CHROME_PATH', '/usr/bin/google-chrome'); SHOTS = os.environ.get('SHOTS')
class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8787), functools.partial(Quiet, directory=ROOT)); threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8787/'
MOCK = open(os.path.join(HERE, 'mock-supabase.js')).read()
R = []
def chk(name, cond, detail=''):
    R.append((name, bool(cond), detail)); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else f'  -> {detail}'), flush=True)

A = 'a0000000-0000-0000-0000-00000000000a'; B = 'b0000000-0000-0000-0000-00000000000b'; C = 'c0000000-0000-0000-0000-00000000000c'
G = '91000000-0000-0000-0000-000000000091'
ADM = 'd0000000-0000-0000-0000-0000000000ad'
NAMES = {A: ('a@test.local', 'Student Alpha'), B: ('b@test.local', 'Student Bravo'), C: ('c@test.local', 'Student Charlie'), G: ('g@test.local', 'Student Gamma'), ADM: ('admin@test.local', 'Admin One')}
PAGES = []   # (context, page) so database broadcasts can be replayed to every open page
seen_bc = [0]

def iso(h): return (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=h)).strftime('%Y-%m-%dT%H:%M:%SZ')

def new_ctx(br, uid, w=390, anon=False, rt_disabled=False):
    c = br.new_context(viewport={'width': w, 'height': 800}, has_touch=w < 500, is_mobile=w < 500)
    c.route(re.compile(r'https://cdn\.jsdelivr\.net/.*'), lambda r: r.fulfill(status=200, content_type='application/javascript', body=MOCK))
    c.route(re.compile(r'.*/assets/js/supabase-config\.js$'), lambda r: r.fulfill(status=200, content_type='application/javascript', body="window.NP_SUPABASE={url:'https://mock.supabase.co', publishableKey:'sb_publishable_mockkey'};"))
    c.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.fulfill(status=200, content_type='text/css', body=''))
    c.expose_function('__pgRpc', lambda name, args, me: pgb.rpc(name, args, me if me else None))
    c.add_init_script("window.__mockRt = {channels: [], disabled: %s, tracked: 0, log: []};" % ('true' if rt_disabled else 'false'))
    pg = c.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e) + ' @ ' + (getattr(e,'stack','') or '')[:300].replace(chr(10),' <- ') + ' page=' + pg.url)); pg.on('dialog', lambda d: d.accept(d.default_value or 'Test reason text'))
    pg.errs = errs
    if not anon:
        pg.goto(BASE + 'login.html'); pg.evaluate("NP.client().from('departments').select('*').then(()=>1)"); pg.wait_for_timeout(100)
        email, name = NAMES[uid]; admin = uid == ADM
        pg.evaluate("""([uid,email,name,admin])=>{const d=JSON.parse(localStorage.getItem('mock_db'));d.users.push({id:uid,email,password:'Passw0rdX',confirmed:true,banned:false});
          if(admin) d.admins.push({id:uid,full_name:name,email,is_active:true,created_at:new Date().toISOString()});
          else d.profiles.push({id:uid,full_name:name,email,phone:'08011112222',institution:'Seed College',department_id:'d1',level_of_study:'year-1',account_status:'active',created_at:new Date().toISOString()});
          localStorage.setItem('mock_db',JSON.stringify(d));
          localStorage.setItem('sb-mock-auth-token',JSON.stringify({access_token:'mock-'+uid,expires_at:Math.floor(Date.now()/1000)+3600,user:{id:uid,email}}))}""", [uid, email, name, admin])
    PAGES.append(pg)
    return c, pg

def pump():
    """replay new database broadcasts (realtime.send) to every open page, like Supabase Realtime would"""
    n = seen_bc[0]
    out = pgb.q(f"select coalesce(jsonb_agg(jsonb_build_object('p', payload) order by ctid), '[]') from (select payload, ctid from realtime.messages where extension = 'broadcast' order by ctid offset {n}) x")
    rows = json.loads(out); seen_bc[0] += len(rows)
    for r in rows:
        p = r['p']; ev = p.get('_event')
        for pg in PAGES:
            try: pg.evaluate("([e,p])=>window.__mockRt&&window.__mockRt.emit&&window.__mockRt.emit(e,p)", [ev, p])
            except Exception: pass
    return len(rows)

def overflow(pg): return pg.evaluate("document.documentElement.scrollWidth > document.documentElement.clientWidth + 1")
def small_targets(pg, scope='body'):
    return pg.evaluate("""(s)=>[...document.querySelectorAll(s+' button, '+s+' a.btn, '+s+' select, '+s+' input:not([type=hidden]):not([type=radio]):not([type=checkbox])')].filter(e=>{const r=e.getBoundingClientRect();return r.width>0&&r.height>0&&r.height<43.5}).map(e=>(e.textContent||e.placeholder||e.id||e.tagName).trim().slice(0,30))""", scope)
def txt(pg, sel='body'): return pg.inner_text(sel)
def shot(pg, name):
    if SHOTS: os.makedirs(SHOTS, exist_ok=True); pg.screenshot(path=os.path.join(SHOTS, name + '.png'), full_page=True)
def click_text(pg, text, sel='button'):
    pg.locator(sel, has_text=text).first.click()
def wait_txt(pg, text, sel='body', t=6000):
    try: pg.wait_for_function("([s,x])=>document.querySelector(s)&&document.querySelector(s).innerText.includes(x)", arg=[sel, text], timeout=t); return True
    except Exception: return False
def mk_event(title, **kw):
    p = dict(title=title, starts_at=iso(1), ends_at=iso(3), participant_cap=150); p.update(kw)
    r = pgb.rpc('admin_save_event', {'p': p}, ADM); assert not r['error'], r; return r['data']
def adm(fn, **a):
    r = pgb.rpc(fn, a, ADM); assert not r['error'], (fn, r); return r['data']
def stu(uid, fn, **a): return pgb.rpc(fn, a, uid)

def main():
    pgb.start(); print('local PostgreSQL ready (migrations 0001-0030 loaded)', flush=True)
    PNG = os.path.join(ROOT, 'tests', 'fixtures', 'signature.png')
    png_b64 = base64.b64encode(open(PNG, 'rb').read()).decode()
    with sync_playwright() as p:
        br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])
        ev = mk_event('Certificate Ceremony'); adm('admin_start_event', p_event=ev)
        for u in (A, B, C): stu(u, 'event_register', p_event=ev); stu(u, 'event_check_in', p_event=ev)
        # Student C's certificate is approved BEFORE the signature exists (a "historical" certificate)
        adm('admin_event_prepare_certificates', p_event=ev, p_source='one', p_student=C, p_achievement='Certificate of Participation'); adm('admin_event_approve_certificates', p_event=ev)
        cid_c = pgb.q(f"select id from public.event_certificates where student_id='{C}'"); tok_c = pgb.q(f"select verification_token from public.event_certificates where student_id='{C}'")
        before = pgb.q("select md5(string_agg(id::text||certificate_no||verification_token||student_name||status, ',' order by id)) from public.event_certificates")

        # ---- signature management through the real admin page
        cM, pm = new_ctx(br, ADM, w=1100); pm.goto(BASE + 'admin-event-center.html'); pm.wait_for_function("!document.getElementById('admin-ec').hidden", timeout=8000); pm.wait_for_timeout(1500); pm.click('#tab-activity'); pm.wait_for_selector('#sig-card', timeout=8000)
        pm.evaluate("document.getElementById('sig-card').open = true")
        pm.set_input_files('#sig-file', PNG); chk('S1 admin sees a preview of the chosen PNG', pm.locator('#sig-preview img').count() == 1)
        pm.click('#sig-save'); pm.wait_for_timeout(800)
        row = pgb.q("select signer_name||'|'||signer_title||'|'||char_length(png_base64) from public.event_signature")
        chk('S2 admin saved the signature (name, title, image stored)', row.startswith('Abdulhakim Mansur|Administrator, NURSEPOINT ACADEMY|'), row)
        chk('S3 stored image is the uploaded PNG, byte for byte', pgb.q("select png_base64 from public.event_signature") == png_b64)
        chk('S4 nothing was changed on existing certificates', pgb.q("select md5(string_agg(id::text||certificate_no||verification_token||student_name||status, ',' order by id)) from public.event_certificates") == before)
        chk('S5 admin page has no console errors', not pm.errs, pm.errs)
        shot(pm, 'sig_admin_desktop')
        # a student has no way in
        cS, ps = new_ctx(br, A); ps.goto(BASE + 'admin-event-center.html'); ps.wait_for_timeout(1500)
        chk('S6 a student cannot reach signature management', ps.locator('#sig-card:visible').count() == 0)
        chk('S7 database refuses a student saving a signature', stu(A, 'admin_set_event_signature', p_png=png_b64, p_name='X Y', p_title='Boss')['error'] is not None)

        # ---- new certificates for A (1st) and B (2nd), approved AFTER the signature
        adm('admin_event_prepare_certificates', p_event=ev, p_source='one', p_student=A, p_achievement='First Position: Anatomy Examination')
        adm('admin_event_prepare_certificates', p_event=ev, p_source='one', p_student=B, p_achievement='Second Position: Anatomy Examination')
        adm('admin_event_approve_certificates', p_event=ev)
        cid_a = pgb.q(f"select id from public.event_certificates where student_id='{A}'"); cid_b = pgb.q(f"select id from public.event_certificates where student_id='{B}'")

        # ---- Event Room display + owner-only buttons (390px Android-sized)
        cA, pa = new_ctx(br, A); pa.goto(f'{BASE}event-details.html?id={ev}'); wait_txt(pa, 'You are in the live room.'); pa.wait_for_selector('.ec-cert-fig img', timeout=8000); pa.wait_for_timeout(800)
        chk('R1 room shows all three full certificates as pictures', pa.locator('.ec-cert-fig img').count() == 3)
        chk('R2 images are real rendered certificates (loaded, wide, not tiny)', pa.evaluate("[...document.querySelectorAll('.ec-cert-fig img')].every(i=>i.complete&&i.naturalWidth===1170&&i.naturalHeight>800)"))
        t = txt(pa, '.ec-certs'); chk('R3 captions: names, achievements and certificate numbers visible', 'Student Alpha (you)' in t and 'Student Bravo' in t and 'First Position' in t and 'NPE-' in t, t[:300])
        chk('R4 the basic "Certificate:" award card is no longer shown', 'Certificate: ' not in txt(pa, '#er-awards, .ec-grid') if pa.locator('.ec-grid').count() else True)
        chk('R5 owner sees Download PDF and Print on exactly one certificate (own)', pa.locator('.ec-cert-fig button', has_text='Download PDF').count() == 1 and pa.locator('.ec-cert-fig button', has_text='Print').count() == 1)
        chk('R6 the buttons belong to the owner\'s figure', pa.locator('.ec-cert-fig.mine button').count() == 2)
        chk('R7 no horizontal overflow at 390px', not overflow(pa)); shot(pa, 'cert_room_390_owner')
        with pa.expect_download(timeout=15000) as d: pa.locator('.ec-cert-fig.mine button', has_text='Download PDF').click()
        f = d.value.path(); data = open(f, 'rb').read()
        chk('R8 official PDF downloads (valid PDF, > 20 KB)', data[:5] == b'%PDF-' and len(data) > 20000, len(data))
        chk('R9 the official download was audited once', pgb.q("select count(*) from public.event_audit_log where action='certificate_official_access'") == '1')
        cB, pb = new_ctx(br, B); pb.goto(f'{BASE}event-details.html?id={ev}'); wait_txt(pb, 'You are in the live room.'); pb.wait_for_selector('.ec-cert-fig img', timeout=8000)
        chk('R10 student B sees certificate A, but A\'s figure has NO buttons', pb.locator('.ec-cert-fig:not(.mine) button').count() == 0 and pb.locator('.ec-cert-fig.mine button').count() == 2)
        chk('R11 B has no way to see A\'s certificate id in the page', cid_a not in pb.content())
        r1 = stu(B, 'event_certificate_official', p_cert=cid_a); chk('R12 direct API: B asking for A\'s official certificate is refused (not found)', r1['error'] and 'certificate_not_found' in r1['error']['message'], r1)
        r2 = stu(B, 'event_certificate_official', p_cert=str(cid_a)[:-1] + ('0' if str(cid_a)[-1] != '0' else '1')); chk('R13 modified id: same refusal', r2['error'] and 'certificate_not_found' in r2['error']['message'])
        r3 = pgb.rpc('event_certificate_official', {'p_cert': cid_a}, None); chk('R14 anonymous caller refused', r3['error'] is not None)
        r4 = pgb.rpc('event_certificate_official', {'p_cert': cid_a}, ADM); chk('R15 administrator account is refused too', r4['error'] is not None)
        r5 = pgb.rpc('event_room_certificates', {'p_event': ev}, None); chk('R16 anonymous cannot list room certificates', r5['error'] is not None)
        chk('R17 B can call official only for own certificate', stu(B, 'event_certificate_official', p_cert=cid_b)['error'] is None)
        cG, pg_ = new_ctx(br, G); pg_.goto(f'{BASE}event-details.html?id={ev}'); pg_.wait_for_timeout(1500)
        chk('R18 an unregistered student sees no certificates and no buttons', pg_.locator('.ec-cert-fig').count() == 0 and pg_.locator('button', has_text='Download PDF').count() == 0)

        # ---- rendering: signature, layout, transparency, historical rule
        res = pa.evaluate("""async ([c, token])=>{
          const sig = await NP.getEventSignature(NP.client());
          const mk = (approved)=>({student_name:'Student Alpha', achievement:'First Position: Anatomy Examination', event_title:'Certificate Ceremony', event_date:new Date().toISOString(), certificate_no:'NPE-2026-0123456789', verification_token:token, approved_at:approved});
          const withS = await NP.eventCertCanvas(mk(new Date().toISOString()), sig), old = await NP.eventCertCanvas(mk('2020-01-01T00:00:00Z'), sig), none = await NP.eventCertCanvas(mk(new Date().toISOString()), {configured:false});
          const ink=(cv,x0,y0,x1,y1)=>{const d=cv.getContext('2d').getImageData(x0,y0,x1-x0,y1-y0).data;let n=0;for(let i=0;i<d.length;i+=4){if(d[i]<40&&d[i+1]<40&&d[i+2]>170)n++;}return n;};
          const same=(a,b,x0,y0,x1,y1)=>{const p=a.getContext('2d').getImageData(x0,y0,x1-x0,y1-y0).data,q=b.getContext('2d').getImageData(x0,y0,x1-x0,y1-y0).data;for(let i=0;i<p.length;i++)if(p[i]!==q[i])return false;return true;};
          return {configured:sig.configured, applies:NP.eventSigApplies(mk(new Date().toISOString()),sig), appliesOld:NP.eventSigApplies(mk('2020-01-01T00:00:00Z'),sig),
            inkSig:ink(withS,240,1180,790,1390), inkOld:ink(old,240,1180,790,1390), inkNone:ink(none,240,1180,790,1390), inkQr:ink(withS,1700,1100,2250,1500), inkMid:ink(withS,820,1330,1520,1500), inkTop:ink(withS,0,0,2339,1150),
            qrSame:same(withS,none,1700,1000,2339,1654), midSame:same(withS,none,820,1330,1700,1500), topSame:same(withS,none,0,0,2339,1170), w:withS.width, h:withS.height};
        }""", [None, 'a'*64])
        chk('G1 signature config reaches the page', res['configured'] and res['applies'])
        chk('G2 signature is drawn (blue ink in the signature area)', res['inkSig'] > 4000, res['inkSig'])
        chk('G3 certificates approved before the effective date do not get the signature (historical rule)', (not res['appliesOld']) and res['inkOld'] == 0 and res['inkNone'] == 0, res)
        chk('G4 signature never touches QR area, certificate number or the rest of the certificate', res['qrSame'] and res['midSame'] and res['topSame'] and res['inkQr'] == 0 and res['inkMid'] == 0 and res['inkTop'] == 0, res)
        chk('G5 canvas size is unchanged (2339 x 1654)', res['w'] == 2339 and res['h'] == 1654)
        shot_cv = pa.evaluate("""async ()=>{const sig=await NP.getEventSignature(NP.client());const c=await NP.eventCertCanvas({student_name:'Student Alpha',achievement:'First Position: Anatomy Examination',event_title:'Certificate Ceremony',event_date:new Date().toISOString(),certificate_no:'NPE-2026-0123456789',verification_token:'b'.repeat(64),approved_at:new Date().toISOString()},sig);return c.toDataURL('image/png')}""")
        os.makedirs('/tmp/certshots', exist_ok=True); open('/tmp/certshots/certificate_with_signature.png', 'wb').write(base64.b64decode(shot_cv.split(',')[1]))
        # QR still scans to the verification link: the token of the real certificate verifies publicly
        tok_a = pgb.q(f"select verification_token from public.event_certificates where student_id='{A}'")
        v = pgb.rpc('verify_event_certificate', {'p_token': tok_a}, None)['data']
        chk('Q1 public QR verification: valid, only public fields', v['status'] == 'valid' and set(v.keys()) <= {'status','certificate_no','student_name','event_title','achievement','event_date','issued_at'}, v)
        chk('Q2 historical certificate still verifies with the same token and number', pgb.rpc('verify_event_certificate', {'p_token': tok_c}, None)['data']['status'] == 'valid')
        chk('Q3 invalid token still invalid', pgb.rpc('verify_event_certificate', {'p_token': 'f' * 64}, None)['data']['status'] == 'invalid')
        # ---- My Certificates regression
        pa.goto(BASE + 'my-event-certificates.html'); pa.wait_for_selector('#me-certs .cert-card', timeout=8000)
        chk('M1 My Certificates lists A\'s own certificate only', pa.locator('#me-certs .cert-card').count() == 1 and 'First Position' in txt(pa, '#me-certs'))
        click_text(pa, 'View certificate'); pa.wait_for_selector('#me-preview img', timeout=8000)
        chk('M2 preview image shown', pa.locator('#me-preview img').count() == 1)
        with pa.expect_download(timeout=15000) as d2: pa.click('#me-pdf')
        chk('M3 My Certificates PDF download works (official function)', open(d2.value.path(), 'rb').read(8)[:5] == b'%PDF-')
        n0 = pa.evaluate("0"); pa.evaluate("window.__printed=0; window.__st=[];NP.printCert=function(){window.__printed++;window.__st.push(new Error().stack.split('\\n').slice(1,4).join('|'))};0"); pa.click('#me-print'); pa.wait_for_function('window.__printed>0', timeout=8000); pa.wait_for_timeout(2500)
        chk('M4 print goes through the official function and prints', pa.evaluate("window.__printed") == 1, pa.evaluate("window.__st"))
        chk('M5 mobile: no overflow on My Certificates', not overflow(pa)); shot(pa, 'cert_mycerts_390')
        pb.goto(BASE + 'my-event-certificates.html'); pb.wait_for_selector('#me-certs .cert-card', timeout=8000)
        chk('M6 B sees only B\'s own certificate', pb.locator('#me-certs .cert-card').count() == 1 and 'Second Position' in txt(pb, '#me-certs') and 'First Position' not in txt(pb, '#me-certs'))
        # ---- verification page + no leaks
        cV = br.new_context(viewport={'width': 390, 'height': 800}); cV.route(re.compile(r'https://cdn\.jsdelivr\.net/.*'), lambda r: r.fulfill(status=200, content_type='application/javascript', body=MOCK))
        cV.route(re.compile(r'.*/assets/js/supabase-config\.js$'), lambda r: r.fulfill(status=200, content_type='application/javascript', body="window.NP_SUPABASE={url:'https://mock.supabase.co', publishableKey:'sb_publishable_mockkey'};"))
        cV.expose_function('__pgRpc', lambda name, args, me: pgb.rpc(name, args, me if me else None))
        pv = cV.new_page(); pv.goto(f'{BASE}verify-event-certificate.html?c={tok_a}'); wait_txt(pv, 'VALID')
        chk('V1 verification page shows VALID, name and number, no e-mail/phone', 'VALID' in txt(pv, '#ve-result') and 'Student Alpha' in txt(pv, '#ve-result') and '@' not in txt(pv, '#ve-result') and '0801' not in txt(pv, '#ve-result') and 'test.local' not in pv.content(), txt(pv, '#ve-result')); shot(pv, 'cert_verify_390')
        # ---- revoke: disappears from the room and loses official access
        adm('admin_event_revoke_certificate', p_cert=cid_b, p_reason='Test revoke reason')
        pb.goto(f'{BASE}event-details.html?id={ev}'); wait_txt(pb, 'You are in the live room.'); pb.wait_for_timeout(1500)
        chk('X1 revoked certificate is gone from the room and from official access', pb.locator('.ec-cert-fig').count() == 2 and stu(B, 'event_certificate_official', p_cert=cid_b)['error'] is not None)
        # ---- ended-event room
        adm('admin_end_event', p_event=ev); adm('admin_set_event_history', p_event=ev, p_published=True, p_note='done')
        pa.goto(f'{BASE}event-details.html?id={ev}'); wait_txt(pa, 'Event record'); pa.wait_for_selector('.ec-cert-fig img', timeout=8000)
        chk('E1 ended event record also shows the full certificates, owner keeps the buttons', pa.locator('.ec-cert-fig img').count() == 2 and pa.locator('.ec-cert-fig.mine button').count() == 2)
        chk('E2 no console errors on any student page', not pa.errs and not pb.errs, (pa.errs, pb.errs))
        # ---- 360px
        c3, p3 = new_ctx(br, A, w=360); p3.goto(f'{BASE}event-details.html?id={ev}'); wait_txt(p3, 'Event record'); p3.wait_for_selector('.ec-cert-fig img', timeout=8000)
        chk('E3 360px Android width: no overflow, images fit', not overflow(p3) and p3.evaluate("[...document.querySelectorAll('.ec-cert-fig img')].every(i=>i.getBoundingClientRect().right<=360)")); shot(p3, 'cert_room_360')
        chk('E4 touch targets of the owner buttons are at least 36px tall', all(h >= 36 for h in p3.evaluate("[...document.querySelectorAll('.ec-cert-fig button')].map(b=>b.getBoundingClientRect().height)")))
        br.close()
    bad = [r for r in R if not r[1]]; print(f'\n{len(R)-len(bad)}/{len(R)} passed'); sys.exit(1 if bad else 0)

main()
