"""Vérification de bout en bout (hors pytest) : import de docs/exemple_cours.md,
puis génération d'une fiche, d'un QCM et d'une explication.

    cd backend
    .venv\\Scripts\\python tests\\chaine_complete.py import
    (lancer ensuite database/10_reconstruire_index_vectoriel.sql)
    .venv\\Scripts\\python tests\\chaine_complete.py generer
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402

COURS = Path(__file__).resolve().parents[2] / "docs" / "exemple_cours.md"
TITRE = "Les triggers dans Oracle"


def main(etape: str) -> None:
    with TestClient(app) as c:
        jeton = c.post("/auth/connexion", json={"email": "amine@revisia.tn",
                                                "mot_de_passe": "Revisia2026"}).json()["access_token"]
        h = {"Authorization": f"Bearer {jeton}"}
        if etape == "import":
            with COURS.open("rb") as f:
                r = c.post("/documents/importer", headers=h, data={"matiere_id": "1", "titre": TITRE},
                           files={"fichier": (COURS.name, f, "text/markdown")})
            r.raise_for_status()
            print("Import :", r.json())
            return
        doc = next(d for d in c.get("/documents", headers=h).json() if d["titre"] == TITRE)
        did = doc["document_id"]
        print(f"Document {did} : {doc['statut']}, {doc['nb_pages']} pages, {doc['nb_passages_vectorises']} vecteurs")
        fiche = c.post(f"/documents/{did}/fiche", headers=h)
        fiche.raise_for_status()
        print("\n--- Fiche ---\n" + fiche.json()["contenu"])
        qcm = c.post(f"/documents/{did}/qcm", headers=h, json={"nb_questions": 5, "difficulte": "MOYEN"})
        qcm.raise_for_status()
        detail = c.get(f"/qcm/{qcm.json()['qcm_id']}", headers=h).json()
        print(f"\n--- QCM {detail['qcm_id']} : {detail['titre']} ---")
        for q in detail["questions"]:
            print(f"{q['numero']}. {q['enonce']}")
            for ch in q["choix"]:
                print(f"   {ch['lettre']}) {ch['libelle']}")
        expl = c.post(f"/documents/{did}/expliquer", headers=h,
                      json={"question": "Comment le trigger composé évite-t-il l'erreur ORA-04091 ?"}).json()
        print("\n--- Explication ---\n" + expl["reponse"])
        print("Passages :", [(p["num_page"], p["similarite"]) for p in expl["passages"]])


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "generer")
