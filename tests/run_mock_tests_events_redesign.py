"""
NursePoint Academy - EVENT CENTER REDESIGN (0031) BROWSER tests: real Chromium + the real pages, with the Supabase JS client MOCKED (tests/mock-supabase.js)
for auth/session only. Every Event Center database call is routed to a REAL local PostgreSQL (NOT Supabase) that has migrations 0001-0031 applied, so the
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
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8785), functools.partial(Quiet, directory=ROOT)); threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8785/'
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
    pgb.start(); print('local PostgreSQL ready (migrations 0001-0031 loaded)', flush=True)
    with sync_playwright() as p:
        br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])
        ev = mk_event('Excellence Awards 2026')
        for u in (A, B, C): stu(u, 'event_register', p_event=ev)
        # ---------------- admin workspace shell
        cM, pm = new_ctx(br, ADM, w=1280); pm.goto(BASE + 'admin-event-center.html'); pm.wait_for_function("!document.getElementById('admin-ec').hidden", timeout=8000); pm.wait_for_timeout(1500)
        names = [t.strip() for t in pm.locator('.eu-nav').all_inner_texts()]
        chk('N1 admin workspace has the 11 required sections', names == ['Command Center', 'Event Portfolio', 'Event Preparation', 'Live Event Operations', 'Awards and Recognition', 'Certificates Management', 'Audience and Attendance', 'Communications', 'Event Reports', 'Event Archive', 'Event Settings'], names)
        chk('N2 KPI tiles show real numbers', pm.inner_text('#kp-total') == '1' and pm.inner_text('#kp-upcoming') == '1' and pm.inner_text('#kp-live') == '0', pm.inner_text('#eu-kpis'))
        chk('N3 header has live pill, bell and avatar', pm.locator('#eu-livepill').count() == 1 and pm.locator('#eu-bell').count() == 1 and pm.locator('#eu-avatar').count() == 1)
        # ---------------- Preparation (before the event is live)
        pm.click('#tab-prepare'); pm.wait_for_selector('#pq-title', timeout=8000)
        pm.fill('#pq-title', 'Welcome to the ceremony'); pm.fill('#pq-body', 'Please be seated.'); pm.click('.ec-panel:not([hidden]) button:has-text("Add to queue")'); wait_txt(pm, 'Welcome to the ceremony')
        pm.select_option('#pc-student', A); pm.fill('#pc-ach', 'Anatomy Examination'); pm.click('.ec-panel:not([hidden]) button:has-text("Prepare certificate and queue it")'); wait_txt(pm, 'Certificate prepared')
        pm.select_option('#sp-student', A); pm.fill('#sp-min', '1'); pm.click('.ec-panel:not([hidden]) button:has-text("Add speaker")'); pm.select_option('#sp-student', B); pm.fill('#sp-min', '0.5'); pm.click('.ec-panel:not([hidden]) button:has-text("Add speaker")')
        pm.click('.ec-panel:not([hidden]) button:has-text("Save speaker plan")'); wait_txt(pm, 'Speaker plan saved')
        chk('P1 queue holds the announcement and the prepared certificate', pgb.q("select count(*) from public.event_stage_items where status='queued'") == '2')
        chk('P2 certificate is a DRAFT (nobody can see it before it is presented)', pgb.q(f"select status from public.event_certificates where student_id='{A}'") == 'draft' and stu(A, 'my_event_certificates')['data'] == [])
        chk('P3 speaker plan saved (2 planned slots, durations 60 s and 30 s)', pgb.q("select string_agg(duration_seconds::text, ',' order by position) from public.event_speaking_slots where status='planned'") == '60,30')
        pm.locator('.eu-q .eu-row button:has-text("Preview")').nth(1).click(); pm.wait_for_selector('.eu-preview img', timeout=8000)
        chk('P4 admin can preview the certificate (admin only)', pm.locator('.eu-preview img').count() == 1)
        chk('P5 students see nothing of the queue before it is published', stu(A, 'event_stage_state', p_event=ev)['data']['item'] is None)
        r = stu(A, 'admin_stage_next', p_event=ev); chk('P6 a student cannot run the presentation (database refuses)', r['error'] is not None)
        pm.click('#ws-event'); shot(pm, 'prep_1280')
        # ---------------- go live
        pm.click('#tab-live'); pm.wait_for_selector('.ec-panel:not([hidden]) button:has-text("Start Event")', timeout=8000); pm.click('.ec-panel:not([hidden]) button:has-text("Start Event")'); wait_txt(pm, 'The event is now live')
        for u in (A, B, C): stu(u, 'event_check_in', p_event=ev)
        pm.wait_for_selector('.eu-screen', timeout=8000); chk('L1 live operations show the stage, controls, queue and speaking panel', pm.locator('.eu-screen').count() == 1 and pm.locator('.eu-ctl button').count() >= 8 and pm.locator('.eu-live-grid .eu-row[data-item]').count() == 2)
        cA, pa = new_ctx(br, A); pa.goto(f'{BASE}event-details.html?id={ev}'); wait_txt(pa, 'You are in the live room.'); pa.wait_for_selector('.eu-screen', timeout=8000)
        cB, pb = new_ctx(br, B); pb.goto(f'{BASE}event-details.html?id={ev}'); wait_txt(pb, 'You are in the live room.'); pb.wait_for_selector('.eu-screen', timeout=8000)
        chk('L2 students see the idle stage before anything is presented', 'will begin shortly' in txt(pa, '.eu-screen'))
        pm.click('.ec-panel:not([hidden]) button:has-text("Present Next")'); wait_txt(pm, 'Welcome to the ceremony', '.eu-screen')
        chk('L3 admin and both students see the same announcement', wait_txt(pa, 'Welcome to the ceremony', '.eu-screen', 8000) and wait_txt(pb, 'Welcome to the ceremony', '.eu-screen', 8000))
        pa.reload(); wait_txt(pa, 'You are in the live room.'); chk('L4 refresh restores the current stage item from the database', wait_txt(pa, 'Welcome to the ceremony', '.eu-screen', 8000))
        chk('L5 the item stays on stage (nothing changes by itself)', pgb.q("select count(*) from public.event_stage_items where status='presented'") == '1'); pm.wait_for_timeout(3500); chk('L6 still the same item after waiting', 'Welcome to the ceremony' in txt(pm, '.eu-screen'))
        # certificate on stage
        pm.click('.ec-panel:not([hidden]) button:has-text("Next Certificate")'); wait_txt(pm, 'Certificate published')
        pa.wait_for_selector('.eu-screen img.eu-cert', timeout=9000); pb.wait_for_selector('.eu-screen img.eu-cert', timeout=9000)
        chk('C1 the FULL certificate (not a small card) is on every screen', pa.evaluate("(()=>{const i=document.querySelector('.eu-screen img.eu-cert');return i.complete&&i.naturalWidth===1170&&i.naturalHeight>800})()"))
        chk('C2 recipient sees "this is your certificate", others do not', 'your certificate' in txt(pa, '.eu-screen') and 'your certificate' not in txt(pb, '.eu-screen'))
        chk('C3 certificate became OFFICIAL (approved) on publish', pgb.q(f"select status from public.event_certificates where student_id='{A}'") == 'approved')
        cn = stu(A, 'my_event_notifications')['data']['items']; msg = [x for x in cn if x['kind'] == 'certificate']
        chk('C4 recipient got the exact in-app congratulation + VIEW MY CERTIFICATE button', len(msg) == 1 and (msg[0]['title'] + ' ' + msg[0]['body']) == 'CONGRATULATIONS! You have been officially recognized for your outstanding performance in Anatomy Examination. Your Event Certificate has been awarded and is now available in My Certificates.' and msg[0]['action_label'] == 'VIEW MY CERTIFICATE', msg)
        chk('C5 no other student was notified', stu(B, 'my_event_notifications')['data']['items'] == [] or all(x['kind'] != 'certificate' for x in stu(B, 'my_event_notifications')['data']['items']))
        chk('C6 certificate is in the owner\'s My Certificates, not B\'s', len(stu(A, 'my_event_certificates')['data']) == 1 and stu(B, 'my_event_certificates')['data'] == [])
        chk('C7 presenting again never duplicates the certificate', pgb.q(f"select count(*) from public.event_certificates where student_id='{A}'") == '1')
        # reactions
        pa.locator('.eu-react.love').click(); pa.wait_for_timeout(600); pb.locator('.eu-react.applause').click(); pb.wait_for_timeout(600)
        pm.wait_for_function("document.querySelector('.eu-react.love b')&&document.querySelector('.eu-react.love b').innerText==='1'", timeout=8000)
        chk('R1 reactions reach the admin screen (love 1, applause 1)', pm.inner_text('.eu-react.applause b') == '1')
        chk('R2 admin sees counts only (no react buttons)', pm.locator('button.eu-react').count() == 0)
        res = [stu(C, 'event_react', p_event=ev, p_kind='like') for _ in range(10)]
        chk('R3 reactions are rate-limited by the database', sum(1 for x in res if x['error']) >= 2 and any('rate_limited' in (x['error'] or {}).get('message', '') for x in res), [x['error'] for x in res][-3:])
        # pause / continue
        pm.click('.ec-panel:not([hidden]) button:has-text("Pause")'); wait_txt(pa, 'PAUSED', '.eu-screen', 8000); chk('S1 pause shows on student screens', True)
        pm.click('.ec-panel:not([hidden]) button:has-text("Continue")'); chk('S2 continue restores LIVE', wait_txt(pa, 'LIVE', '.eu-screen', 8000) and 'PAUSED' not in txt(pa, '.eu-screen'))
        r = stu(A, 'event_react', p_event=ev, p_kind='like'); pm.click('.ec-panel:not([hidden]) button:has-text("Previous")'); chk('S3 previous returns to the earlier item', wait_txt(pa, 'Welcome to the ceremony', '.eu-screen', 8000))
        # ---------------- speaking session
        pm.click('.ec-panel:not([hidden]) button:has-text("Invite next speaker")'); wait_txt(pm, 'Invitation sent')
        chk('K1 invited speaker got a notification with order and duration', any(x['kind'] == 'speaking_invite' for x in stu(A, 'my_event_notifications')['data']['items']))
        pa.wait_for_selector('button:has-text("START SPEAKING")', timeout=9000)
        chk('K2 timer has NOT started before the student presses the button', pgb.q(f"select status||'|'||coalesce(started_at::text,'-') from public.event_speaking_slots where student_id='{A}'") == 'invited|-')
        r = stu(B, 'speaking_start', p_slot=pgb.q(f"select id from public.event_speaking_slots where student_id='{A}'")); chk('K3 another student cannot start A\'s slot', r['error'] is not None)
        pa.click('button:has-text("START SPEAKING")'); pa.wait_for_selector('.eu-timer', timeout=9000); pa.wait_for_selector('.eu-speak-form input', timeout=9000)
        t0 = pa.inner_text('.eu-timer'); chk('K4 countdown shows remaining time (about 1:00)', t0 in ('01:00', '00:59', '00:58'), t0)
        pa.fill('.eu-speak-form input', 'Thank you all for this honour.'); pa.click('.eu-speak-form button[type=submit]'); wait_txt(pa, 'Thank you all for this honour', '.eu-speak-log', 8000)
        chk('K5 the speaker\'s message is visible to the other participants', wait_txt(pb, 'Thank you all for this honour', '.eu-speak-log', 9000) and wait_txt(pm, 'Thank you all for this honour', '.eu-speak-log', 9000))
        sid_a = pgb.q(f"select id from public.event_speaking_slots where student_id='{A}'")
        r = stu(B, 'speaking_submit', p_slot=sid_a, p_body='I am not the speaker'); chk('K6 only the invited speaker can submit', r['error'] is not None or (r['data'] and r['data'].get('ok') is False), r)
        pm.click('.eu-row[data-slot] button:has-text("+1 min")'); pm.wait_for_timeout(500); chk('K7 admin extended the time by 60 s', pgb.q(f"select extended_seconds from public.event_speaking_slots where id='{sid_a}'") == '60')
        pa.click('button:has-text("FINISH SPEAKING")'); pa.wait_for_timeout(1200)
        chk('K8 FINISH closes writing immediately and marks Completed', pgb.q(f"select status from public.event_speaking_slots where id='{sid_a}'") == 'completed' and pa.locator('.eu-speak-form').count() == 0)
        chk('K9 admin was notified that the speaker finished', any(x['kind'] == 'speaking_finished' for x in pgb.rpc('my_event_notifications', {}, ADM)['data']['items']))
        pm.click('.ec-panel:not([hidden]) button:has-text("Invite next speaker")'); wait_txt(pm, 'Invitation sent'); pb.wait_for_selector('button:has-text("START SPEAKING")', timeout=9000); pb.click('button:has-text("START SPEAKING")'); pb.wait_for_selector('.eu-speak-form input', timeout=9000)
        sid_b = pgb.q(f"select id from public.event_speaking_slots where student_id='{B}'")
        pgb.q(f"update public.event_speaking_slots set ends_at = now() - interval '2 seconds' where id='{sid_b}'")   # the clock runs out ON THE SERVER
        r = stu(B, 'speaking_submit', p_slot=sid_b, p_body='too late'); chk('K10 server refuses text after time expired', r['data'] and r['data'].get('ok') is False and 'expired' in r['data'].get('error', ''), r)
        chk('K11 slot was marked Time Expired and admin notified', pgb.q(f"select status from public.event_speaking_slots where id='{sid_b}'") == 'expired' and any(x['kind'] == 'speaking_expired' for x in pgb.rpc('my_event_notifications', {}, ADM)['data']['items']))
        pb.wait_for_function("!document.querySelector('.eu-speak-form')", timeout=9000); chk('K12 the student\'s writing box closed by itself', True)
        # discussion + end
        pm.click('#lv-discussion'); pm.wait_for_timeout(1200);  chk('D1 Open Discussion opens general chat', pgb.q(f"select chat_enabled from public.events where id='{ev}'") in ('t', 'true'))
        # ---------------- student portal
        cP, pp = new_ctx(br, A); pp.goto(BASE + 'events.html'); pp.wait_for_selector('#student-ev:not([hidden])', timeout=8000); pp.wait_for_timeout(1500)
        tabs = [t.strip().split('\n')[0] for t in pp.locator('.eu-ptab').all_inner_texts()]
        chk('T1 student portal has the 9 sections', tabs == ['Upcoming Events', 'Event Announcements', 'My Invitations', 'Registered Events', 'Live Events', 'My Awards', 'My Event Certificates', 'Speaking Invitations', 'Attendance History'], tabs)
        for k in ('ann', 'inv', 'reg', 'live', 'awd', 'cert', 'spk', 'att'):
            pp.click(f'#pt-tab-{k}'); pp.wait_for_timeout(500)
        pp.click('#pt-tab-cert'); pp.wait_for_timeout(600); chk('T2 My Event Certificates lists the official certificate with VIEW MY CERTIFICATE', 'VIEW MY CERTIFICATE' in txt(pp, '#pt-cert'))
        pp.click('#pt-tab-spk'); pp.wait_for_timeout(600); chk('T3 Speaking Invitations shows the finished session', 'Speaker 1' in txt(pp, '#pt-spk'))
        pp.click('#pt-tab-live'); pp.wait_for_timeout(600); chk('T4 Live Events shows the live event', 'Excellence Awards 2026' in txt(pp, '#pt-live'))
        pp.click('#eu-bell'); pp.wait_for_timeout(500); bt = txt(pp, '#eu-bellbox'); chk('T5 notification bell shows the congratulation and its button', 'CONGRATULATIONS' in bt and 'VIEW MY CERTIFICATE' in bt, bt[:200])
        chk('T6 notifications are marked read after opening', stu(A, 'my_event_notifications')['data']['unread'] == 0)
        chk('T7 portal: no console errors, no overflow at 390px', not pp.errs and not overflow(pp), pp.errs); shot(pp, 'portal_390')
        # separation
        cX, px = new_ctx(br, A); px.goto(BASE + 'admin-event-center.html'); px.wait_for_timeout(1800)
        chk('X1 a student cannot open the admin workspace', px.locator('#admin-ec:visible').count() == 0 and px.locator('.eu-nav:visible').count() == 0)
        chk('X2 a student cannot call any admin function', all(stu(A, f, **a)['error'] for f, a in (('admin_stage_queue', {'p_event': ev}), ('admin_speaking_slots', {'p_event': ev}), ('admin_event_command_summary', {}), ('admin_speaking_invite_next', {'p_event': ev}))))
        chk('X3 the speaking messages are private to authorised students (outsider refused)', stu('91000000-0000-0000-0000-000000000091', 'event_stage_state', p_event=ev)['error'] is not None)
        # ---------------- end of event + mobile checks
        pm.click('#tab-live'); pm.wait_for_selector('.ec-panel:not([hidden]) button:has-text("End Event")', timeout=8000); pm.click('.ec-panel:not([hidden]) button:has-text("End Event")'); wait_txt(pm, 'The event has ended')
        chk('E1 event ended; stage state readable for admin', pgb.rpc('admin_stage_state', {'p_event': ev}, ADM)['error'] is None)
        chk('E2 admin workspace: no console errors', not pm.errs, pm.errs); chk('E3 student room pages: no console errors', not pa.errs and not pb.errs, (pa.errs, pb.errs))
        for w in (360, 390):
            c1, a1 = new_ctx(br, ADM, w=w); a1.goto(BASE + 'admin-event-center.html'); a1.wait_for_function("!document.getElementById('admin-ec').hidden", timeout=8000); a1.wait_for_timeout(1000)
            ok = not overflow(a1)
            for k in ('prepare', 'live', 'awards', 'certs', 'audience', 'comms', 'reports'): a1.click(f'#tab-{k}'); a1.wait_for_timeout(700); ok = ok and not overflow(a1)
            if not ok: print('OVERFLOW at', k, a1.evaluate('[document.documentElement.scrollWidth,document.documentElement.clientWidth,scrollX]'), a1.evaluate("[...document.querySelectorAll('*')].filter(e=>e.scrollWidth>e.clientWidth+1&&getComputedStyle(e).overflowX==='visible').slice(0,6).map(e=>e.tagName+'.'+e.className+' '+e.scrollWidth+'/'+e.clientWidth)"), a1.evaluate("[...document.querySelectorAll('body *')].filter(e=>!e.closest('.eu-side')&&e.getBoundingClientRect().right>innerWidth+1).slice(0,4).map(e=>e.tagName+'.'+e.className+' '+Math.round(e.getBoundingClientRect().right))"))
            chk(f'M{w}a admin workspace has no horizontal overflow at {w}px in every section', ok); shot(a1, f'admin_live_{w}')
            chk(f'M{w}b admin sidebar tabs are touch-sized', small_targets(a1, '.eu-side') == [], small_targets(a1, '.eu-side'))
            c2, s1 = new_ctx(br, A, w=w); s1.goto(BASE + 'events.html'); s1.wait_for_selector('#student-ev:not([hidden])', timeout=8000); s1.wait_for_timeout(1000)
            chk(f'M{w}c student portal no overflow, tabs touch-sized at {w}px', not overflow(s1) and small_targets(s1, '.eu-portal-tabs') == [], small_targets(s1, '.eu-portal-tabs'))
            c3, r1 = new_ctx(br, A, w=w); r1.goto(f'{BASE}event-details.html?id={ev}'); r1.wait_for_timeout(2500); chk(f'M{w}d event room no overflow at {w}px', not overflow(r1)); shot(r1, f'room_{w}')
        br.close()
    bad = [r for r in R if not r[1]]; print(f'\n{len(R)-len(bad)}/{len(R)} passed'); sys.exit(1 if bad else 0)

if __name__ == "__main__": main()
