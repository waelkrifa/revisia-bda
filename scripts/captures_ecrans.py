"""Captures d'écran des 7 écrans de RevisIA avec Playwright (Chromium).

Prérequis : API sur http://localhost:8000 et application web sur
http://localhost:5000 (scripts/demarrer.ps1, ou flutter build web servi
par « python -m http.server 5000 »).

    pip install playwright
    python -m playwright install chromium
    python scripts/captures_ecrans.py [dossier_sortie]

Flutter Web dessine dans un canvas : on ne remplit pas le formulaire de
connexion, on récupère un jeton par l'API puis on le place dans le
localStorage, là où shared_preferences le cherche (clé « flutter.<nom> »).
"""
import json
import sys
import urllib.request
from pathlib import Path

from playwright.sync_api import sync_playwright

API = "http://localhost:8000"
WEB = "http://localhost:5000"
SORTIE = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1] / "docs" / "captures"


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
        ("03_document_fiche", f"/documents/{doc['document_id']}"),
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
        navigateur.close()


if __name__ == "__main__":
    main()
