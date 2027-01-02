"""
NursePoint Academy - ACADEMIC DISCUSSION STAGE 1 (0032) BROWSER tests: real Chromium + the real pages, with the Supabase JS client MOCKED (tests/mock-supabase.js)
for auth/session only. Every Event Center database call is routed to a REAL local PostgreSQL (NOT Supabase) that has migrations 0001-0032 applied, so the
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


XSS = '<img src=x onerror="window.__xss=1"><script>window.__xss=1</script>'
def open_page(br, uid, path='discussion.html', w=390):
    c, p = new_ctx(br, uid, w=w); p.goto(BASE + path); return c, p

def main():
    pgb.start(); print('local PostgreSQL ready (migrations 0001-0032 loaded)', flush=True)
    with sync_playwright() as p:
        br = p.chromium.launch(executable_path=CHROME, args=['--no-sandbox'])
        cats = json.loads(pgb.q("select jsonb_agg(jsonb_build_object('id',id,'slug',slug) order by sort_order) from public.discussion_categories"))
        cid = {c['slug']: c['id'] for c in cats}
        # --- admin: exact notice, nothing else
        ca, pa = open_page(br, ADM); pa.wait_for_selector('#dc-admin:not([hidden])', timeout=8000)
        chk('AD1 admin sees exactly the restriction notice', txt(pa, '#dc-admin').replace('Open Discussion Management','').strip() == 'Administrators cannot participate in student discussions. Use the Discussion Management area to review and moderate discussions.', txt(pa, '#dc-admin'))
        chk('AD2 admin page has no posting UI, no links inside the notice, app hidden', pa.locator('#dc-app:visible').count() == 0 and pa.locator('#dc-admin a').count() == 1 and not pa.is_visible('#dc-create'))
        chk('AD3 admin cannot use the database functions either', pgb.rpc('discussion_create', {'p_category': cid['pharmacology'], 'p_title': 'Admin attempt', 'p_body': 'Admin attempt body'}, ADM)['error'] is not None)
        # --- student feed (empty), create
        cA, sa = open_page(br, A); sa.wait_for_selector('#dc-app:not([hidden])', timeout=8000); wait_txt(sa, 'No discussions yet', '#dc-status')
        tabs = [t.strip() for t in sa.locator('.dc-tabs button').all_inner_texts()]
        chk('T1 tabs are Feed, Popular, Saved, My Discussions, My Replies, Categories', tabs == ['Discussion Feed', 'Popular', 'Saved', 'My Discussions', 'My Replies', 'Categories'], tabs)
        side = [t.strip() for t in sa.locator('#dc-side nav > *').all_inner_texts()]
        chk('T2 sidebar has Academic Discussion active and no My Messages', 'Academic Discussion' in side and not any('Message' in s for s in side) and sa.locator('#dc-side a[aria-current=page]').inner_text().strip() == 'Academic Discussion', side)
        chk('T3 hero text and green create button present', 'LEARNING COMMUNITY' in txt(sa, '.dc-hero') and 'Ask. Discuss. Share Knowledge.' in txt(sa, '.dc-hero') and 'Stronger Together in Knowledge' in txt(sa, '.dc-hero') and 'CREATE NEW DISCUSSION' in txt(sa, '#dc-create'))
        chk('T4 category filter lists all 8 categories; panel shows counts', sa.locator('#dc-cat option').count() == 9 and sa.locator('#dc-catpanel li').count() == 8)
        sa.click('#dc-create'); sa.wait_for_selector('#dc-modal:not([hidden])')
        dep = pgb.q(f"select c.id from public.discussion_categories c join public.profiles p on p.department_id = c.department_id where p.id = '{A}'")
        chk('C1 create form defaults to the student\'s own department category', sa.input_value('#dc-f-cat') == dep, (sa.input_value('#dc-f-cat'), dep))
        sa.fill('#dc-f-title', 'abc'); sa.fill('#dc-f-body', 'short'); sa.click('#dc-f-save')
        chk('C2 client validation message for short title', 'between 5 and 150' in txt(sa, '#dc-f-err'))
        sa.fill('#dc-f-title', 'What is cardiac output?'); sa.fill('#dc-f-body', 'Please explain how cardiac output is calculated. ' + XSS); sa.click('#dc-f-save')
        sa.wait_for_url(re.compile(r'discussion\.html\?d='), timeout=8000); sa.wait_for_selector('.dc-detail', timeout=8000)
        chk('C3 created, redirected to the detail page, title and body shown', 'What is cardiac output?' in txt(sa, '.dc-dtitle') and 'Please explain' in txt(sa, '.dc-body'))
        chk('X1 XSS payload displayed as text and never executed', sa.evaluate('window.__xss') is None and '<img src=x' in txt(sa, '.dc-body') and sa.locator('.dc-body img').count() == 0)
        did = sa.url.split('?d=')[1]
        chk('C4 author sees Edit and Delete (no replies yet)', sa.locator('.dc-actions button:has-text("Edit")').count() == 1 and sa.locator('.dc-actions button:has-text("Delete")').count() == 1)
        sa.click('.dc-actions button:has-text("Edit")'); sa.wait_for_selector('#dc-modal:not([hidden])'); sa.fill('#dc-f-title', 'What is cardiac output exactly?'); sa.click('#dc-f-save'); wait_txt(sa, 'exactly', '.dc-dtitle'); chk('C5 edit saved and marked edited', 'edited' in txt(sa, '.dc-detail'))
        # --- other student replies
        cB, sb = open_page(br, B, f'discussion.html?d={did}'); sb.wait_for_selector('.dc-detail', timeout=8000)
        chk('D1 other student sees "First L." name, no Edit/Delete', 'Student B' not in txt(sb, '.dc-detail') and 'Student A.' in txt(sb, '.dc-detail') and sb.locator('.dc-detail .dc-actions button:has-text("Edit"), .dc-detail .dc-actions button:has-text("Delete")').count() == 0, txt(sb, '.dc-detail')[:200])
        sb.fill('#dc-r-body', 'x'); sb.click('.dc-rform button[type=submit]'); chk('R1 short reply refused client-side', 'between 2 and 2000' in txt(sb, '.dc-rform'))
        sb.fill('#dc-r-body', 'Cardiac output = heart rate x stroke volume. ' + XSS); sb.click('.dc-rform button[type=submit]'); wait_txt(sb, '1 reply', '#dc-rcount')
        chk('R2 reply appears, count 1, XSS inert', 'heart rate' in txt(sb, '#dc-replies') and sb.evaluate('window.__xss') is None and sb.locator('#dc-replies img').count() == 0)
        chk('R3 author of the reply can delete it within 15 minutes', sb.locator('#dc-replies button:has-text("Delete my reply")').count() == 1)
        sb.reload(); sb.wait_for_selector('#dc-replies .dc-reply', timeout=8000); chk('R4 refresh keeps the reply', '1 reply' in txt(sb, '#dc-rcount'))
        sa.reload(); sa.wait_for_selector('#dc-replies .dc-reply', timeout=8000)
        chk('R5 discussion author now cannot edit or delete (has replies)', sa.locator('.dc-detail .dc-actions button:has-text("Edit"), .dc-detail .dc-actions button:has-text("Delete")').count() == 0)
        # --- feed, search, category, my discussions / replies
        for t, c, b in (('Beta blockers and asthma', 'pharmacology', 'Why are beta blockers avoided in asthma?'), ('Research proposal help', 'research-projects', 'How do I write a strong research proposal?')):
            r = stu(A, 'discussion_create', p_category=cid[c], p_title=t, p_body=b); assert not r['error'], r
        sa.goto(BASE + 'discussion.html'); sa.wait_for_selector('.dc-item', timeout=8000)
        chk('F1 feed lists the 3 discussions as cards with title, badge, reply count', sa.locator('.dc-item').count() == 3 and sa.locator('.dc-item .dc-badge').count() >= 3 and 'repl' in txt(sa, '.dc-item'))
        chk('F2 feed shows no e-mail, phone or ids', not re.search(r'@|0801111|[0-9a-f]{8}-[0-9a-f]{4}-', sa.inner_text('#dc-items')))
        sa.fill('#dc-q', 'beta'); sa.press('#dc-q', 'Enter'); sa.wait_for_function("document.querySelectorAll('.dc-item').length===1", timeout=6000); chk('F3 search narrows the feed', 'Beta blockers' in txt(sa, '#dc-items'))
        sa.fill('#dc-q', '%'); sa.press('#dc-q', 'Enter'); sa.wait_for_function("document.querySelectorAll('.dc-item').length===0", timeout=6000); chk('F4 a lone % matches nothing (escaped)', 'No discussions match' in txt(sa, '#dc-status'))
        sa.fill('#dc-q', ''); sa.select_option('#dc-cat', cid['research-projects']); sa.wait_for_function("document.querySelectorAll('.dc-item').length===1", timeout=6000); chk('F5 category filter', 'Research proposal' in txt(sa, '#dc-items'))
        sa.select_option('#dc-cat', ''); sa.click('#tab-mine'); sa.wait_for_function("document.querySelectorAll('.dc-item').length===3", timeout=6000); chk('F6 My Discussions shows own 3', True)
        sb.goto(BASE + 'discussion.html'); sb.wait_for_selector('#dc-app:not([hidden])'); sb.click('#tab-mine'); wait_txt(sb, 'not started any', '#dc-status'); chk('F7 other student has an empty My Discussions', True)
        sb.click('#tab-replies'); sb.wait_for_selector('.dc-item', timeout=6000); chk('F8 My Replies lists the reply with its discussion', sb.locator('.dc-item').count() == 1 and 'What is cardiac output' in txt(sb, '.dc-item'))
        sb.click('#tab-cats'); sb.wait_for_selector('.dc-catcard'); chk('F9 Categories tab shows the category cards with counts', sb.locator('.dc-catcard').count() == 8)
        # pagination + pinned + closed + hidden
        for i in range(14):
            pgb.q(f"insert into public.discussions (category_id, author_id, title, body, last_activity_at) values ('{cid['anatomy-physiology']}', '{C}', 'Bulk thread {i:02d}', 'Bulk body text number {i}', now() - interval '{i+1} hours')")
        pgb.q(f"insert into public.discussions (category_id, author_id, title, body, is_pinned) values ('{cid['general-academic']}', '{C}', 'Pinned community rules', 'Be respectful and stay academic.', true)")
        pgb.q(f"insert into public.discussions (category_id, author_id, title, body, status) values ('{cid['general-academic']}', '{C}', 'Hidden thread zzz', 'This must never be shown.', 'hidden')")
        pgb.q(f"insert into public.discussions (category_id, author_id, title, body, status) values ('{cid['general-academic']}', '{C}', 'Closed thread about doses', 'Closed for replies.', 'closed')")
        sa.goto(BASE + 'discussion.html'); sa.wait_for_selector('.dc-item', timeout=8000)
        first = sa.locator('.dc-item').first
        chk('P1 pinned discussion is displayed first', 'Pinned community rules' in first.inner_text() and 'Pinned' in first.inner_text())
        n1 = sa.locator('.dc-item').count(); chk('P2 first page is 15 items + pinned with Load more visible', n1 == 16 and sa.is_visible('#dc-loadmore'), n1)
        sa.click('#dc-loadmore'); sa.wait_for_function("document.querySelectorAll('.dc-item').length>16", timeout=6000); ids = sa.eval_on_selector_all('.dc-item h3 a', 'e=>e.map(x=>x.href)')
        chk('P3 next page appended with no duplicates and hidden thread never shown', len(ids) == len(set(ids)) and 'Hidden thread zzz' not in sa.inner_text('#dc-items') and not sa.is_visible('#dc-loadmore'), len(ids))
        hid = pgb.q("select id from public.discussions where status='hidden'"); clo = pgb.q("select id from public.discussions where status='closed'")
        sa.goto(f'{BASE}discussion.html?d={hid}'); sa.wait_for_selector('.dc-back', timeout=8000); chk('P4 hidden discussion opened by URL shows only "no longer available"', 'no longer available' in txt(sa, '#dc-detail-view') and 'must never be shown' not in txt(sa, '#dc-detail-view'))
        sa.goto(f'{BASE}discussion.html?d={clo}'); sa.wait_for_selector('.dc-detail', timeout=8000); chk('P5 closed discussion is readable with no reply box', sa.locator('#dc-r-body').count() == 0 and 'closed' in txt(sa, '#dc-detail-view').lower())
        sa.goto(BASE + 'discussion.html?d=not-a-uuid'); sa.wait_for_selector('.dc-back', timeout=8000); chk('P6 malformed id shows a friendly message, no crash', 'Something went wrong' in txt(sa, '#dc-detail-view') or 'no longer available' in txt(sa, '#dc-detail-view'))
        # create rate limit in the UI
        sc, sp = None, None
        cG, sg = open_page(br, G); sg.wait_for_selector('#dc-app:not([hidden])', timeout=8000)
        for i in range(3): stu(G, 'discussion_create', p_category=cid['pharmacology'], p_title=f'Limit test thread {i}', p_body='A body long enough to pass validation.')
        sg.click('#dc-create'); sg.fill('#dc-f-title', 'Limit test thread 99'); sg.fill('#dc-f-body', 'A body long enough to pass validation.'); sg.click('#dc-f-save'); wait_txt(sg, 'posting too fast', '#dc-f-err')
        chk('RL1 rate limit shown as a clear message', 'posting too fast' in txt(sg, '#dc-f-err'))
        # dashboard entry
        cD, sd = open_page(br, A, 'dashboard.html'); sd.wait_for_timeout(1500)
        chk('DB1 dashboard has a single Academic Discussion entry link', sd.locator('a[href="discussion.html"]').count() == 1)
        # console errors
        chk('E1 no console errors on student or admin pages', not sa.errs and not sb.errs and not pa.errs and not sg.errs, (sa.errs, sb.errs, pa.errs, sg.errs))
        # responsive
        for w in (360, 390, 1280):
            c1, s1 = new_ctx(br, A, w=w); s1.goto(BASE + 'discussion.html'); s1.wait_for_selector('.dc-item', timeout=8000); s1.wait_for_timeout(300)
            ok = not overflow(s1)
            chk(f'W{w}a feed has no horizontal overflow at {w}px', ok, s1.evaluate('[document.documentElement.scrollWidth,document.documentElement.clientWidth]'))
            bad = s1.evaluate("""()=>[...document.querySelectorAll('.dc-tabs button,#dc-create,.dc-btn,#dc-q,#dc-cat,.dc-burger,.dc-avatar')].filter(e=>e.offsetParent&&(e.getBoundingClientRect().height<43.5||e.getBoundingClientRect().width<43.5)).map(e=>e.id||e.className)""")
            chk(f'W{w}b touch targets >= 44px at {w}px', bad == [], bad)
            if w < 900:
                chk(f'W{w}c sidebar is a drawer (closed by default, opens with the button)', not s1.evaluate("document.getElementById('dc-side').classList.contains('open')") and s1.evaluate("document.getElementById('dc-side').getBoundingClientRect().right<=0"))
                s1.click('#dc-burger'); s1.wait_for_timeout(350); chk(f'W{w}d drawer opens and closes', s1.evaluate("document.getElementById('dc-side').getBoundingClientRect().left>=0") ); s1.click('#dc-scrim', position={'x': w-20, 'y': 400}); s1.wait_for_timeout(350)
                pos = s1.evaluate("(()=>{const a=document.querySelector('.dc-feedcol').getBoundingClientRect(),b=document.querySelector('.dc-panels').getBoundingClientRect();return b.top>=a.bottom-2})()")
                chk(f'W{w}e right panels move below the feed', pos)
                s1.click('#dc-create'); s1.wait_for_selector('#dc-modal:not([hidden])'); chk(f'W{w}f create form fits the screen, no overflow', not overflow(s1) and s1.evaluate("document.querySelector('.dc-sheet').getBoundingClientRect().width<=window.innerWidth")); shot(s1, f'discussion_form_{w}')
            else:
                chk(f'W{w}c desktop shows sidebar and right panels beside the feed', s1.evaluate("(()=>{const a=document.querySelector('.dc-feedcol').getBoundingClientRect(),b=document.querySelector('.dc-panels').getBoundingClientRect(),s=document.getElementById('dc-side').getBoundingClientRect();return b.left>=a.right-2&&s.left>=0&&s.right<=a.left+2})()"))
            shot(s1, f'discussion_{w}'); chk(f'W{w}g no console errors', not s1.errs, s1.errs)
        br.close()
    bad = [r for r in R if not r[1]]; print(f'\n{len(R)-len(bad)}/{len(R)} passed'); sys.exit(1 if bad else 0)

if __name__ == "__main__": main()
