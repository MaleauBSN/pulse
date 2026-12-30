#!/usr/bin/env python3
"""Essaie le vrai programme avec de vraies commandes. Lancer : swift build && python3 essais/essais.py

Chaque essai a son propre service, sur un autre port et avec une autre clé : le vrai service n'est pas touché."""
import contextlib, json, os, pathlib, pty, re, select, signal, socket, subprocess, sys, tempfile, time, traceback
from concurrent.futures import ThreadPoolExecutor

PULSE = str(pathlib.Path(__file__).resolve().parent.parent / ".build/debug/pulse")
ESSAIS = []
VIDE = {"v": 1, "actives": [], "finies": []}


def essai(f):
    ESSAIS.append(f)
    return f


PORTS = iter(range(20000 + os.getpid() % 20000, 60000))


def port_libre():
    """Hors de la zone que macOS distribue, et jamais deux fois le même : les essais tournent ensemble."""
    for port in PORTS:
        with socket.socket() as s:
            if s.connect_ex(("127.0.0.1", port)):
                return port


class Monde:
    """Un dossier, un port et, au besoin, un service."""

    def __init__(self, dossier, service):
        self.port, self.dossier = port_libre(), os.path.join(dossier, "reglages")
        self.env = {**os.environ, "PULSE_PORT": str(self.port), "PULSE_DOSSIER": self.dossier}
        self.service = None
        if service:
            self.service = subprocess.Popen([PULSE, "service"], env=self.env, stderr=subprocess.PIPE)
            attendre(lambda: self.service.poll() is not None or self.connexion() is not None)
            assert self.service.poll() is None, self.service.stderr.read().decode()

    def connexion(self):
        try:
            return socket.create_connection(("127.0.0.1", self.port), timeout=5)
        except OSError:
            return None

    @property
    def cle(self):
        return pathlib.Path(self.dossier, "cle").read_text()

    def suivre(self):
        s = self.connexion()
        s.sendall(json.dumps({"v": 1, "type": "suivre", "cle": self.cle}).encode() + b"\n")
        return s.makefile("rb")

    def vue(self):
        with self.suivre() as f:
            return json.loads(f.readline())

    def etat(self):
        v = self.vue()
        a = v.get("finie") or v.get("enCours")
        return a and a["etat"]

    def run(self, *commande, titre="Essai", **k):
        return subprocess.run([PULSE, "run", titre, "--", *commande], env=self.env, capture_output=True, timeout=20, **k)

    def ouvrir(self, *commande, **k):
        return subprocess.Popen([PULSE, "run", "Essai", "--", *commande], env=self.env, **k)


@contextlib.contextmanager
def monde(service=True):
    with tempfile.TemporaryDirectory() as d:
        m = Monde(d, service)
        try:
            yield m
        finally:
            if m.service:
                m.service.kill()
                m.service.wait()


def attendre(condition, delai=8):
    fin = time.monotonic() + delai
    while time.monotonic() < fin:
        if (r := condition()):
            return r
        time.sleep(.03)
    raise AssertionError("trop long")


def egal(a, b):
    assert a == b, f"{a!r} au lieu de {b!r}"


# ---- Rien ne change pour la commande

PAREIL = {
    "réussie": ["true"], "ratée": ["sh", "-c", "exit 3"], "code 255": ["sh", "-c", "exit 255"],
    "Ctrl+C": ["sh", "-c", "kill -INT $$"], "arrêt demandé": ["sh", "-c", "kill -TERM $$"], "tuée": ["sh", "-c", "kill -KILL $$"],
    "deux sorties": ["sh", "-c", "printf 'a\\377\\000b'; printf erreur >&2; exit 4"],
    "saisie": ["sh", "-c", "cat; echo fin"], "arguments": ["printf", "%s|", "", "a b", "*", "$HOME", "--", b"\xff\xfe"],
    "variables": ["sh", "-c", "echo $PWD $ESSAI"],
}


def pareil(service):
    with monde(service) as m:
        for nom, commande in PAREIL.items():
            env = {**m.env, "ESSAI": "oui"}
            k = dict(input=b"ligne 1\nligne \xff", capture_output=True, env=env, timeout=20)
            seule, avec = subprocess.run(commande, **k), subprocess.run([PULSE, "run", "Essai", "--", *commande], **k)
            egal((nom, avec.returncode, avec.stdout, avec.stderr), (nom, seule.returncode, seule.stdout, seule.stderr))


