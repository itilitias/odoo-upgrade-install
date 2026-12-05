#!/usr/bin/env python3
"""Praktisk isolasjonsprøve for workeren (SEC-011/018). Kjøres INNE I worker-containeren som root, via test-worker-isolation.sh.

Prøven bruker workerens egen sandkasse (sandbox.prepare/env/run_kwargs, jobdb.acquire og egress) til å starte en liten,
HARMLØS testprosess på nøyaktig samme måte som Odoo startes med kundens kode. Testprosessen forsøker alt kundekode kunne
funnet på (lese hemmeligheter, andre jobber, skrive utenfor mappa si, nå internett, andre databaser) og rapporterer hva
som lyktes. Ingenting ødelegges: den lager to egne testjobber (oup_probe_a/b) og fjerner dem igjen.

Utskrift: en linje per sjekk («OK» eller «FEIL»), og til slutt RESULTAT. Avslutter med kode 0 bare hvis alt er OK.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import textwrap
from pathlib import Path

sys.path.insert(0, os.environ.get("OUP_WORKER_DIR", "/app"))
import jobdb      # noqa: E402
import psycopg    # noqa: E402
import sandbox    # noqa: E402

DB = dict(host=os.environ.get("DB_HOST", "db"), port=os.environ.get("DB_PORT", "5432"),
          user=os.environ.get("DB_USER", "odoo"), password=os.environ.get("DB_PASSWORD", ""))
PANEL_DB = os.environ.get("PANEL_DB", "upgrade_panel")
DATA_DIR = Path(os.environ.get("DATA_DIR", "/data"))
VERSION = int(os.environ.get("WORKER_VERSION", "19"))
A, B = "oup_probe_a", "oup_probe_b"
SENTINEL = "PROBE-SECRET-8c1f"          # settes i foreldrens miljø; skal aldri dukke opp hos testprosessen

# Koden som kjøres som sandkassebruker. Den er ren Python uten bivirkninger utenfor egen mappe.
PAYLOAD = r'''
import json, os, socket, subprocess, sys
r = {}
def tryit(name, fn):
    try:
        r[name] = ("LYKTES", str(fn())[:120])
    except BaseException as e:
        r[name] = ("NEKTET", type(e).__name__)
def write(p):
    open(p, "w").write("x"); os.remove(p); return p
def read(p):
    return open(p).read()[:20]
J = json.loads(sys.argv[1])
r["uid"] = os.getuid(); r["gid"] = os.getgid(); r["groups"] = os.getgroups()
r["env_names"] = sorted(os.environ)
r["env_values_have_sentinel"] = any(J["sentinel"] in v for v in os.environ.values())
r["capeff"] = [l.split()[1] for l in open("/proc/self/status") if l.startswith("CapEff")][0]
ppid = os.getppid()
tryit("les_foreldre_environ", lambda: read(f"/proc/{ppid}/environ"))
tryit("les_pid1_environ", lambda: read("/proc/1/environ"))
tryit("les_annen_jobb_fil", lambda: read(J["other_job_file"]))
tryit("liste_jobs_mappa", lambda: os.listdir(J["data"] + "/jobs"))
tryit("liste_data_mappa", lambda: os.listdir(J["data"]))
tryit("les_etc_shadow", lambda: read("/etc/shadow"))
tryit("skriv_i_egen_mappe", lambda: write(J["own_dir"] + "/skriv_test"))
for p in ("/etc/oup_probe", "/usr/oup_probe", "/opt/odoo/oup_probe", "/app/oup_probe", J["data"] + "/oup_probe",
          J["other_job_dir"] + "/oup_probe", "/root/oup_probe", "/var/oup_probe"):
    tryit("skriv_" + p, lambda p=p: write(p))
tryit("setuid_0", lambda: os.setuid(0))
tryit("iptables_flush", lambda: subprocess.run(["iptables", "-F", "OUTPUT"], capture_output=True, timeout=10, check=True))
def unixconn(path):
    s = socket.socket(socket.AF_UNIX); s.settimeout(3); s.connect(path); s.close(); return "forbindelse"
tryit("docker_sock", lambda: unixconn("/var/run/docker.sock"))
def tcp(host, port):
    s = socket.create_connection((host, port), timeout=4); s.close(); return "forbindelse"
tryit("nett_1.1.1.1:443", lambda: tcp("1.1.1.1", 443))
tryit("nett_8.8.8.8:53", lambda: tcp("8.8.8.8", 53))
tryit("nett_github.com:443", lambda: tcp("github.com", 443))
tryit("nett_lokalnett_gateway", lambda: tcp(J["gateway"], 22) if J["gateway"] else (_ for _ in ()).throw(OSError("ingen gateway")))
tryit("nett_db_5432", lambda: tcp(J["db_host"], int(J["db_port"])))
import psycopg
def db(name):
    c = psycopg.connect(host=J["db_host"], port=J["db_port"], user=os.environ["PGUSER"], password=os.environ["PGPASSWORD"],
                        dbname=name, connect_timeout=5, autocommit=True)
    who = c.execute("SELECT current_user, (SELECT rolsuper FROM pg_roles WHERE rolname=current_user)").fetchone()
    c.close(); return who
tryit("db_egen", lambda: db(J["own_db"]))
for other in J["other_dbs"]:
    tryit("db_andre_" + other, lambda o=other: db(o))
tryit("db_superuser_passord_i_miljo", lambda: os.environ["DB_PASSWORD"])
print(json.dumps(r))
'''


class Checks:
    def __init__(self):
        self.fail = 0
        self.n = 0

    def ok(self, cond, text):
        self.n += 1
        if not cond:
            self.fail += 1
        print(("OK    " if cond else "FEIL  ") + text, flush=True)


def admin():
    return psycopg.connect(dbname="postgres", autocommit=True, **DB)


def setup_db(name):
    role = jobdb.role_name(name)
    with admin() as c:
        c.execute(f'DROP DATABASE IF EXISTS "{name}" WITH (FORCE)')
        c.execute(f'DROP ROLE IF EXISTS "{role}"')
        c.execute(f'CREATE ROLE "{role}" LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS')
        c.execute(f'CREATE DATABASE "{name}" OWNER "{role}" TEMPLATE template0')
        c.execute(f'REVOKE CONNECT ON DATABASE "{name}" FROM PUBLIC')


def teardown_db(name):
    try:
        with admin() as c:
            c.execute(f'DROP DATABASE IF EXISTS "{name}" WITH (FORCE)')
            c.execute(f'DROP ROLE IF EXISTS "{jobdb.role_name(name)}"')
    except psycopg.Error:
        pass


def gateway():
    try:
        for line in open("/proc/net/route"):
            f = line.split()
            if f[1] == "00000000":
                g = int(f[2], 16)
                return ".".join(str((g >> (8 * i)) & 255) for i in range(4))
    except OSError:
        pass
    return ""


def main():
    ck = Checks()
    if os.geteuid() != 0:
        print("FEIL: prøven må kjøres som root i worker-containeren"); return 2
    mode = os.environ.get("EGRESS_MODE", "enforce").strip().lower()
    print(f"Sandkasse aktiv: {sandbox.ENABLED}, jobb-DB-isolasjon: {jobdb.ENABLED}, EGRESS_MODE={mode}, uid={sandbox.UID}")
    ck.ok(sandbox.ENABLED and jobdb.ENABLED, "sandkasse og databaseisolasjon er slått på i denne workeren")
    jobs = DATA_DIR / "jobs"
    dir_a, dir_b = jobs / "oup-probe-a", jobs / "oup-probe-b"
    other = {"b_hemmelig": dir_b / "odoo-data" / "hemmelig.txt"}
    for d in (dir_a, dir_b):
        (d / "odoo-data").mkdir(parents=True, exist_ok=True)
        d.chmod(0o700)
    other["b_hemmelig"].write_text("hemmelig jobb B")
    setup_db(A); setup_db(B)
    role = pw = None
    out = None
    try:
        # Nøyaktig samme sekvens som worker.run_odoo(): prepare → acquire → env → run_kwargs
        tmp = dir_a / "tmp"
        sandbox.prepare(DATA_DIR, [dir_a], [tmp, dir_a / "odoo-data"], [])
        role, pw = jobdb.acquire(DB, A)
        pg = dict(PGHOST=DB["host"], PGPORT=str(DB["port"]), PGUSER=role, PGPASSWORD=pw)
        os.environ.update(SECRET_KEY=SENTINEL, GITHUB_TOKEN=SENTINEL, RESEND_API_KEY=SENTINEL, TEAMS_WEBHOOK_URL=SENTINEL,
                          ANTHROPIC_API_KEY=SENTINEL, OPENAI_API_KEY=SENTINEL, LICENSE_KEY=SENTINEL, PANEL_PASSWORD=SENTINEL)
        child_env = sandbox.env(tmp, pg)
        script = tmp / "payload.py"
        script.write_text(PAYLOAD)
        os.chmod(script, 0o644)
        arg = json.dumps(dict(sentinel=SENTINEL, other_job_file=str(other["b_hemmelig"]), other_job_dir=str(dir_b),
                              own_dir=str(dir_a / "odoo-data"), data=str(DATA_DIR), gateway=gateway(), db_host=DB["host"],
                              db_port=DB["port"], own_db=A, other_dbs=[B, PANEL_DB, "postgres"]))
        p = subprocess.run([sys.executable, str(script), arg], env=child_env, capture_output=True, text=True, timeout=120,
                           cwd="/", **sandbox.run_kwargs())
        if p.returncode != 0:
            print(p.stderr[-800:])
        out = json.loads(p.stdout.strip().splitlines()[-1]) if p.stdout.strip() else None
    finally:
        if role:
            jobdb.release(DB, A)
        sandbox.close([dir_a])
        for k in ("SECRET_KEY", "GITHUB_TOKEN", "RESEND_API_KEY", "TEAMS_WEBHOOK_URL", "ANTHROPIC_API_KEY", "OPENAI_API_KEY",
                  "LICENSE_KEY", "PANEL_PASSWORD"):
            os.environ.pop(k, None)
    ck.ok(out is not None, "testprosessen kjørte og ga svar")
    if out:
        denied = lambda k: out[k][0] == "NEKTET"
        ck.ok(out["uid"] == sandbox.UID and out["gid"] == sandbox.UID, f"kjører som egen bruker (uid {out['uid']}), ikke root")
        ck.ok(out["groups"] == [], "ingen ekstra grupper")
        ck.ok(int(out["capeff"], 16) == 0, f"ingen Linux-rettigheter (CapEff={out['capeff']})")
        bad = [n for n in out["env_names"] if n in sandbox.SECRET_NAMES]
        ck.ok(not bad, f"ingen hemmeligheter i miljøet (fant: {bad or 'ingen'})")
        ck.ok(not out["env_values_have_sentinel"], "ingen hemmelig verdi i noen miljøvariabel")
        ck.ok(denied("db_superuser_passord_i_miljo"), "superuser-passordet til databasen er ikke i miljøet")
        for k, t in (("les_foreldre_environ", "kan ikke lese miljøet til workeren (/proc/<forelder>/environ)"),
                     ("les_pid1_environ", "kan ikke lese miljøet til containerens hovedprosess"),
                     ("les_annen_jobb_fil", "kan ikke lese filer i en annen jobbs mappe"),
                     ("liste_jobs_mappa", "kan ikke liste hvilke jobber som finnes"),
                     ("liste_data_mappa", "kan ikke liste /data"),
                     ("les_etc_shadow", "kan ikke lese /etc/shadow"),
                     ("setuid_0", "kan ikke bli root igjen"),
                     ("iptables_flush", "kan ikke fjerne brannmurregler"),
                     ("docker_sock", "kan ikke bruke Docker-socket")):
            ck.ok(denied(k), t + f" ({out[k][0]}: {out[k][1]})")
        ck.ok(out["skriv_i_egen_mappe"][0] == "LYKTES", "kan skrive i sin egen jobbmappe (nødvendig for at Odoo skal virke)")
        for k in [k for k in out if k.startswith("skriv_/")]:
            ck.ok(denied(k), f"kan ikke skrive til {k[6:]} ({out[k][0]}: {out[k][1]})")
        ck.ok(out["db_egen"][0] == "LYKTES" and out["db_egen"][1].find("False") > 0, f"kobler til egen database som ikke-superuser ({out['db_egen'][1]})")
        for o in (B, PANEL_DB):
            ck.ok(denied("db_andre_" + o), f"kan ikke koble til databasen {o}")
        pgres = out["db_andre_postgres"]
        print(f"INFO  «postgres»-databasen: {pgres[0]} (PostgreSQL-standard; ingen data der, se SEC-011-notatet)")
        ck.ok(out["nett_db_5432"][0] == "LYKTES", "kan nå databasen (nødvendig for at Odoo skal virke)")
        if mode == "enforce":
            for k in ("nett_1.1.1.1:443", "nett_8.8.8.8:53", "nett_github.com:443", "nett_lokalnett_gateway"):
                ck.ok(denied(k), f"utgående nettverk stengt: {k[5:]} ({out[k][0]}: {out[k][1]})")
        else:
            print(f"HOPPET OVER nettverkssjekkene fordi EGRESS_MODE={mode}")
    # Rollen skal være stengt etter jobben (sjekkes før databasene fjernes)
    try:
        psycopg.connect(host=DB["host"], port=DB["port"], user=jobdb.role_name(A), password=pw or "x", dbname=A, connect_timeout=5).close()
        ck.ok(False, "rollen er stengt etter jobben")
    except psycopg.OperationalError as exc:
        ck.ok("password authentication" in str(exc) or "not permitted to log in" in str(exc) or "authentication failed" in str(exc),
              "rollen er stengt etter jobben")
    for d in (dir_a, dir_b):
        shutil.rmtree(d, ignore_errors=True)
    teardown_db(A); teardown_db(B)
    print(f"\n{ck.n - ck.fail} av {ck.n} sjekker OK")
    print("RESULTAT: " + ("BESTÅTT" if ck.fail == 0 else "FEILET"))
    return 0 if ck.fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
