"""Captures d'écran des 7 écrans de RevisIA avec Playwright (Chromium),
plus deux images des résultats des tests PL/SQL (docs/resultats/).

Prérequis : démo Docker lancée (docker compose up -d), avec une fiche et un
QCM générés sur le cours d'exemple. REVISIA_URL change l'adresse.

    pip install playwright
    python -m playwright install chromium
    python scripts/captures_ecrans.py [dossier_sortie]

Flutter Web dessine dans un canvas : on ne remplit pas le formulaire de
connexion, on récupère un jeton par l'API puis on le place dans le
localStorage, là où shared_preferences le cherche (clé « flutter.<nom> »).
"""
import html
import json
import os
import sys
import urllib.request
from pathlib import Path

from playwright.sync_api import sync_playwright

API = os.getenv("REVISIA_URL", "http://localhost:8000")
WEB = f"{API}/app"   # interface servie par l'API
RACINE = Path(__file__).resolve().parents[1]
SORTIE = Path(sys.argv[1]) if len(sys.argv) > 1 else RACINE / "docs" / "captures"
RESULTATS_TESTS = RACINE / "docs" / "resultats" / "lancer_tous_les_tests.txt"


def jeton(email: str) -> tuple[str, dict]:
    corps = json.dumps({"email": email, "mot_de_passe": "Revisia2026"}).encode()
    req = urllib.request.Request(f"{API}/auth/connexion", data=corps,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req) as r:
        j = json.load(r)
    return j["access_token"], j["utilisateur"]


def api_get(chemin: str, jeton_: str):
    req = urllib.request.Request(f"{API}{chemin}", headers={"Authorization": f"Bearer {jeton_}"})
    with urllib.request.urlopen(req) as r:
        return json.load(r)


def extrait(lignes: list[str], debut: str, fin: str) -> list[str]:
    """Lignes de la première contenant `debut` à la première suivante contenant `fin`."""
    i = next(n for n, l in enumerate(lignes) if debut in l)
    j = next(n for n in range(i, len(lignes)) if fin in lignes[n])
    return lignes[i:j + 1]


def terminal(page, titre: str, lignes: list[str], fichier: Path) -> None:
    """Rend un texte de terminal (SQL*Plus) en image : fond sombre, police
    monospace, lignes OK en vert, ECHEC et erreurs ORA en rouge."""
    def couleur(l: str) -> str:
        e = html.escape(l)
        if l.startswith(("===", "---", "Bilan", "====")):
            return f'<span class="titre">{e}</span>'
        if l.startswith("OK"):
            return f'<span class="ok">{e}</span>'
        if l.startswith("ECHEC") or "ORA-04091" in l or "ÉCHEC" in l:
            return f'<span class="ko">{e}</span>'
        return e
    corps = "\n".join(couleur(l) for l in lignes)
    page.set_content(f"""<html><body style="margin:0;background:#0F172A">
<div style="padding:18px 22px;font:14px/1.5 Consolas,'JetBrains Mono',monospace;color:#E2E8F0">
<div style="color:#94A3B8;margin-bottom:10px">{html.escape(titre)}</div>
<style>.ok{{color:#4ADE80}} .ko{{color:#F87171}} .titre{{color:#A5B4FC;font-weight:bold}}</style>
<pre style="margin:0;font:inherit">{corps}</pre></div></body></html>""")
    page.set_viewport_size({"width": 1000, "height": 400})
    page.screenshot(path=str(fichier), full_page=True)


def captures_tests(navigateur) -> None:
    if not RESULTATS_TESTS.exists():
        print("pas de", RESULTATS_TESTS, ": captures des tests ignorées")
        return
    lignes = [l.rstrip() for l in RESULTATS_TESTS.read_text(encoding="utf-8").splitlines()
              if not l.startswith("code=")]
    page = navigateur.new_page()
    titre = "sqlplus REVISIA@FREEPDB1 @tests/lancer_tous_les_tests.sql"
    terminal(page, titre,
             extrait(lignes, "=== Tests PL/SQL", "Bilan test_plsql")
             + [""] + extrait(lignes, "Récapitulatif", "TOTAL"),
             SORTIE / "08_tests_plsql.png")
    terminal(page, titre + "  (extrait de test_triggers.sql)",
             extrait(lignes, "=== 5. Démonstration", "trigger composé : les 2"),
             SORTIE / "09_demo_table_mutante.png")
    page.close()
    print("capture 08_tests_plsql, 09_demo_table_mutante")


def main() -> None:
    SORTIE.mkdir(parents=True, exist_ok=True)
    tok, u = jeton("amine@revisia.tn")
    # document le plus récent (le cours d'exemple) et un QCM de ce document
    docs = api_get("/documents", tok)
    doc = next((d for d in docs if d["nb_fiches"] > 0), docs[0])
    qcms = api_get(f"/documents/{doc['document_id']}/qcm", tok) or api_get("/qcm", tok)
    session = json.dumps([tok, str(u["id"]), u["nom"], u["email"], u["role"]])

    ecrans = [
        ("01_tableau_de_bord", "/"),
        ("02_matieres", "/matieres"),
        ("10_fiche_moderne", f"/documents/{doc['document_id']}"),
        ("04_qcm", f"/qcm/{qcms[0]['qcm_id']}"),
        ("05_revision", "/revision"),
        ("06_base_de_donnees", "/base"),
        ("07_parametres", "/parametres"),
    ]
    with sync_playwright() as p:
        navigateur = p.chromium.launch()
        page = navigateur.new_page(viewport={"width": 1440, "height": 960}, device_scale_factor=1)
        # écran de connexion (sans session)
        page.goto(f"{WEB}/#/connexion")
        page.wait_for_timeout(6000)
        page.screenshot(path=str(SORTIE / "00_connexion.png"))
        # session injectée, puis chaque écran
        page.evaluate("s => localStorage.setItem('flutter.revisia_session', s)", session)
        for nom, chemin in ecrans:
            page.goto(f"{WEB}/#{chemin}")
            page.reload()
            page.wait_for_timeout(6000)
            page.screenshot(path=str(SORTIE / f"{nom}.png"))
            print("capture", nom)
        captures_tests(navigateur)
        navigateur.close()


if __name__ == "__main__":
    main()
