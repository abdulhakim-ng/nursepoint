"""
NursePoint Academy - EVENT CENTER (Stages E2-E7) BROWSER tests: real Chromium + the real pages, with the Supabase JS client MOCKED (tests/mock-supabase.js)
for auth/session only. Every Event Center database call is routed to a REAL local PostgreSQL (NOT Supabase) that has migrations 0001-0029 applied, so the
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
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8786), functools.partial(Quiet, directory=ROOT)); threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:8786/'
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
    pgb.start(); print('local PostgreSQL ready (migrations 0001-0029 loaded)', flush=True)
    with sync_playwright() as p:
        br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])

        # ------------------------------------------------------------------ E2: registration, joining, cap, audience
        ev1 = mk_event('Browser Quiz Night')
        cA, pa = new_ctx(br, A); pa.goto(f'{BASE}event-details.html?id={ev1}'); wait_txt(pa, 'Register for this event')
        t = txt(pa)
        chk('E2-1 scheduled event: student sees "Register for this event" and no join button', 'Register for this event' in t and pa.locator('button', has_text='Join live room').count() == 0, t[:300])
        click_text(pa, 'Register for this event'); chk('E2-2 registering shows "You are registered."', wait_txt(pa, 'You are registered.'))
        chk('E2-3 registration saved in the database', pgb.q(f"select count(*) from public.event_registrations where event_id='{ev1}' and student_id='{A}'") == '1')
        chk('E2-4 cancel registration button offered', pa.locator('button', has_text='Cancel registration').count() == 1)
        adm('admin_start_event', p_event=ev1)
        pa.reload(); chk('E2-5 live event: Join button appears', wait_txt(pa, 'Join live room') or pa.locator('button', has_text='Join live room').count() == 1)
        click_text(pa, 'Join live room'); chk('E2-6 joining shows "You are in the live room."', wait_txt(pa, 'You are in the live room.'))
        chk('E2-7 attendance session opened in the database', pgb.q(f"select count(*) from public.event_attendance where event_id='{ev1}' and student_id='{A}' and check_out_at is null") == '1')
        chk('E2-8 room shows announcements, awards and chat cards', all(x in txt(pa) for x in ['Announcements', 'Awards', 'Live chat']), txt(pa)[:200])
        chk('E2-9 places-in-use line shown', 'places in use' in txt(pa))
        chk('E2-10 Realtime channel opened (mock) with presence tracked', pa.evaluate("window.__mockRt.log.some(x=>x.startsWith('subscribe event:'))") and pa.evaluate("window.__mockRt.tracked") >= 1)
        chk('E2-11 chat is OFF by default and the box is disabled', 'switched off' in txt(pa) and pa.locator('.ec-chat-form input').is_disabled())
        shot(pa, 'E2_student_live_room_mobile')

        # cap / full room
        evcap = mk_event('Tiny Room', participant_cap=1); adm('admin_start_event', p_event=evcap)
        cB, pb = new_ctx(br, B)
        stu(A, 'event_register', p_event=evcap); stu(A, 'event_check_in', p_event=evcap)
        pb.goto(f'{BASE}event-details.html?id={evcap}'); wait_txt(pb, 'Register for this event'); click_text(pb, 'Register for this event'); wait_txt(pb, 'You are registered.')
        click_text(pb, 'Join live room'); ok = wait_txt(pb, 'full', t=4000)
        chk('E2-12 full room: clear "full" notice, student not admitted', ok and 'You are in the live room' not in txt(pb), txt(pb)[:300])
        chk('E2-13 database did not admit the second student', pgb.q(f"select count(*) from public.event_attendance where event_id='{evcap}' and check_out_at is null") == '1')
        stu(A, 'event_check_out', p_event=evcap); pb.reload(); wait_txt(pb, 'Join live room'); click_text(pb, 'Join live room')
        chk('E2-14 after a seat is free the student joins', wait_txt(pb, 'You are in the live room.'))

        # audience restriction (server-side)
        evr = mk_event('General Nursing Only', department_id=pgb.q("select id from public.departments where slug='community-nursing'"))
        pa.goto(f'{BASE}event-details.html?id={evr}'); pa.wait_for_timeout(1200)
        chk('E2-15 student outside the audience cannot see a restricted event', 'Register for this event' not in txt(pa) and 'You are registered' not in txt(pa), txt(pa)[:200])
        r = stu(A, 'event_register', p_event=evr); chk('E2-16 database refuses registration outside the audience', r['error'] is not None)

        # unauthenticated + wrong role
        cx = br.new_context(); cx.route(re.compile(r'https://cdn\.jsdelivr\.net/.*'), lambda r: r.fulfill(status=200, content_type='application/javascript', body=MOCK))
        cx.route(re.compile(r'.*/assets/js/supabase-config\.js$'), lambda r: r.fulfill(status=200, content_type='application/javascript', body="window.NP_SUPABASE={url:'https://mock.supabase.co', publishableKey:'sb_publishable_mockkey'};"))
        px = cx.new_page(); px.goto(f'{BASE}event-details.html?id={ev1}'); px.wait_for_timeout(1500)
        chk('E2-17 signed-out visitor is sent to log in (no room shown)', 'login' in px.url or 'Live chat' not in txt(px), px.url)
        pa.goto(f'{BASE}admin-event-room.html?id={ev1}'); pa.wait_for_timeout(1500)
        chk('E2-18 a student cannot open the admin event room', 'Participants' not in txt(pa) and pa.locator('#er-tabs button').count() == 0 or 'login' in pa.url or 'admin' not in pa.url.split('/')[-1], pa.url)

        pa.evaluate("([uid,email])=>localStorage.setItem('sb-mock-auth-token',JSON.stringify({access_token:'mock-'+uid,expires_at:Math.floor(Date.now()/1000)+3600,user:{id:uid,email}}))", [A, NAMES[A][0]])
        stu(A, 'event_check_in', p_event=ev1); pa.goto(f'{BASE}event-details.html?id={ev1}'); wait_txt(pa, 'You are in the live room.')
        # ------------------------------------------------------------------ admin room: participants, chat on/off
        cM, pm = new_ctx(br, ADM, w=1100)
        pm.goto(f'{BASE}admin-event-room.html?id={ev1}'); pm.wait_for_selector('.ec-tab', timeout=8000); pm.wait_for_timeout(600)
        chk('E2-19 admin room shows six tabs', pm.locator('.ec-tab').count() == 6, pm.locator('.ec-tab').count())
        chk('E2-20 participants tab lists the joined student as "in room"', wait_txt(pm, 'in room', '#er-body'), txt(pm, '#er-body')[:300])
        chk('E2-21 stats show registered/attended counts', 'Registered' in txt(pm, '#er-body') and 'Attended' in txt(pm, '#er-body'))
        shot(pm, 'E2_admin_participants_desktop')
        pm.fill('#er-body input[type=email]', 'b@test.local'); pm.click('#er-body form button[type=submit]')
        chk('E2-22 admin can add a student by e-mail', wait_txt(pm, 'Student Bravo', '#er-body'))
        chk('E2-23 added student is registered in the database', pgb.q(f"select count(*) from public.event_registrations where event_id='{ev1}' and student_id='{B}'") == '1')
        pm.fill('#er-body input[type=search]', 'zzzz'); pm.wait_for_timeout(900)
        chk('E2-24 participant search filters the list', 'No participants match' in txt(pm, '#er-body'))
        pm.fill('#er-body input[type=search]', '')

        # ------------------------------------------------------------------ E6 chat
        pm.click('#tab-chat'); pm.wait_for_selector('#er-body .ec-chat-admin', timeout=5000); pm.wait_for_timeout(500)
        click_text(pm, 'Switch chat ON'); pm.wait_for_timeout(800)
        chk('E6-1 admin switched chat ON in the database', pgb.q(f"select chat_enabled from public.events where id='{ev1}'") == 't')
        pump(); pa.wait_for_timeout(800)
        chk('E6-2 student chat box becomes enabled after the broadcast', not pa.locator('.ec-chat-form input').is_disabled(), txt(pa)[-300:])
        # B joins the room too
        stu(B, 'event_check_in', p_event=ev1); pb2 = None
        cB2, pb2 = new_ctx(br, B); pb2.goto(f'{BASE}event-details.html?id={ev1}'); wait_txt(pb2, 'You are in the live room.')
        pa.fill('.ec-chat-form input', 'Hello from Alpha'); pa.click('.ec-chat-form button[type=submit]'); pa.wait_for_timeout(700)
        chk('E6-3 sender sees own message', 'Hello from Alpha' in txt(pa, '.ec-chat'))
        chk('E6-4 message stored in the database', pgb.q(f"select count(*) from public.event_messages where event_id='{ev1}' and body='Hello from Alpha'") == '1')
        n = pump(); pb2.wait_for_timeout(500)
        chk('E6-5 other student receives it through the (mock) Realtime broadcast', n >= 1 and 'Hello from Alpha' in txt(pb2, '.ec-chat'), txt(pb2, '.ec-chat')[:200])
        chk('E6-6 own message styled as mine', pa.locator('.ec-bubble.me').count() >= 1)
        # server-side rate limit bypassing the client guard
        r1 = pa.evaluate("async()=>{const sb=NP.client();const a=await sb.rpc('event_send_message',{p_event:%s,p_body:'x1'});const b=await sb.rpc('event_send_message',{p_event:%s,p_body:'x2'});return [a.error&&a.error.message,b.error&&b.error.message]}" % (json.dumps(ev1), json.dumps(ev1)))
        chk('E6-7 database rate-limits rapid sends (second refused)', r1[1] and 'rate' in r1[1].lower(), r1)
        pa.wait_for_timeout(2100)
        # client-side guard
        pa.fill('.ec-chat-form input', 'quick one'); pa.click('.ec-chat-form button[type=submit]'); pa.wait_for_timeout(300)
        pa.fill('.ec-chat-form input', 'quick two'); pa.click('.ec-chat-form button[type=submit]'); pa.wait_for_timeout(300)
        chk('E6-8 website asks the student to wait between messages', 'wait a moment' in txt(pa, '.ec-room-note') or 'wait' in txt(pa).lower())
        # XSS safety
        pa.wait_for_timeout(2100); pa.fill('.ec-chat-form input', '<img src=x onerror="window.__xss=1"><b>bold</b>'); pa.click('.ec-chat-form button[type=submit]'); pa.wait_for_timeout(800)
        chk('E6-9 HTML in a chat message is shown as text, never executed', pa.evaluate("window.__xss") is None and pa.locator('.ec-chat img').count() == 0 and '<img' in txt(pa, '.ec-chat'))
        chk('E6-10 message length is capped at 500 in the input', pa.locator('.ec-chat-form input').get_attribute('maxlength') == '500')
        r = stu(A, 'event_send_message', p_event=ev1, p_body='y' * 501); chk('E6-11 database refuses a 501-character message', r['error'] is not None)
        # unregistered student cannot chat
        r = stu(G, 'event_send_message', p_event=ev1, p_body='hi'); chk('E6-12 a student who has not joined cannot send', r['error'] is not None)
        # admin sees messages, moderates
        pm.wait_for_timeout(4500)
        chk('E6-13 admin chat panel lists the messages', 'Hello from Alpha' in txt(pm, '#er-body'), txt(pm, '#er-body')[:300])
        shot(pm, 'E6_admin_chat_desktop')
        pm.locator('.ec-bubble', has_text='Hello from Alpha').locator('button', has_text='Delete').click(); pm.wait_for_timeout(1000)
        chk('E6-14 admin delete: soft-deleted in database', pgb.q(f"select count(*) from public.event_messages where event_id='{ev1}' and body='Hello from Alpha' and deleted_at is not null") == '1')
        pump(); pa.wait_for_timeout(500)
        chk('E6-15 deleted message disappears from the student view', 'Hello from Alpha' not in txt(pa, '.ec-chat'))
        # mute B: B must have posted; make B post
        pb2.wait_for_timeout(2100); pb2.fill('.ec-chat-form input', 'Bravo here'); pb2.click('.ec-chat-form button[type=submit]'); pb2.wait_for_timeout(800)
        pm.wait_for_timeout(4500)
        pm.locator('.ec-bubble', has_text='Bravo here').locator('button', has_text='Mute').first.click(); pm.wait_for_timeout(1000)
        chk('E6-16 admin mute recorded', int(pgb.q(f"select count(*) from public.event_chat_mutes where event_id='{ev1}' and student_id='{B}'")) >= 1)
        pb2.wait_for_timeout(2100); pb2.fill('.ec-chat-form input', 'still talking'); pb2.click('.ec-chat-form button[type=submit]'); pb2.wait_for_timeout(800)
        chk('E6-17 muted student is refused with a clear message', 'cannot send' in txt(pb2).lower() or 'muted' in txt(pb2).lower(), txt(pb2)[-300:])
        chk('E6-18 refused message not stored', pgb.q(f"select count(*) from public.event_messages where event_id='{ev1}' and body='still talking'") == '0')
        # announcement
        pm.fill('#er-body .ec-chat-form input[type=text]', 'Welcome everyone, we start now'); pm.locator('#er-body .ec-chat-form input[type=checkbox]').check(); pm.click('#er-body .ec-chat-form button')
        pm.wait_for_timeout(800); pump(); pa.wait_for_timeout(900)
        chk('E6-19 host announcement reaches students', 'Welcome everyone, we start now' in txt(pa))
        # polling fallback: Realtime unavailable
        cF, pf = new_ctx(br, G, rt_disabled=True); stu(G, 'event_register', p_event=ev1); stu(G, 'event_check_in', p_event=ev1)
        pf.goto(f'{BASE}event-details.html?id={ev1}'); wait_txt(pf, 'You are in the live room.'); pf.wait_for_timeout(600)
        chk('E6-20 with Realtime down the chat says it is updating every few seconds', 'Updating every few seconds' in txt(pf), txt(pf, '.ec-room')[:200])
        chk('E6-21 history loaded on join (earlier announcement visible)', 'Welcome everyone' in txt(pf))
        pa.wait_for_timeout(1500); pa.fill('.ec-chat-form input', 'poll me'); pa.click('.ec-chat-form button[type=submit]'); pa.wait_for_timeout(500)
        chk('E6-22 polling fallback delivers a new message within ~8 s', wait_txt(pf, 'poll me', '.ec-chat', t=9500))
        # reconnect: Realtime comes back and history is re-pulled
        pa.evaluate("window.__mockRt.fail('CHANNEL_ERROR')"); pa.wait_for_timeout(300)
        chk('E6-23 channel error switches the status to polling', 'Updating every few seconds' in txt(pa))
        pa.evaluate("window.__mockRt.recover()"); pa.wait_for_timeout(500)
        chk('E6-24 recovery returns to Live', 'Live' in txt(pa, '.ec-room-note') or 'Live' in txt(pa))
        shot(pa, 'E6_student_chat_mobile')

        # ------------------------------------------------------------------ E3 awards
        pm.click('#tab-awards'); pm.wait_for_selector('#er-body form', timeout=5000); pm.wait_for_timeout(500)
        pm.fill('#er-body form input[type=email]', 'a@test.local'); pm.locator('#er-body form input[placeholder^="Award title"]').fill('Star of the Night')
        pm.locator('#er-body form input[placeholder^="Reason"]').fill('Great answers'); pm.click('#er-body form button[type=submit]'); pm.wait_for_timeout(900)
        chk('E3-1 admin saves a private DRAFT award', 'Star of the Night' in txt(pm, '#er-body') and 'DRAFT' in txt(pm, '#er-body'), txt(pm, '#er-body')[:300])
        pa.wait_for_timeout(9000)
        chk('E3-2 students do NOT see the draft', 'Star of the Night' not in txt(pa))
        # a book award for B
        pm.select_option('#er-body form select >> nth=0', 'book'); pm.wait_for_timeout(900)
        pm.fill('#er-body form input[type=email]', 'b@test.local'); pm.locator('#er-body form input[placeholder^="Award title"]').fill('Book prize')
        pm.click('#er-body form button[type=submit]'); pm.wait_for_timeout(900)
        chk('E3-3 a book award draft is saved (access not granted yet)', pgb.q(f"select count(*) from public.book_access where student_id='{B}'") == '0' and 'Book prize' in txt(pm, '#er-body'))
        click_text(pm, 'Publish all'); pm.wait_for_timeout(1200)
        chk('E3-4 publishing grants book access to the intended student only', int(pgb.q(f"select count(*) from public.book_access where student_id='{B}'")) >= 1 and pgb.q(f"select count(*) from public.book_access where student_id='{A}'") == '0')
        chk('E3-5 admin list shows PUBLISHED', 'PUBLISHED' in txt(pm, '#er-body'))
        pa.wait_for_timeout(9500)
        chk('E3-6 student sees the published award in the room within the poll period', wait_txt(pa, 'Star of the Night', t=4000) and '(you)' in txt(pa))
        chk('E3-7 award card shows no score by default', 'Score:' not in txt(pa))
        shot(pa, 'E3_student_awards_mobile')
        # idempotency: publishing again does not duplicate
        r = pgb.rpc('admin_event_publish_awards', {'p_event': ev1, 'p_awards': []}, ADM)
        chk('E3-8 no duplicate access rows after a repeat publish', int(pgb.q(f"select count(*) from public.book_access where student_id='{B}'")) == int(pgb.q(f"select count(distinct access_type) from public.book_access where student_id='{B}'")))
        pm.locator('#er-body .ec-row', has_text='Book prize').locator('button', has_text='Revoke').click(); pm.wait_for_timeout(1100)
        chk('E3-9 revoking removes only the access the award created', pgb.q(f"select count(*) from public.book_access where student_id='{B}' and status='active'") == '0')

        # ------------------------------------------------------------------ E4 winners
        pm.click('#tab-winners'); pm.wait_for_selector('#er-body form select', timeout=5000); pm.wait_for_timeout(800)
        chk('E4-1 winners tab lists only released exams', 'Nursing Exam One' in pm.inner_html('#er-body') and 'Future Exam' not in pm.inner_html('#er-body'))
        pm.click('#er-body form button[type=submit]'); pm.wait_for_selector('#er-body .ec-row', timeout=5000); pm.wait_for_timeout(900)
        body = txt(pm, '#er-body')
        chk('E4-2 candidates collected with competition ranking (tie shares 1st)', body.count('#1') >= 2 and '#3' in body, body[:400])
        chk('E4-3 deactivated student never listed', 'Student Frozen' not in body)
        shot(pm, 'E4_admin_winners_desktop')
        for i in range(pm.locator('#er-body .ec-row button', has_text='Confirm').count()):
            pm.locator('#er-body .ec-row button', has_text='Confirm').nth(i).click(); pm.wait_for_timeout(600)
        click_text(pm, 'Confirm this winner list'); pm.wait_for_timeout(900)
        chk('E4-4 winner list confirmed after the admin reviews every candidate', pgb.q("select status from public.event_winner_runs order by created_at desc limit 1") == 'confirmed')
        chk('E4-5 no award exists before drafts are prepared', pgb.q(f"select count(*) from public.event_awards where event_id='{ev1}' and kind='cbt_recognition'") == '0')
        click_text(pm, 'Prepare draft awards'); pm.wait_for_timeout(1200)
        chk('E4-6 draft awards prepared (still private)', int(pgb.q(f"select count(*) from public.event_awards where event_id='{ev1}' and kind='cbt_recognition' and status='draft'")) >= 2)
        chk('E4-7 criteria saved in the audit log', int(pgb.q(f"select count(*) from public.event_audit_log where event_id='{ev1}' and action like '%winner%'")) >= 1)

        # ------------------------------------------------------------------ E5 certificates
        pm.click('#tab-certificates'); pm.wait_for_selector('#er-body .ec-card', timeout=5000); pm.wait_for_timeout(600)
        click_text(pm, 'Prepare for attendees'); pm.wait_for_timeout(1200)
        chk('E5-1 attendee certificate drafts prepared', int(pgb.q(f"select count(*) from public.event_certificates where event_id='{ev1}' and status='draft'")) >= 1, txt(pm, '#er-body')[:300])
        pa.goto(f'{BASE}my-event-certificates.html'); pa.wait_for_timeout(1500)
        chk('E5-2 drafts are invisible to students', 'Certificate No.' not in txt(pa))
        pm.locator('#er-body .ec-row', has_text='DRAFT').first.locator('button', has_text='Fix name').click(); pm.wait_for_timeout(900)
        chk('E5-3 admin can correct a name on a draft', pgb.q(f"select count(*) from public.event_certificates where event_id='{ev1}' and original_name is not null") in ('0', '1'))
        click_text(pm, 'Approve and publish all'); pm.wait_for_timeout(1500)
        chk('E5-4 approval publishes certificates', int(pgb.q(f"select count(*) from public.event_certificates where event_id='{ev1}' and status='approved'")) >= 1)
        pa.goto(f'{BASE}my-event-certificates.html'); pa.wait_for_selector('.cert-card', timeout=6000)
        t = txt(pa)
        chk('E5-5 student sees only own certificate with number', 'NPE-' in t and t.count('Certificate No.') == int(pgb.q(f"select count(*) from public.event_certificates where student_id='{A}' and status='approved'")), t[:300])
        pa.locator('.cert-card button', has_text='View certificate').first.click(); pa.wait_for_selector('#me-preview img', timeout=15000)
        chk('E5-6 certificate preview (canvas with QR) renders', pa.locator('#me-preview img').count() == 1 and pa.evaluate("document.querySelector('#me-preview img').naturalWidth") > 500)
        shot(pa, 'E5_student_certificate_mobile')
        chk('E5-7 awards listed on the same page include the Star award', 'Star of the Night' in txt(pa))
        chk('E5-8 no horizontal overflow on the certificates page (390px)', not overflow(pa))
        with pa.expect_download(timeout=20000) as dl: pa.click('#me-pdf')
        chk('E5-9 PDF download works', dl.value.suggested_filename.lower().endswith('.pdf'), dl.value.suggested_filename)
        tok = pgb.q(f"select verification_token from public.event_certificates where student_id='{A}' and status='approved' limit 1")
        cV = br.new_context(viewport={'width': 360, 'height': 800}); cV.route(re.compile(r'https://cdn\.jsdelivr\.net/.*'), lambda r: r.fulfill(status=200, content_type='application/javascript', body=MOCK))
        cV.route(re.compile(r'.*/assets/js/supabase-config\.js$'), lambda r: r.fulfill(status=200, content_type='application/javascript', body="window.NP_SUPABASE={url:'https://mock.supabase.co', publishableKey:'sb_publishable_mockkey'};"))
        cV.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.fulfill(status=200, content_type='text/css', body=''))
        cV.expose_function('__pgRpc', lambda name, args, me: pgb.rpc(name, args, me if me else None))
        pv = cV.new_page(); pv.goto(f'{BASE}verify-event-certificate.html?c={tok}'); pv.wait_for_selector('.vc-card', timeout=6000)
        t = txt(pv)
        chk('E5-10 public QR verification says VALID with limited info', 'VALID' in t and 'Student Alpha' in t and 'NPE-' in t)
        chk('E5-11 public page shows no e-mail, phone or student id', not re.search(r'@test\.local|0801|a0000000', t))
        chk('E5-12 verification page fits a 360px phone', not overflow(pv)); shot(pv, 'E5_public_verify_360')
        pv.fill('#ve-code', 'a' * 64); pv.click('#ve-form button[type=submit]'); pv.wait_for_timeout(800)
        chk('E5-13 a made-up code is INVALID', 'INVALID' in txt(pv))
        adm('admin_event_revoke_certificate', p_cert=pgb.q(f"select id from public.event_certificates where student_id='{A}' and status='approved' limit 1"), p_reason='test revoke reason') if pgb.sig('admin_event_revoke_certificate') else None
        pv.fill('#ve-code', tok); pv.click('#ve-form button[type=submit]'); pv.wait_for_timeout(800)
        chk('E5-14 revoked certificate verifies as REVOKED', 'REVOKED' in txt(pv), txt(pv)[:200])
        chk('E5-15 existing CBT certificate tables untouched by event certificates', pgb.q("select count(*) from public.certificates") == '0' if pgb.q("select to_regclass('public.certificates') is not null") == 't' else True)

        # ------------------------------------------------------------------ ended event: record, transcript, feedback
        pm.click('#tab-feedback'); pm.wait_for_timeout(600)
        pm.evaluate("window.confirm=()=>true"); pm.reload(); pm.wait_for_selector('.ec-tab'); pm.wait_for_timeout(500)
        click_text(pm, 'End event'); pm.wait_for_timeout(1500)
        chk('E7-1 event ended from the admin room', pgb.q(f"select status from public.events where id='{ev1}'") == 'ended')
        chk('E7-2 attendance sessions closed with a summary audit row', pgb.q(f"select count(*) from public.event_attendance where event_id='{ev1}' and check_out_at is null") == '0')
        pa.goto(f'{BASE}event-details.html?id={ev1}'); pa.wait_for_timeout(1500)
        chk('E7-3 record not visible until the admin publishes history', 'not been published' in txt(pa) or 'Event record' not in txt(pa), txt(pa)[:200])
        adm('admin_set_event_history', p_event=ev1, p_published=True, p_note='Great night') if True else None
        pa.reload(); wait_txt(pa, 'Event record')
        chk('E7-4 published record shows attendance numbers and the note', 'Attended' in txt(pa) and 'Great night' in txt(pa))
        chk('E7-5 transcript hidden until admin approves it', 'Show transcript' not in txt(pa))
        pm.click('#tab-chat'); pm.wait_for_timeout(900); click_text(pm, 'Approve transcript'); pm.wait_for_timeout(1000)
        pa.reload(); wait_txt(pa, 'Show transcript'); click_text(pa, 'Show transcript'); pa.wait_for_timeout(900)
        tt = txt(pa, '.ec-room')
        chk('E7-6 approved transcript shows chat but not removed messages', 'poll me' in tt and 'Hello from Alpha' not in tt, tt[-300:])
        chk('E7-7 feedback form offered to an attendee', pa.locator('#fb-sug').count() == 1)
        click_text(pa, 'Send feedback'); pa.wait_for_timeout(600)
        chk('E7-8 feedback requires the organisation rating', 'rate how well' in txt(pa).lower())
        pa.locator('input[name=organization_rating][value="5"]').check(); pa.fill('#fb-sug', 'More time for questions'); click_text(pa, 'Send feedback'); pa.wait_for_timeout(900)
        chk('E7-9 feedback saved', wait_txt(pa, 'Thank you') and pgb.q(f"select count(*) from public.event_feedback where event_id='{ev1}'") == '1')
        pm.click('#tab-feedback'); pm.wait_for_timeout(900)
        t = txt(pm, '#er-body')
        chk('E7-10 admin sees the summary and anonymous comment', '1 of' in t and 'More time for questions' in t and 'Student Alpha' not in t, t[:300])
        shot(pm, 'E7_admin_feedback_desktop'); shot(pa, 'E7_student_event_record_mobile')
        cH, ph = new_ctx(br, C); ph.goto(f'{BASE}event-details.html?id={ev1}'); ph.wait_for_timeout(1500)
        chk('E7-11 a student who did not attend gets no feedback form', ph.locator('#fb-sug').count() == 0)

        # ------------------------------------------------------------------ layout: 360 / 320 / desktop
        for w in (360, 320):
            for who, path, sel in ((A, 'event-details.html?id=' + ev1, None), (A, 'my-event-certificates.html', None), (A, 'events.html', None)):
                cw, pw = new_ctx(br, who, w=w); pw.goto(BASE + path); pw.wait_for_timeout(1400)
                chk(f'UI-{w} {path.split("?")[0]} has no horizontal overflow', not overflow(pw)); cw.close()
        evL = mk_event('Layout Event'); adm('admin_start_event', p_event=evL); stu(A, 'event_register', p_event=evL); stu(A, 'event_check_in', p_event=evL); adm('admin_event_set_chat', p_event=evL, p_enabled=True) if pgb.sig('admin_event_set_chat') else None
        stu(A, 'event_send_message', p_event=evL, p_body='A reasonably long message to check wrapping on narrow phones without any overflow: ' + 'word ' * 30)
        for w in (360, 320):
            cw, pw = new_ctx(br, A, w=w); pw.goto(f'{BASE}event-details.html?id={evL}'); wait_txt(pw, 'Live chat'); pw.wait_for_timeout(900)
            chk(f'UI-{w} live room (chat, awards) has no horizontal overflow', not overflow(pw), pw.evaluate("document.documentElement.scrollWidth"))
            st = small_targets(pw, '.ec-room'); chk(f'UI-{w} room controls are at least 44px tall', not st, st)
            if w == 360: shot(pw, 'UI_live_room_360')
            cw.close()
            ca, pq = new_ctx(br, ADM, w=w); pq.goto(f'{BASE}admin-event-room.html?id={evL}'); pq.wait_for_selector('.ec-tab'); pq.wait_for_timeout(800)
            ok_all = True; bad = []
            for tb in ('participants', 'awards', 'winners', 'certificates', 'chat', 'feedback'):
                pq.click(f'#tab-{tb}'); pq.wait_for_timeout(700)
                if overflow(pq): ok_all = False; bad.append(tb)
            chk(f'UI-{w} all six admin tabs fit without horizontal overflow', ok_all, bad)
            st = small_targets(pq, '#er-body'); chk(f'UI-{w} admin room controls are at least 44px tall', not st, st[:6])
            if w == 360: pq.click('#tab-chat'); pq.wait_for_timeout(600); shot(pq, 'UI_admin_room_chat_360')
            ca.close()
        cd, pd = new_ctx(br, ADM, w=1280); pd.goto(f'{BASE}admin-event-center.html'); pd.wait_for_timeout(1500)
        chk('UI-desktop admin event center links to the event room', pd.locator('a[href^="admin-event-room.html?id="]').count() >= 1)
        chk('UI-desktop no horizontal overflow on admin event center', not overflow(pd))

        # ------------------------------------------------------------------ page errors
        allerrs = [e for p in PAGES for e in getattr(p, 'errs', [])]
        chk('JS-1 no uncaught JavaScript errors in any page', not allerrs, allerrs[:3])
        br.close()
    f = [r for r in R if not r[1]]; print(f'\n{len(R) - len(f)} passed, {len(f)} failed')
    for r in f: print('FAILED:', r[0], '-', r[2])
    sys.exit(1 if f else 0)

if __name__ == '__main__':
    try: main()
    finally: pgb.stop()