@essai
def pareil_avec_service():
    pareil(True)


@essai
def pareil_sans_service():
    pareil(False)


@essai
def fichier_herite():
    """« commande <(autre) » donne un fichier ouvert : il doit arriver jusqu'au programme."""
    with monde() as m:
        r, w = os.pipe()
        os.write(w, b"coucou")
        os.close(w)
        egal(m.run("cat", f"/dev/fd/{r}", pass_fds=[r]).stdout, b"coucou")


@essai
def plantage():
    """Un signal inattendu. Pas SEGV : macOS écrirait un rapport de plantage à chaque essai."""
    with monde() as m:
        egal(m.run("sh", "-c", "kill -USR1 $$").returncode, 158)
        egal(m.etat(), "rate")


@essai
def introuvable():
    with monde() as m:
        r = m.run("nexiste-pas-du-tout")
        egal(r.returncode, 127)
        assert b"introuvable" in r.stderr
        egal(m.run("/etc/hosts").returncode, 126)
        egal(m.etat(), None)


@essai
def mauvaise_ecriture():
    with monde(False) as m:
        for a in (["run"], ["run", "Tests"], ["run", "Tests", "--"], ["run", "npm", "test", "x", "--", "true"], ["autre"]):
            egal(subprocess.run([PULSE, *a], env=m.env, capture_output=True).returncode, 2)


# ---- Dans un vrai terminal

class Terminal:
    def __init__(self, env, *commande):
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.execvpe(commande[0], commande, env)
        self.lu = b""

    def ecrire(self, texte):
        os.write(self.fd, texte)

    def attendre(self, texte, delai=8):
        fin = time.monotonic() + delai
        while texte not in self.lu:
            assert time.monotonic() < fin, f"{texte!r} absent de {self.lu!r}"
            if select.select([self.fd], [], [], .1)[0]:
                try:
                    self.lu += os.read(self.fd, 4096)
                except OSError:
                    break
        assert texte in self.lu, f"{texte!r} absent de {self.lu!r}"
        self.lu = self.lu.split(texte, 1)[1]

    def fin(self, delai=8):
        """Lit jusqu'au bout : macOS retient un programme tant que son affichage n'est pas lu."""
        limite = time.monotonic() + delai
        while time.monotonic() < limite:
            pid, statut = os.waitpid(self.pid, os.WNOHANG)
            if pid:
                os.close(self.fd)
                return os.waitstatus_to_exitcode(statut)
            if select.select([self.fd], [], [], .05)[0]:
                with contextlib.suppress(OSError):
                    os.read(self.fd, 4096)
        os.close(self.fd)  # raccroche : les programmes de ce terminal s'arrêtent
        os.kill(self.pid, signal.SIGKILL)
        os.waitpid(self.pid, 0)
        raise AssertionError(f"pas fini après {delai} s")


@essai
def terminal_saisie():
    with monde() as m:
        t = Terminal(m.env, PULSE, "run", "Essai", "--", sys.executable, "-c",
                     "import sys; print([f.isatty() for f in (sys.stdin, sys.stdout, sys.stderr)]); print('lu', input('nom ? '))")
        t.attendre(b"[True, True, True]")
        t.attendre(b"nom ? ")
        t.ecrire(b"pulse\n")
        t.attendre(b"lu pulse")
        egal(t.fin(), 0)


def ctrl_c(service):
    with monde(service) as m:
        t = Terminal(m.env, PULSE, "run", "Essai", "--", "sh", "-c", "echo pret; exec sleep 20")
        t.attendre(b"pret")
        time.sleep(.3)
        t.ecrire(b"\x03")
        egal(t.fin(), -signal.SIGINT)
        if service:
            attendre(lambda: m.etat() == "interrompu")
        # Un programme peut attraper Ctrl+C, une seule fois, et finir à sa façon.
        t = Terminal(m.env, PULSE, "run", "Essai", "--", sys.executable, "-c",
                     "import signal,time,sys\nn=[]\nsignal.signal(signal.SIGINT,lambda *_:n.append(1))\nprint('pret',flush=True)\ntime.sleep(1.5)\nprint('recu',len(n))\nsys.exit(7)")
        t.attendre(b"pret")
        time.sleep(.3)
        t.ecrire(b"\x03")
        t.attendre(b"recu 1")
        egal(t.fin(), 7)


