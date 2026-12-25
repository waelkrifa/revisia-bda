"""Vidéo de démonstration de RevisIA, enregistrée avec Playwright.

Parcourt l'application comme un étudiant : connexion, tableau de bord,
document, fiche, PDF, QCM, révision, écran Base de données.

    pip install playwright imageio-ffmpeg   (python -m playwright install chromium)
    python scripts/video_demo.py [http://localhost:8000/app/]

Résultat : docs/demo/revisia_demo.mp4 (complète) et revisia_demo.gif
(version courte et accélérée pour le README, moins de 10 Mo).

Flutter dessine dans un canvas. On active son arbre d'accessibilité : les
boutons deviennent des éléments HTML que Playwright trouve par leur nom.
"""
import re
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path

import imageio_ffmpeg
from playwright.sync_api import TimeoutError as DelaiDepasse
from playwright.sync_api import sync_playwright

URL = sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8000/app/"
SORTIE = Path(__file__).resolve().parents[1] / "docs" / "demo"
TAILLE = {"width": 1440, "height": 810}   # en dessous, le tableau des documents défile

# Curseur visible (absent des vidéos Playwright) et légende de chaque scène
HABILLAGE = """() => {
  if (document.getElementById('demo-curseur')) return;
  const c = document.createElement('div'); c.id = 'demo-curseur';
  c.style.cssText = 'position:fixed;left:720px;top:405px;width:22px;height:22px;margin:-11px 0 0 -11px;'
    + 'border-radius:50%;background:rgba(79,70,229,.35);border:2px solid #4F46E5;z-index:99999;pointer-events:none';
  const l = document.createElement('div'); l.id = 'demo-legende';
  l.style.cssText = 'position:fixed;left:50%;bottom:22px;transform:translateX(-50%);padding:10px 20px;'
    + 'border-radius:12px;background:rgba(15,23,42,.92);color:#fff;font:600 17px Inter,Segoe UI,sans-serif;'
    + 'z-index:99998;pointer-events:none;white-space:nowrap;display:none';
  document.body.append(l, c);
  addEventListener('mousemove', e => { c.style.left = e.clientX+'px'; c.style.top = e.clientY+'px'; }, true);
  addEventListener('mousedown', () => c.style.background = 'rgba(79,70,229,.8)', true);
  addEventListener('mouseup', () => setTimeout(() => c.style.background = 'rgba(79,70,229,.35)', 200), true);
}"""


class Demo:
    def __init__(self, page):
        self.page = page
        self.debut = time.monotonic()
        # attentes (génération, PDF) raccourcies au montage
        self.attentes: list[tuple[float, float]] = []

    def pause(self, s: float) -> None:
        self.page.wait_for_timeout(int(s * 1000))

    def legende(self, texte: str) -> None:
        print(f"{time.monotonic() - self.debut:6.1f} s  {texte}", flush=True)
        self.page.evaluate("t => { const l = document.getElementById('demo-legende');"
                           " l.textContent = t; l.style.display = t ? 'block' : 'none'; }", texte)

    @contextmanager
    def attente(self):
        """Durée variable selon la machine et le réseau : on n'en garde que 3 s."""
        debut = time.monotonic() - self.debut
        yield
        fin = time.monotonic() - self.debut
        if fin - debut > 4:
            self.attentes.append((debut + 2.5, fin - 0.5))

    def element(self, nom: str | re.Pattern, role: str = "button", delai: float = 15):
        cible = self.page.get_by_role(role, name=nom).first
        cible.wait_for(state="attached", timeout=delai * 1000)
        return cible

    def cliquer(self, nom: str | re.Pattern, role: str = "button", delai: float = 15) -> None:
        self.cliquer_element(self.element(nom, role, delai))

    def cliquer_element(self, cible) -> None:
        # attend que l'élément ne bouge plus (animations, chargement)
        b = None
        for _ in range(20):
            precedent, b = b, cible.bounding_box()
            if b and b == precedent:
                break
            self.pause(0.35)
        x, y = b["x"] + b["width"] / 2, b["y"] + b["height"] / 2
        self.page.mouse.move(x, y, steps=22)
        self.pause(0.25)
        self.page.mouse.click(x, y)

    def remplacer(self, texte: str) -> None:
        """Remplace le contenu du champ qui a le focus."""
        self.page.keyboard.press("Control+A")
        self.page.keyboard.type(texte, delay=45)

    def defiler(self, pixels: int, duree: float) -> None:
        self.page.mouse.move(620, 420, steps=8)
        pas = max(1, int(duree / 0.05))
        for _ in range(pas):
            self.page.mouse.wheel(0, pixels / pas)
            self.pause(0.05)


