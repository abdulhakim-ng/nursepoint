"""TEST-ONLY: throwaway local PostgreSQL (NOT Supabase) loaded with the real migrations, plus a bridge so the mocked browser client
can call the real Event Center database functions. Run as root (cluster is created as the postgres user)."""
import os, subprocess, glob, tempfile, shutil, json, re, atexit

PORT = 54331
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE); DBT = os.path.join(ROOT, 'supabase', 'tests')
PGBIN = sorted(glob.glob('/usr/lib/postgresql/*/bin'), key=lambda p: [int(x) for x in re.findall(r'\d+', p)])[-1]
DIR = None
ENV = None

def start():
    global DIR, ENV
    DIR = tempfile.mkdtemp(); shutil.chown(DIR, user='postgres')
    subprocess.run(f"su postgres -c \"{PGBIN}/initdb -D {DIR}/data -A trust >/dev/null\"", shell=True, check=True)
    subprocess.run(f"su postgres -c \"{PGBIN}/pg_ctl -D {DIR}/data -o '-p {PORT} -k {DIR}' -l {DIR}/log -w start >/dev/null\"", shell=True, check=True)
    atexit.register(stop)
    ENV = dict(os.environ, PGHOST=DIR, PGPORT=str(PORT), PGUSER='postgres')
    subprocess.run(['psql', '-qX', '-d', 'postgres', '-c', 'create database np_browser'], env=ENV, check=True, capture_output=True)
    ENV['PGDATABASE'] = 'np_browser'
    subprocess.run(['psql', '-qX', '-v', 'ON_ERROR_STOP=1', '-f', os.path.join(DBT, 'local_supabase_stub.sql')], env=ENV, check=True, capture_output=True)
    r = subprocess.run(['psql', '-qX', '-v', 'ON_ERROR_STOP=1', '-f', os.path.join(DBT, 'pg_bridge_setup.sql')], env=ENV, cwd=DBT, capture_output=True, text=True)
    if r.returncode: raise RuntimeError(r.stderr[-2000:])

def stop():
    global DIR
    if DIR:
        subprocess.run(f"su postgres -c \"{PGBIN}/pg_ctl -D {DIR}/data -m immediate stop >/dev/null\"", shell=True)
        shutil.rmtree(DIR, ignore_errors=True); DIR = None

def run(sql, uid=None, role=None):
    """Run SQL as a user (authenticated) / anon (uid None, role 'anon') / superuser (role 'super'). Returns (rows_text, err)"""
    pre = ''
    if role == 'super': pre = "select set_config('request.jwt.claims','',false);"
    elif uid: pre = f"set role authenticated; select set_config('request.jwt.claims', '{json.dumps({'sub': uid, 'role': 'authenticated'})}', false);"
    else: pre = "set role anon; select set_config('request.jwt.claims','',false);"
    script = f"\\set VERBOSITY verbose\n\\o /dev/null\n{pre}\n\\o\n{sql}\n"
    r = subprocess.run(['psql', '-qXAt', '-v', 'ON_ERROR_STOP=1'], input=script, env=ENV, capture_output=True, text=True)
    if r.returncode:
        m = re.search(r'ERROR:\s+([0-9A-Z]{5}):\s+(.*)', r.stderr)
        return None, ((m.group(1), m.group(2).strip()) if m else ('XX000', r.stderr.strip()[:300]))
    return r.stdout.strip(), None

def q(sql): out, e = run(sql, role='super'); assert e is None, e; return out

_sig = {}
def sig(name):
    if name not in _sig:
        out = q(f"select coalesce(string_agg(coalesce(a.n,'') || ':' || a.t, ',' order by a.i), '') || '|' || max(p.proretset::text) || '|' || max(format_type(p.prorettype,null)) from pg_proc p left join lateral (select i, (p.proargnames)[i] n, format_type((string_to_array(p.proargtypes::text,' '))[i]::oid, null) t from generate_series(1, p.pronargs) i) a on true where p.pronamespace='public'::regnamespace and p.proname='{name}'")
        _sig[name] = out
    return _sig[name]

def lit(v, typ):
    if v is None: return 'null'
    if typ in ('jsonb', 'json'): return "$j$" + json.dumps(v) + "$j$::" + typ
    if typ.endswith('[]'):
        return "'{" + ','.join(json.dumps(x) if isinstance(x, str) else str(x) for x in v) + "}'::" + typ
    if isinstance(v, bool): return 'true' if v else 'false'
    if isinstance(v, (int, float)): return str(v)
    return "$s$" + str(v) + "$s$::" + typ

def rpc(name, args, uid):
    # test-only storage emulation: the REAL storage policies of migration 0033 run in PostgreSQL
    if name == '__storage_put':
        meta = {'mimetype': args['mime'], 'size': args['size']}
        out, e = run(f"insert into storage.objects (bucket_id, name, owner, metadata) values ('discussion-attachments', {lit(args['path'], 'text')}, auth.uid(), {lit(meta, 'jsonb')});", uid=uid)
        return {'data': None, 'error': ({'code': e[0], 'message': e[1]} if e else None)}
    if name == '__storage_can_read':
        out, e = run(f"select public.discussion_storage_can_read({lit(args['path'], 'text')});", uid=uid)
        return {'data': (out.strip().split('\n')[-1] == 't') if not e else None, 'error': ({'code': e[0], 'message': e[1]} if e else None)}
    if name == '__storage_remove':
        out, e = run(f"with d as (delete from storage.objects where bucket_id = 'discussion-attachments' and name = {lit(args['path'], 'text')} returning 1) select count(*) from d;", uid=uid)
        return {'data': (out.strip().split('\n')[-1] == '1') if not e else None, 'error': ({'code': e[0], 'message': e[1]} if e else None)}
    s = sig(name)
    if not s: return {'data': None, 'error': {'code': '404', 'message': 'unknown function', 'status': 404}}
    argpart, retset, rett = s.split('|')
    types = dict(a.split(':', 1) for a in argpart.split(',') if a)
    call = ', '.join(f'{k} => {lit(v, types.get(k, "text"))}' for k, v in args.items() if k in types)
    fn = f'public.{name}({call})'
    if retset == 'true': sql = f"select coalesce(jsonb_agg(to_jsonb(f)), '[]'::jsonb) from {fn} f;"
    elif rett == 'void': sql = f"select {fn};"
    else: sql = f"select to_jsonb({fn});"
    out, e = run(sql, uid=uid)
    if e: return {'data': None, 'error': {'code': e[0], 'message': e[1], 'status': 400}}
    return {'data': (json.loads(out.split('\n')[-1]) if out and rett != 'void' else None), 'error': None}