@essai
def ctrl_c_avec_service():
    ctrl_c(True)


@essai
def ctrl_c_sans_service():
    ctrl_c(False)


@essai
def ctrl_z():
    with monde() as m:
        t = Terminal({**m.env, "PS1": "PRET> "}, "/bin/bash", "--norc", "--noprofile", "-i")
        t.attendre(b"PRET> ")
        t.ecrire(f"{PULSE} run Essai -- sh -c 'echo debut; sleep 1; echo suite'\n".encode())
        t.attendre(b"debut\r\n")
        attendre(lambda: m.etat() == "enCours")
        t.ecrire(b"\x1a")
        t.attendre(b"Stopped")
        t.attendre(b"PRET> ")
        egal(m.etat(), "enCours")
        t.ecrire(b"fg\n")
        t.attendre(b"suite\r\n")
        t.attendre(b"PRET> ")
        t.ecrire(b"echo code=$?\n")
        t.attendre(b"code=0")
        t.ecrire(b"exit\n")
        t.fin()


# ---- Ce que le service apprend

@essai
def suivi():
    with monde() as m, m.suivre() as f:
        egal(json.loads(f.readline()), VIDE)
        secret = "argument-secret"
        egal(m.run("sh", "-c", f"sleep .3; echo {secret}; exit 2", titre="Tests\n\x1b[31m unitaires").returncode, 2)
        debut, fin = f.readline(), f.readline()
        egal(json.loads(debut)["enCours"]["titre"], "Tests [31m unitaires")
        fini = json.loads(fin)["finie"]
        egal((fini["etat"], "enCours" in json.loads(fin)), ("rate", False))
        assert .25 < fini["secondes"] < 3, fini
        assert secret.encode() not in debut + fin
        # Sans titre : seulement le nom du programme, sans son dossier ni ses arguments.
        subprocess.run([PULSE, "run", "--", "/bin/echo", secret], env=m.env, capture_output=True)
        egal(json.loads(f.readline())["enCours"]["titre"], "echo")
        sortie = subprocess.run([PULSE, "etat"], env=m.env, capture_output=True, text=True).stdout
        egal(sortie, "echo : réussi, 0:00\nTests [31m unitaires : raté, 0:00\n")
        m.run("sleep", "2", titre="Durée")
        egal(subprocess.run([PULSE, "etat"], env=m.env, capture_output=True, text=True).stdout.splitlines()[0], "Durée : réussi, 0:02")


@essai
def perdue():
    with monde() as m:
        p = m.ouvrir("sleep", "2")
        attendre(lambda: m.etat() == "enCours")
        p.kill()
        p.wait()
        attendre(lambda: m.etat() == "perdu")


@essai
def arret_transmis():
    """« kill » sur pulse arrête aussi le programme."""
    with monde() as m:
        p = m.ouvrir("sh", "-c", "echo $$; exec sleep 20", stdout=subprocess.PIPE)
        enfant = int(p.stdout.readline())
        attendre(lambda: m.etat() == "enCours")
        p.terminate()
        egal(p.wait(5), -signal.SIGTERM)
        egal(m.etat(), "interrompu")
        try:
            os.kill(enfant, 0)
            raise AssertionError("le programme tourne encore")
        except ProcessLookupError:
            pass


@essai
def programme_en_arriere_plan():
    """Un programme laissé derrière par la commande ne doit pas garder l'activité ouverte."""
    with monde() as m:
        egal(m.run("sh", "-c", "sleep 3 >/dev/null 2>&1 &").returncode, 0)
        egal(m.etat(), "reussi")


@essai
def service_arrete_pendant():
    with monde() as m:
        p = m.ouvrir("sh", "-c", "sleep 1; echo ok; exit 5", stdout=subprocess.PIPE)
        attendre(lambda: m.etat() == "enCours")
        m.service.kill()
        egal((p.communicate(timeout=10)[0], p.returncode), (b"ok\n", 5))


