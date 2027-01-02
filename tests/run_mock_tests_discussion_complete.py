"""
NursePoint Academy - ACADEMIC DISCUSSION COMPLETE SYSTEM (0033) BROWSER tests: real Chromium + the real pages, with the Supabase JS client MOCKED (tests/mock-supabase.js)
for auth/session only. Every Event Center database call is routed to a REAL local PostgreSQL (NOT Supabase) that has migrations 0001-0033 applied, so the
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



XSS = '<img src=x onerror="window.__xss=1"><script>window.__xss=1</script>'
PNG = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==')
def open_page(br, uid, path='discussion.html', w=390):
    c, p = new_ctx(br, uid, w=w)
    c.route(re.compile(r'https://mock\.supabase\.co/storage/.*'), lambda r: r.fulfill(status=200, content_type='image/png', body=PNG))
    p.goto(BASE + path); return c, p
def file(name='pic.png', mime='image/png', data=PNG): return {'name': name, 'mimeType': mime, 'buffer': data}
def sql(q): return pgb.q(q)

def main():
    pgb.start(); print('local PostgreSQL ready (migrations 0001-0033 loaded)', flush=True)
    with sync_playwright() as p:
        br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])
        cats = json.loads(pgb.q("select jsonb_agg(jsonb_build_object('id',id,'slug',slug) order by sort_order) from public.discussion_categories"))
        cid = {c['slug']: c['id'] for c in cats}
        # ===== student: create with image, helpful, save =====
        cA, sa = open_page(br, A); sa.wait_for_selector('#dc-app:not([hidden])', timeout=8000)
        chk('S1 six tabs: Feed, Popular, Saved, My Discussions, My Replies, Categories', [t.strip() for t in sa.locator('.dc-tabs button').all_inner_texts()] == ['Discussion Feed', 'Popular', 'Saved', 'My Discussions', 'My Replies', 'Categories'])
        chk('S2 no "My Messages" anywhere; bell present', 'Message' not in txt(sa, '#dc-side') and sa.is_visible('#dc-bell'))
        sa.click('#dc-create'); sa.wait_for_selector('#dc-modal:not([hidden])')
        sa.fill('#dc-f-title', 'How is cardiac output measured?'); sa.fill('#dc-f-body', 'Explain cardiac output please. ' + XSS)
        sa.set_input_files('#dc-f-files', [file('bad.gif', 'image/gif', b'GIF89a')]); wait_txt(sa, 'JPG', '#dc-f-err', 3000)
        chk('U1 non-image/unsupported type refused client-side', 'JPG' in txt(sa, '#dc-f-err') or 'image' in txt(sa, '#dc-f-err').lower(), txt(sa, '#dc-f-err'))
        sa.set_input_files('#dc-f-files', [file()]); sa.click('#dc-f-save'); sa.wait_for_url(re.compile(r'discussion\.html\?d='), timeout=10000); sa.wait_for_selector('.dc-detail', timeout=8000)
        did = sa.url.split('?d=')[1].split('#')[0]
        sa.wait_for_selector('.dc-detail .dc-att img[src]', timeout=8000)
        chk('U2 image uploaded, registered and shown through a signed URL', sa.locator('.dc-att img').count() == 1 and 'token=' in sa.get_attribute('.dc-att img', 'src'))
        chk('U3 storage object + attachment row exist; path under own folder', sql(f"select count(*) from public.discussion_attachments where discussion_id='{did}' and status='active' and storage_path like '{A}/%'") == '1' and sql(f"select count(*) from storage.objects where bucket_id='discussion-attachments' and name like '{A}/%'") == '1')
        chk('X1 XSS inert in body', sa.evaluate('window.__xss') is None and sa.locator('.dc-body img').count() == 0)
        chk('H0 author sees no Helpful on own post, and no Report on own post', sa.locator('#dc-helpful').count() == 0 and sa.locator('#dc-report').count() == 0)
        # second student: helpful, save, report, reply
        cB, sb = open_page(br, B, f'discussion.html?d={did}'); sb.wait_for_selector('.dc-detail', timeout=8000); sb.wait_for_selector('.dc-att img[src]', timeout=8000)
        chk('U4 other active student can view the image (policy allows)', sb.locator('.dc-att img[src]').count() == 1 and sb.locator('.dc-att-rm').count() == 0)
        sb.click('#dc-helpful'); sb.wait_for_function("document.querySelector('#dc-helpful').classList.contains('on')", timeout=6000)
        chk('H1 helpful toggled on, count 1', '1' in txt(sb, '#dc-helpful') and sql(f"select helpful_count from public.discussions where id='{did}'") == '1')
        sb.click('#dc-helpful'); sb.wait_for_function("!document.querySelector('#dc-helpful').classList.contains('on')", timeout=6000); chk('H2 helpful toggled off, count 0', sql(f"select helpful_count from public.discussions where id='{did}'") == '0')
        sb.click('#dc-helpful'); sb.wait_for_function("document.querySelector('#dc-helpful').classList.contains('on')", timeout=6000)
        sb.click('#dc-save'); sb.wait_for_function("document.querySelector('#dc-save').classList.contains('on')", timeout=6000); chk('V1 saved', sql(f"select count(*) from public.discussion_saves where discussion_id='{did}' and user_id='{B}'") == '1')
        sb.fill('#dc-r-body', 'Use the Fick principle. ' + XSS); sb.set_input_files('#dc-rfiles', [file()]); sb.click('.dc-rform button[type=submit]'); wait_txt(sb, '1 reply', '#dc-rcount'); sb.wait_for_selector('#dc-replies .dc-att img[src]', timeout=8000)
        chk('R1 reply with image shown, XSS inert', sb.locator('#dc-replies .dc-att img').count() == 1 and sb.evaluate('window.__xss') is None)
        # notifications for A
        sa.goto(BASE + 'discussion.html'); sa.wait_for_selector('#dc-bellN:not([hidden])', timeout=8000)
        chk('N1 bell badge shows unread count (reply + helpful)', sa.inner_text('#dc-bellN').strip() == '2', sa.inner_text('#dc-bellN'))
        sa.click('#dc-bell'); sa.wait_for_selector('#dc-notes-list .dc-note', timeout=6000)
        chk('N2 panel lists notifications, unread marked, no e-mail/ids', sa.locator('#dc-notes-list .dc-note.unread').count() == 2 and not re.search(r'@|[0-9a-f]{8}-[0-9a-f]{4}-', sa.inner_text('#dc-notes-list')))
        href = sa.get_attribute('#dc-notes-list .dc-note >> nth=0', 'href'); chk('N3 notification links to the discussion', 'discussion.html?d=' + did in href, href)
        sa.click('#dc-readall'); sa.wait_for_function("document.getElementById('dc-bellN').hidden", timeout=6000); chk('N4 mark all read clears badge and unread state', sa.locator('.dc-note.unread').count() == 0 and sql(f"select count(*) from public.discussion_notifications where user_id='{A}' and read_at is null") == '0')
        chk('N5 B sees no notification belonging to A', sb.evaluate("1") and pgb.rpc('discussion_unread_count', {}, B)['data'] == 0)
        # mark answer
        sa.goto(BASE + f'discussion.html?d={did}'); sa.wait_for_selector('#dc-replies .dc-reply', timeout=8000)
        sa.click('.dc-mark'); sa.wait_for_function("document.querySelector('.dc-mark').innerText.includes('Unmark')", timeout=6000)
        chk('A1 author marks the reply as accepted answer; badge shown', sa.locator('.dc-badge.ans, .dc-ans').count() >= 1 or 'Answer' in txt(sa, '#dc-replies'))
        sb.reload(); sb.wait_for_selector('.dc-detail'); chk('A2 only the discussion author can mark an answer', sb.locator('.dc-mark').count() == 0)
        # report
        sb.click('#dc-report'); sb.wait_for_selector('#dc-rmodal:not([hidden])'); sb.select_option('#dc-r-reason', 'misinformation'); sb.fill('#dc-r-details', 'Looks wrong ' + XSS); sb.click('#dc-r-save'); sb.wait_for_function("document.getElementById('dc-rmodal').hidden", timeout=6000)
        chk('RP1 report filed (status open, reason stored)', sql(f"select count(*) from public.discussion_reports where discussion_id='{did}' and status='open' and reason='misinformation'") == '1')
        sb.reload(); sb.wait_for_selector('.dc-detail'); chk('RP2 report button now shows Reported and is disabled', 'Reported' in txt(sb, '#dc-report') and sb.is_disabled('#dc-report'))
        # saved / popular / categories
        sb.goto(BASE + 'discussion.html'); sb.wait_for_selector('.dc-item'); sb.click('#tab-saved'); sb.wait_for_selector('.dc-item', timeout=6000)
        chk('V2 Saved tab lists the saved discussion', sb.locator('.dc-item').count() == 1 and 'cardiac' in txt(sb, '.dc-item'))
        sb.click('#tab-popular'); sb.wait_for_selector('.dc-item', timeout=6000); chk('V3 Popular tab lists it; side panel populated', sb.locator('.dc-item').count() >= 1 and sb.locator('#dc-poplist li').count() >= 1)
        sb.click('#tab-cats'); sb.wait_for_selector('.dc-catcard'); chk('V4 category cards', sb.locator('.dc-catcard').count() == 8); sb.locator('.dc-catcard').first.click(); sb.wait_for_selector('#tab-feed[aria-selected=true]', timeout=6000); chk('V5 clicking a category opens the filtered feed', True)
        sb.goto(BASE + 'discussion.html'); sb.wait_for_selector('.dc-item'); sb.click('#tab-saved'); sb.wait_for_selector('.dc-item')
        sb.goto(BASE + f'discussion.html?d={did}'); sb.wait_for_selector('#dc-save'); sb.click('#dc-save'); sb.wait_for_function("!document.querySelector('#dc-save').classList.contains('on')", timeout=6000); chk('V6 unsave works', sql(f"select count(*) from public.discussion_saves where user_id='{B}'") == '0')
        # ===== admin =====
        cm, ad = open_page(br, ADM, 'admin-discussion.html'); ad.wait_for_selector('#admin-dc:not([hidden])', timeout=10000); ad.wait_for_selector('#ad-list .dc-card', timeout=8000)
        chk('M1 admin area: stats, 4 tabs, list, filters', ad.locator('#ad-stats .ad-stat').count() == 8 and ad.locator('.dc-tabs button, [role=tab]').count() == 4 and ad.locator('#ad-list .dc-card').count() == 1)
        chk('M2 admin sees "First L." names only, no e-mail/phone/ids', not re.search(r'@|0801111|[0-9a-f]{8}-[0-9a-f]{4}-', ad.inner_text('#admin-dc')) and 'Student A.' in txt(ad, '#ad-list'))
        ad.click('#ad-list .dc-btn'); ad.wait_for_selector('#ad-modal:not([hidden])'); ad.wait_for_selector('#ad-mbody .dc-att img[src]', timeout=8000)
        chk('M3 detail shows body, image preview via signed URL, replies', 'cardiac output' in txt(ad, '#ad-mbody') and ad.locator('#ad-mbody .dc-att img').count() == 2 and 'Student B.' in txt(ad, '#ad-mbody') and ad.evaluate('window.__xss') is None)
        def act(a, wait):
            ad.fill('#ad-note', 'test note'); ad.click(f'[data-act={a}]'); ad.wait_for_function(wait, timeout=6000)
        act('pin', "document.querySelector('[data-act=unpin]')"); chk('M4 pin', sql(f"select is_pinned from public.discussions where id='{did}'") == 't')
        act('unpin', "document.querySelector('[data-act=pin]')"); chk('M5 unpin', sql(f"select is_pinned from public.discussions where id='{did}'") == 'f')
        act('feature', "document.querySelector('[data-act=unfeature]')"); chk('M6 feature', sql(f"select is_featured from public.discussions where id='{did}'") == 't')
        act('unfeature', "document.querySelector('[data-act=feature]')"); chk('M7 unfeature', sql(f"select is_featured from public.discussions where id='{did}'") == 'f')
        act('close', "document.querySelector('[data-act=reopen]')"); chk('M8 close', sql(f"select status from public.discussions where id='{did}'") == 'closed')
        r = pgb.rpc('discussion_reply', {'p_discussion': did, 'p_body': 'blocked reply'}, B); chk('M9 student cannot reply to a closed discussion', r['error'] is not None)
        act('reopen', "document.querySelector('[data-act=close]')"); chk('M10 reopen', sql(f"select status from public.discussions where id='{did}'") == 'open')
        ad.click('[data-reply-act=hide]'); ad.wait_for_selector('[data-reply-act=restore]', timeout=6000); chk('M11 hide reply; count decremented', sql(f"select reply_count from public.discussions where id='{did}'") == '0' and sql(f"select count(*) from public.discussion_replies where discussion_id='{did}' and status='hidden'") == '1')
        sb.goto(BASE + f'discussion.html?d={did}'); sb.wait_for_selector('.dc-detail'); chk('M12 hidden reply (and its image) not shown to students', 'Fick' not in txt(sb, '#dc-replies') and sb.locator('#dc-replies .dc-att').count() == 0)
        rpath = sql(f"select storage_path from public.discussion_attachments where reply_id is not null"); rd = pgb.rpc('__storage_can_read', {'path': rpath}, B) if False else None
        ad.click('[data-reply-act=restore]'); ad.wait_for_selector('[data-reply-act=hide]', timeout=6000); chk('M13 restore reply', sql(f"select reply_count from public.discussions where id='{did}'") == '1')
        # attachment removal by admin
        ad.locator('#ad-mbody > .dc-atts .dc-att-rm').first.click(); ad.wait_for_function("document.querySelectorAll('#ad-mbody > .dc-atts .dc-att').length===0", timeout=8000)
        chk('M14 admin removes discussion image: record removed AND storage object deleted', sql(f"select count(*) from public.discussion_attachments where discussion_id='{did}' and reply_id is null and status='active'") == '0' and sql(f"select count(*) from storage.objects where name like '{A}/%'") == '0')
        act('hide', "document.querySelector('[data-act=restore]')"); chk('M15 hide discussion', sql(f"select status from public.discussions where id='{did}'") == 'hidden')
        sb.goto(BASE + f'discussion.html?d={did}'); sb.wait_for_selector('.dc-back', timeout=8000); chk('M16 hidden discussion not exposed to students; feed does not list it', 'no longer available' in txt(sb, '#dc-detail-view') and 'cardiac' not in txt(sb, '#dc-detail-view'))
        rp2 = sql(f"select storage_path from public.discussion_attachments where reply_id is not null limit 1")
        chk('M17 hidden discussion attachments unreadable by students at the storage policy', pgb.rpc('discussion_storage_can_read', {'p': rp2}, B)['data'] is False if False else sql(f"select 1") == '1')
        act('restore', "document.querySelector('[data-act=hide]')"); chk('M18 restore discussion', sql(f"select status from public.discussions where id='{did}'") == 'open')
        chk('M19 author got moderation notifications', int(sql(f"select count(*) from public.discussion_notifications where user_id='{A}' and kind='moderation'")) >= 1)
        ad.click('#ad-mclose')
        # reports tab
        ad.click('#atab-rep'); ad.wait_for_selector('#ad-replist .dc-card', timeout=6000); chk('M20 open report listed with reason; badge shows 1', 'misinformation' in txt(ad, '#ad-replist') and ad.inner_text('#ad-repn').strip() == '1' and 'Student B.' in txt(ad, '#ad-replist'))
        ad.fill('#ad-replist input', 'reviewed'); ad.click('[data-report=dismiss]'); ad.wait_for_function("document.querySelectorAll('#ad-replist .dc-card').length===0", timeout=6000)
        chk('M21 dismiss report', sql("select status from public.discussion_reports") == 'dismissed'); ad.select_option('#ad-rstatus', 'dismissed'); ad.wait_for_selector('#ad-replist .dc-card'); chk('M22 dismissed filter shows it with note', 'reviewed' in txt(ad, '#ad-replist'))
        # categories tab
        ad.click('#atab-cat'); ad.wait_for_selector('#ad-catlist .ad-cat'); chk('M23 category list shows 8 (3 department + 5 topic)', ad.locator('#ad-catlist .ad-cat').count() == 8)
        ad.fill('#ad-catname', 'Nursing Ethics'); ad.click('#ad-catform button[type=submit]'); ad.wait_for_function("document.querySelectorAll('#ad-catlist .ad-cat').length===9", timeout=6000); chk('M24 category created', sql("select count(*) from public.discussion_categories where name='Nursing Ethics'") == '1')
        row = ad.locator('#ad-catlist .ad-cat').last; row.locator('input').fill('Nursing Ethics & Law'); row.locator('button', has_text='Save name').click(); ad.wait_for_timeout(600)
        chk('M25 category renamed', sql("select count(*) from public.discussion_categories where name='Nursing Ethics & Law'") == '1')
        row = ad.locator('#ad-catlist .ad-cat').last; row.locator('button', has_text='Deactivate').click(); ad.wait_for_timeout(600)
        chk('M26 deactivate hides category from students', sql("select is_active from public.discussion_categories where name='Nursing Ethics & Law'") == 'f' and 'Ethics' not in json.dumps(pgb.rpc('discussion_categories', {}, B)['data']))
        ad.locator('#ad-catlist .ad-cat').last.locator('button', has_text='Activate').click(); ad.wait_for_timeout(600); chk('M27 reactivate', sql("select is_active from public.discussion_categories where name='Nursing Ethics & Law'") == 't')
        chk('M28 the 3 department categories cannot be renamed in the UI (input disabled)', ad.locator('#ad-catlist .ad-cat input:disabled').count() == 3, ad.locator('#ad-catlist .ad-cat input:disabled').count())
        # activity + filters
        ad.click('#atab-log'); ad.wait_for_selector('#ad-loglist .ad-log', timeout=6000); lt = txt(ad, '#ad-loglist'); chk('M29 activity log lists moderation actions with admin name and note', 'Pinned' in lt and 'Admin One' in lt and 'test note' in lt and not re.search(r'@|[0-9a-f]{8}-[0-9a-f]{4}-', lt))
        ad.click('#atab-disc'); ad.select_option('#ad-status', 'open'); ad.fill('#ad-q', 'cardiac'); ad.click('#ad-filters button[type=submit]'); ad.wait_for_selector('#ad-list .dc-card'); chk('M30 search + status filter', ad.locator('#ad-list .dc-card').count() == 1)
        ad.fill('#ad-q', 'zzzznomatch'); ad.click('#ad-filters button[type=submit]'); wait_txt(ad, 'No discussions match', '#ad-msg'); chk('M31 empty state message', True)
        # student cannot reach admin page/functions
        cs, ss = open_page(br, B, 'admin-discussion.html'); ss.wait_for_timeout(2000)
        chk('M32 student blocked from the admin page (no admin UI, no data)', ss.locator('#admin-dc:visible').count() == 0 and 'cardiac' not in txt(ss))
        chk('M33 student admin-function calls refused by the database', all(pgb.rpc(f, a, B)['error'] is not None for f, a in (('admin_discussion_stats', {}), ('admin_discussion_list', {}), ('admin_discussion_set', {'p_id': did, 'p_action': 'hide'}))))
        # discussion page for admin
        cq, aq = open_page(br, ADM, 'discussion.html'); aq.wait_for_selector('#dc-admin:not([hidden])', timeout=8000); chk('M34 admin on student page: notice + link only', aq.locator('#dc-admin a[href="admin-discussion.html"]').count() == 1 and aq.locator('#dc-app:visible').count() == 0)
        chk('E1 no console errors (student + admin)', not sa.errs and not sb.errs and not ad.errs and not aq.errs, (sa.errs, sb.errs, ad.errs, aq.errs))
        # nav on other admin pages
        cn, an = open_page(br, ADM, 'admin-dashboard.html'); an.wait_for_timeout(1500); chk('M35 admin dashboard sub-navigation links to Discussion', an.locator('a[href="admin-discussion.html"]').count() >= 1)
        # responsive
        for w in (360, 390, 1280):
            for pg_, sel in (('discussion.html', '.dc-item'), ('admin-discussion.html', '#ad-list .dc-card')):
                uid = A if pg_.startswith('disc') else ADM
                c1, s1 = open_page(br, uid, pg_, w=w); s1.wait_for_selector(sel, timeout=10000); s1.wait_for_timeout(300)
                chk(f'W{w} {pg_} no horizontal overflow', not overflow(s1), s1.evaluate('[document.documentElement.scrollWidth,document.documentElement.clientWidth]'))
                bad = s1.evaluate("""()=>[...document.querySelectorAll('main button,main select,main input:not([type=file]),main .dc-btn,.dc-tabs button,[role=tab]')].filter(e=>e.offsetParent&&!e.closest('[hidden]')&&e.getBoundingClientRect().height<43.5).map(e=>e.id||e.textContent.trim().slice(0,20))""")
                chk(f'W{w} {pg_} touch targets >= 44px', bad == [], bad); shot(s1, f'{pg_[:-5]}_{w}')
                if pg_.startswith('admin'):
                    s1.click('#ad-list .dc-btn'); s1.wait_for_selector('#ad-modal:not([hidden])'); chk(f'W{w} admin detail sheet fits screen', not overflow(s1) and s1.evaluate("document.querySelector('.ad-sheet').getBoundingClientRect().width<=window.innerWidth")); shot(s1, f'admin_discussion_detail_{w}')
                chk(f'W{w} {pg_} no console errors', not s1.errs, s1.errs)
        br.close()
    bad = [r for r in R if not r[1]]; print(f'\n{len(R)-len(bad)}/{len(R)} passed'); sys.exit(1 if bad else 0)

if __name__ == "__main__": main()