def parcours(d: Demo) -> None:
    p = d.page
    d.legende("Connexion avec un compte étudiant")
    d.pause(1)
    # champs placés dans le canvas : clic sur l'e-mail, puis Tab
    d.cliquer_element(p.locator("input").first)
    d.pause(0.5)
    d.remplacer("amine@revisia.tn")
    p.keyboard.press("Tab")
    d.pause(0.5)
    d.remplacer("Revisia2026")
    d.cliquer("Se connecter")

    d.element(re.compile("Nouveau document"), delai=60)
    d.legende("Tableau de bord : progression et cartes à réviser")
    d.pause(5)
    d.defiler(500, 1.5)
    d.pause(2.5)
    d.defiler(-1500, 0.6)

    d.legende("Les cours importés sont découpés, vectorisés et stockés dans Oracle")
    d.cliquer("Matières")
    d.pause(4)
    p.evaluate("location.hash = '#/documents'")
    d.pause(3)
    # le cours d'exemple est le plus récent : première ligne, bouton le plus haut
    # (l'ordre des éléments d'accessibilité n'est pas celui de l'écran)
    d.element("Ouvrir")
    boutons = p.get_by_role("button", name="Ouvrir", exact=True).all()
    d.cliquer_element(min(boutons, key=lambda b: b.bounding_box()["y"]))
    d.pause(2)

    d.legende("L'IA rédige une fiche à partir du cours, avec la page source de chaque idée")
    d.cliquer("Générer la fiche")
    with d.attente():
        pdf = d.element(re.compile("PDF"), delai=120)
    d.pause(4)
    d.legende("Fiche de révision : résumé, notions, sections, pièges, mini-quiz")
    d.defiler(2600, 13)
    d.pause(2)
    d.defiler(-4000, 1.5)
    d.pause(1)

    d.legende("La fiche se télécharge en PDF")
    with d.attente(), p.expect_download(timeout=120_000) as telechargement:
        d.cliquer_element(pdf)
    print("PDF :", telechargement.value.suggested_filename)
    d.pause(3)

    d.legende("Génération d'un QCM sur le même cours")
    # deux boutons « QCM » : le menu à gauche et l'onglet du document
    onglets = p.get_by_role("button", name="QCM", exact=True).all()
    d.cliquer_element(max(onglets, key=lambda b: b.bounding_box()["x"]))
    d.pause(1.5)
    d.cliquer(re.compile("^Générer$"))
    with d.attente():
        d.element("Suivante", delai=120)   # le QCM généré s'ouvre directement

    d.legende("QCM : la bonne réponse n'est jamais envoyée au navigateur")
    for numero in range(1, 11):
        d.pause(1.6)
        # Le navigateur ne reçoit pas les réponses : on joue le choix le plus
        # long (souvent le bon), et une erreur volontaire à la 2e question
        d.element(re.compile(r"^A\s"))
        choix = [p.get_by_role("button", name=re.compile(rf"^{lettre}\s")).first for lettre in "ABCD"]
        choix.sort(key=lambda c: len(c.inner_text()))
        d.cliquer_element(choix[0] if numero == 2 else choix[-1])
        d.pause(0.6)
        try:
            d.cliquer("Suivante", delai=1)
        except DelaiDepasse:
            d.cliquer(re.compile("^Terminer$"))
            break
    d.element(re.compile("Réviser les erreurs|Recommencer"), delai=30)
    d.legende("Correction calculée par PL/SQL ; les erreurs deviennent des cartes")
    d.pause(4)
    d.defiler(900, 4)
    d.pause(2)
    # retour en haut avant de changer d'écran : l'arbre d'accessibilité de
    # Flutter garde sinon l'ancien défilement et décale les positions
    d.defiler(-3000, 0.8)
    d.pause(0.5)

    d.legende("Révision espacée : l'algorithme SM-2 choisit la prochaine date")
    d.cliquer(re.compile("^Révision du jour"))
    d.pause(2)
    for note in ("Bien", "Facile", "Difficile"):
        d.cliquer("Afficher la réponse")
        d.pause(2.2)
        d.cliquer(re.compile(f"^{note}"))
        d.pause(1.3)

    d.legende("Base de données : tables, packages, triggers et journal d'audit en direct")
    d.cliquer("Base de données")
    d.pause(4)
    d.cliquer("Objets PL/SQL")
    d.pause(1.5)
    d.defiler(700, 3)
    d.pause(1)
    d.defiler(-3000, 0.8)
    d.cliquer("Journal")
    d.pause(4)
    d.legende("RevisIA : Oracle 23ai, PL/SQL, FastAPI, Flutter")
    d.pause(3)


def ffmpeg(*args) -> None:
    subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-loglevel", "error", *map(str, args)], check=True)


def main() -> None:
    SORTIE.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp, sync_playwright() as pw:
        # moteur Chromium complet et GPU : le rendu logiciel sature les petits PC
        navigateur = pw.chromium.launch(channel="chromium", args=["--use-angle=d3d11", "--enable-gpu"])
        contexte = navigateur.new_context(viewport=TAILLE, record_video_dir=tmp, record_video_size=TAILLE,
                                          locale="fr-FR", accept_downloads=True)
        page = contexte.new_page()
        d = Demo(page)
        try:
            page.goto(URL)
            page.wait_for_selector("flt-semantics-placeholder", state="attached", timeout=60_000)
            page.evaluate("document.querySelector('flt-semantics-placeholder').click()")
            page.evaluate(HABILLAGE)
            d.pause(1)
            d.attentes.append((0, time.monotonic() - d.debut - 0.5))   # chargement de la page
            parcours(d)
        except Exception:
            page.screenshot(path=str(Path(tempfile.gettempdir()) / "revisia_video_erreur.png"))
            raise
        finally:
            contexte.close()
        webm = page.video.path()
        navigateur.close()

        mp4 = SORTIE / "revisia_demo.mp4"
        # yuv420p et faststart : lisible par tous les lecteurs, lecture immédiate
        coupes = "+".join(f"between(t,{a:.2f},{b:.2f})" for a, b in d.attentes)
        ffmpeg("-i", webm, "-vf", f"select='not({coupes})',setpts=N/FRAME_RATE/TB", "-c:v", "libx264", "-crf", 23, "-preset", "slow",
               "-pix_fmt", "yuv420p", "-movflags", "+faststart", mp4)
        # GIF : accéléré 4 fois, 8 images/s, palette optimisée
        gif = SORTIE / "revisia_demo.gif"
        ffmpeg("-i", mp4, "-filter_complex",
               "setpts=PTS/4,fps=8,scale=800:-1:flags=lanczos,split[a][b];"
               "[a]palettegen=max_colors=96:stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle", gif)
        for f in (mp4, gif):
            print(f"{f.name} : {f.stat().st_size / 1e6:.1f} Mo")


if __name__ == "__main__":
    main()