@essai
def service_bloque():
    """Un service qui accepte mais ne lit rien, ou n'accepte plus, ne retarde pas la commande."""
    with monde(False) as m, socket.socket() as s:
        os.makedirs(m.dossier)
        pathlib.Path(m.dossier, "cle").write_text("x")
        s.bind(("127.0.0.1", m.port))
        s.listen(1)
        autres = []
        for _ in range(8):
            debut = time.monotonic()
            egal(m.run("true").returncode, 0)
            assert time.monotonic() - debut < 1, "trop lent"
            c = socket.socket()
            c.setblocking(False)
            c.connect_ex(("127.0.0.1", m.port))
            autres.append(c)
        for c in autres:
            c.close()


# ---- Les commandes tapées dans zsh, sans « pulse run »

class Zsh(Terminal):
    """Un zsh neuf qui charge « pulse shell », comme le ferait mon .zshrc."""

    def __init__(self, m, avant=""):
        maison = tempfile.mkdtemp(dir=os.path.dirname(m.dossier))
        pathlib.Path(maison, ".zshrc").write_text(f"PS1='PRET> '; unsetopt zle prompt_cr prompt_sp\n{avant}\neval \"$({PULSE} shell)\"\n")
        super().__init__({**m.env, "ZDOTDIR": maison}, "/bin/zsh", "-i")
        self.attendre(b"PRET> ")

    def taper(self, ligne):
        self.ecrire(ligne.encode() + b"\n")



def noms(m):
    return [(a["titre"], a["etat"]) for a in m.vue()["finies"]]


@essai
def zsh_suit_tout():
    with monde() as m:
        z = Zsh(m)
        z.taper("sleep 1")
        attendre(lambda: [a["titre"] for a in m.vue()["actives"]] == ["sleep"], 1)
        assert "enCours" not in m.vue(), "l'encoche fermée doit attendre 3 secondes"
        z.attendre(b"PRET> ")
        z.taper("sh -c 'exit 3'")  # sh est ignoré
        z.attendre(b"PRET> ")
        z.taper("print code=$?")
        z.attendre(b"code=3\r\n")
        z.attendre(b"PRET> ")
        z.taper("env A=secret-1 grep secret-2 /dev/null")
        z.attendre(b"PRET> ")
        z.taper("print code=$?")
        z.attendre(b"code=1\r\n")
        z.attendre(b"PRET> ")
        z.taper("ls / >/dev/null; cd /tmp")
        z.attendre(b"PRET> ")
        egal(noms(m), [("grep", "rate"), ("sleep", "reussi")])
        assert "secret" not in json.dumps(m.vue())
        assert "finie" not in m.vue(), "trop courtes pour l'encoche fermée"
        z.taper("exit")
        z.fin()


@essai
def zsh_encoche_fermee():
    with monde() as m, m.suivre() as f:
        f.readline()
        z = Zsh(m)
        z.taper("sleep 4")
        egal("enCours" in json.loads(f.readline()), False)
        debut = time.monotonic()
        lu = json.loads(f.readline())  # envoyé seul, 3 secondes après
        egal(lu["enCours"]["titre"], "sleep")
        assert 2.5 < time.monotonic() - debut < 3.6
        egal(json.loads(f.readline())["finie"]["etat"], "reussi")
        z.taper("exit")
        z.fin()


@essai
def zsh_ctrl_c_et_ctrl_z():
    with monde() as m:
        z = Zsh(m)
        z.taper("sleep 20")
        attendre(lambda: m.vue()["actives"])
        z.ecrire(b"\x03")
        z.attendre(b"PRET> ")
        attendre(lambda: noms(m) == [("sleep", "interrompu")])
        z.taper("sleep 20")
        attendre(lambda: m.vue()["actives"])
        time.sleep(.2)
        z.ecrire(b"\x1a")
        z.attendre(b"PRET> ")
        attendre(lambda: not m.vue()["actives"])
        egal(len(noms(m)), 1)
        z.taper("kill %1; exit")
        with contextlib.suppress(AssertionError):
            z.fin(2)


@essai
def zsh_sans_service():
    with monde() as m:
        z = Zsh(m)
        z.taper("sleep 1.5; print fini")
        attendre(lambda: m.vue()["actives"])
        m.service.kill()  # pendant la commande
        z.attendre(b"fini\r\nPRET> ")  # rien d'autre ne s'affiche
        z.taper("expr 1 + 1")
        z.attendre(b"\r\n2\r\nPRET> ")
        z.taper("exit")
        z.fin()


@essai
def zsh_connexion_privee():
    """Le programme lancé n'hérite pas de la connexion, et un programme laissé derrière ne la garde pas."""
    with monde() as m:
        z = Zsh(m)
        z.taper("lsof -nP -a -p $$ -iTCP | grep -c TCP")
        z.attendre(b"\r\n1\r\nPRET> ")
        z.taper(f"{sys.executable} -c 'import os; print(\"ouverts\", [f for f in range(3, 60) if os.path.exists(f\"/dev/fd/{{f}}\")])'")
        z.attendre(b"\r\nouverts [")
        z.attendre(b"PRET> ")
        egal(noms(m)[0][1], "reussi")
        z.taper("exit")
        z.fin()


@essai
def zsh_reglages():
    with monde() as m:
        z = Zsh(m, "PULSE_IGNORE=(expr)")
        for ligne in ("expr 1 + 1", "PULSE_ARRET=1", "date"):
            z.taper(ligne)
            z.attendre(b"PRET> ")
        z.taper("unset PULSE_ARRET")
        z.attendre(b"PRET> ")
        z.taper("cal")
        z.attendre(b"PRET> ")
        egal([n for n, _ in noms(m)], ["cal"])
        z.taper("exit")
        z.fin()


# ---- Ce que le service refuse

@essai
def refus():
    with monde() as m:
        egal(oct(os.stat(os.path.join(m.dossier, "cle")).st_mode & 0o777), "0o600")
        egal(oct(os.stat(m.dossier).st_mode & 0o777), "0o700")
        bonne = json.dumps({"v": 1, "type": "debut", "titre": "x", "cle": m.cle}).encode()
        for envoi in (b"GET / HTTP/1.1\r\nHost: a\r\n\r\n", b'{"v":1,"type":"suivre"}\n', b'{"v":1,"type":"suivre","cle":"faux"}\n',
                      b'{"v":1,"type":"fin","code":0}\n', b"a" * 9000, b"\n", bonne + b"\n" + b'{"v":1,"type":"fin"}\n'):
            with m.connexion() as s:
                s.sendall(envoi)
                try:
                    egal(s.recv(100), b"")
                except ConnectionResetError:
                    pass
        egal(m.etat(), "perdu")  # la dernière : clé juste, puis fin mal formée
        with m.connexion() as s:  # muette : fermée après 3 secondes
            debut = time.monotonic()
            egal(s.recv(100), b"")
            assert 2 < time.monotonic() - debut < 5


@essai
def connexions_a_la_suite():
    """Le délai d'une connexion finie ne doit pas en couper une autre, plus de 3 secondes après."""
    with monde() as m:
        fin = time.monotonic() + 5
        while time.monotonic() < fin:
            egal(m.vue(), VIDE)


@essai
def ce_mac_seulement():
    with monde() as m:
        r = subprocess.run(["lsof", "-nP", "-a", "-p", str(m.service.pid), "-iTCP", "-sTCP:LISTEN"], capture_output=True, text=True).stdout
        egal(re.findall(r"TCP (\S+)", r), [f"127.0.0.1:{m.port}"])


@essai
def beaucoup():
    with monde() as m:
        with ThreadPoolExecutor(10) as p:
            egal({r.returncode for r in p.map(lambda i: m.run("sh", "-c", "exit 6"), range(60))}, {6})
        attendre(lambda: "enCours" not in m.vue())
        egal(m.etat(), "rate")


def lancer(f):
    debut = time.monotonic()
    try:
        f()
        return f.__name__, None, time.monotonic() - debut
    except Exception:
        return f.__name__, traceback.format_exc(limit=-3), time.monotonic() - debut


if __name__ == "__main__":
    with ThreadPoolExecutor(4) as p:
        lus = list(p.map(lancer, ESSAIS))
    for nom, erreur, duree in lus:
        print("raté  " if erreur else "réussi", nom, f"({duree:.1f} s)")
        if erreur:
            print(erreur)
    rates = sum(bool(e) for _, e, _ in lus)
    print(f"{len(lus) - rates} réussis, {rates} ratés")
    sys.exit(bool(rates))
