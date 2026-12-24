"""Tests de l'API RevisIA, avec pytest et TestClient.

Ce sont des tests d'intégration : ils passent par la vraie base Oracle
(conteneur revisia-oracle, données de test de 02_donnees_test.sql) mais
le LLM est remplacé par une fausse réponse (aucun appel réseau).
Toutes les données créées sont rangées dans une matière temporaire,
supprimée à la fin (les documents, QCM, tentatives et cartes suivent par
les clés étrangères ON DELETE CASCADE).

    cd backend
    .venv\\Scripts\\python -m pytest -v
"""
from __future__ import annotations

import json
import sys
import uuid
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi.testclient import TestClient  # noqa: E402

from app.config import get_config  # noqa: E402
from app.main import app  # noqa: E402
from app.services import llm  # noqa: E402

MOT_DE_PASSE = "Revisia2026"

COURS = """<!-- page 1 -->
# Les index B-tree

Un index B-tree accélère la recherche d'une valeur dans une table. Oracle
parcourt l'arbre depuis la racine jusqu'à la feuille qui contient le ROWID.
Un index est utile quand la requête sélectionne peu de lignes.

<!-- page 2 -->
# Les clés étrangères

Une clé étrangère garantit l'intégrité référentielle entre deux tables.
Indexer la colonne de la clé étrangère évite le verrouillage de la table
enfant lors d'une suppression dans la table parente.
"""


# --------------------------------------------------------------------------
# Faux LLM : réponses fixes selon le type de demande
# --------------------------------------------------------------------------
APPELS_LLM: list[str] = []


def faux_completer(systeme: str, utilisateur: str, json: bool = False, temperature: float = 0.3) -> str:
    if json and "fiche de révision" in systeme:   # fiche : JSON strict attendu par FicheStructuree
        APPELS_LLM.append("fiche")
        return JSON_FICHE
    if json:   # QCM : JSON strict attendu par QcmGenere
        APPELS_LLM.append("qcm")
        return _json_qcm()
    APPELS_LLM.append("explication")
    return "Une clé étrangère garantit l'intégrité référentielle [p. 2]."


FICHE_VALIDE = {
    "titre": "Index et clés étrangères",
    "sous_titre": "Accélérer les recherches et garantir l'intégrité",
    "resume": "Un index B-tree accélère la recherche d'une valeur. Une clé étrangère garantit "
              "l'intégrité référentielle entre deux tables.",
    "objectifs": ["Expliquer le parcours d'un index B-tree", "Justifier l'index sur une clé étrangère"],
    "notions": [{"terme": "Index B-tree", "definition": "Arbre parcouru de la racine à la feuille.", "page": 1},
                {"terme": "Clé étrangère", "definition": "Garantit l'intégrité référentielle.", "page": "p. 2"}],
    "sections": [{"titre": "Index", "points": [{"texte": "Utile quand la requête sélectionne peu de lignes",
                                                 "page": 1}]}],
    "comparaison": {"titre": "Index ou pas", "colonnes": ["Cas", "Index utile ?"],
                    "lignes": [["Peu de lignes", "Oui"], ["Toute la table"]]},
    "exemple": {"titre": "Créer un index", "langage": "sql",
                "code": "CREATE INDEX idx_fk ON enfant (parent_id);", "explication": "Index sur la clé étrangère.",
                "page": 2},
    "pieges": [{"texte": "Oublier d'indexer la clé étrangère verrouille la table enfant", "page": 2}],
    "a_retenir": ["Un index sert les requêtes sélectives", "Indexer les clés étrangères"],
    "mini_quiz": [{"question": "Que contient la feuille d'un index B-tree ?", "reponse": "Le ROWID", "page": 1}],
}
JSON_FICHE = json.dumps(FICHE_VALIDE)


def _json_qcm() -> str:
    questions = [{
        "enonce": f"Question simulée numéro {i} ?",
        "choix": [f"Bonne {i}", f"Faux {i}a", f"Faux {i}b", f"Faux {i}c"],
        "index_correct": 0,
        "explication": f"Explication simulée {i}",
        "chunk_id": 999999999,   # identifiant inventé : doit être remplacé par NULL
    } for i in range(1, 4)]
    return json.dumps({"titre": "QCM simulé", "questions": questions})


# --------------------------------------------------------------------------
# Fixtures
# --------------------------------------------------------------------------
@pytest.fixture(scope="session")
def client():
    with TestClient(app) as c:
        yield c


@pytest.fixture(scope="session", autouse=True)
def faux_llm():
    """Force le mode « vrai LLM » (clé factice) et remplace l'appel réseau."""
    config = get_config()
    cle, completer = config.llm_api_key, llm.completer
    config.llm_api_key = "cle-de-test"
    llm.completer = faux_completer
    yield
    config.llm_api_key, llm.completer = cle, completer


def _entete(client: TestClient, email: str) -> dict:
    r = client.post("/auth/connexion", json={"email": email, "mot_de_passe": MOT_DE_PASSE})
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


@pytest.fixture(scope="session")
def amine(client):
    return _entete(client, "amine@revisia.tn")


@pytest.fixture(scope="session")
def sarra(client):
    return _entete(client, "sarra@revisia.tn")


@pytest.fixture(scope="session")
def admin(client):
    return _entete(client, "admin@revisia.tn")


@pytest.fixture(scope="session")
def matiere(client, amine):
    r = client.post("/matieres", headers=amine,
                    json={"nom": f"Test pytest {uuid.uuid4().hex[:8]}", "couleur": "#4F46E5"})
    assert r.status_code == 201, r.text
    mid = r.json()["matiere_id"]
    yield mid
    client.delete(f"/matieres/{mid}", headers=amine)


@pytest.fixture(scope="session")
def document(client, amine, matiere):
    r = client.post("/documents/importer", headers=amine,
                    data={"matiere_id": str(matiere), "titre": "Index et clés étrangères"},
                    files={"fichier": ("cours.md", COURS.encode("utf-8"), "text/markdown")})
    assert r.status_code == 201, r.text
    return r.json()


@pytest.fixture(scope="session")
def qcm(client, amine, document):
    r = client.post(f"/documents/{document['document_id']}/qcm", headers=amine,
                    json={"nb_questions": 3, "difficulte": "FACILE"})
    assert r.status_code in (200, 201), r.text
    return r.json()


# --------------------------------------------------------------------------
# Santé et authentification
# --------------------------------------------------------------------------
def test_sante(client):
    r = client.get("/health")
    assert r.status_code == 200
    corps = r.json()
    assert corps["statut"] == "ok"
    assert corps["base"]["utilisateur"] == "REVISIA_APP"


def test_connexion_mauvais_mot_de_passe(client):
    r = client.post("/auth/connexion", json={"email": "amine@revisia.tn", "mot_de_passe": "mauvais!"})
    assert r.status_code == 401


def test_route_protegee_sans_jeton(client):
    assert client.get("/matieres").status_code == 401


def test_moi(client, amine):
    r = client.get("/auth/moi", headers=amine)
    assert r.status_code == 200
    assert r.json()["email"] == "amine@revisia.tn"


def test_inscription_email_deja_utilise(client):
    r = client.post("/auth/inscription",
                    json={"nom": "Doublon", "email": "AMINE@revisia.tn", "mot_de_passe": "unmotdepasse"})
    assert r.status_code == 400
    assert r.json()["code"] == -20040


# --------------------------------------------------------------------------
# Matières, import et contrôle d'accès
# --------------------------------------------------------------------------
def test_matiere_creee_visible(client, amine, matiere):
    ids = [m["matiere_id"] for m in client.get("/matieres", headers=amine).json()]
    assert matiere in ids


def test_matiere_invisible_pour_un_autre_etudiant(client, sarra, matiere):
    ids = [m["matiere_id"] for m in client.get("/matieres", headers=sarra).json()]
    assert matiere not in ids


def test_import_indexe_le_document(client, amine, document):
    assert document["statut"] == "INDEXE"
    assert document["nb_pages"] == 2
    assert document["nb_passages"] >= 2
    passages = client.get(f"/documents/{document['document_id']}/passages", headers=amine).json()
    assert {p["num_page"] for p in passages} == {1, 2}


def test_reimport_refuse(client, amine, document):
    r = client.post(f"/documents/{document['document_id']}/importer", headers=amine,
                    files={"fichier": ("cours.md", COURS.encode("utf-8"), "text/markdown")})
    assert r.status_code == 400


def test_document_d_un_autre_etudiant_introuvable(client, sarra, document):
    assert client.get(f"/documents/{document['document_id']}", headers=sarra).status_code == 404


# --------------------------------------------------------------------------
# Génération (faux LLM)
# --------------------------------------------------------------------------
@pytest.fixture(scope="session")
def fiche(client, amine, document):
    r = client.post(f"/documents/{document['document_id']}/fiche", headers=amine)
    assert r.status_code in (200, 201), r.text
    return r.json()


def test_generer_fiche(client, amine, document, fiche):
    assert fiche["format"] == "JSON"
    assert fiche["titre"] == "Index et clés étrangères"          # lu dans le JSON par pkg_fiche
    assert fiche["contenu_json"]["notions"][1]["page"] == 2       # « p. 2 » normalisé en entier
    # ligne trop courte de la comparaison complétée par le validateur
    assert fiche["contenu_json"]["comparaison"]["lignes"][1] == ["Toute la table", ""]
    assert "## Notions clés" in fiche["contenu"] and "[p. 1]" in fiche["contenu"]
    assert "fiche" in APPELS_LLM
    fiches = client.get(f"/documents/{document['document_id']}/fiches", headers=amine).json()
    assert len(fiches) == 1 and fiches[0]["contenu_json"]["titre"] == fiche["titre"]


def test_fiche_json_invalide_puis_corrigee(client, amine, document, monkeypatch):
    """Première réponse invalide (page 0) : le service redemande une fois."""
    reponses = [json.dumps({**FICHE_VALIDE, "notions": [{"terme": "X", "definition": "Y", "page": 0}]}),
                JSON_FICHE]
    monkeypatch.setattr(llm, "completer", lambda *a, **k: reponses.pop(0))
    r = client.post(f"/documents/{document['document_id']}/fiche", headers=amine)
    assert r.status_code == 201, r.text
    assert reponses == []


def test_fiche_pdf(client, amine, fiche):
    from io import BytesIO

    from pypdf import PdfReader

    r = client.get(f"/fiches/{fiche['fiche_id']}/pdf", headers=amine)
    assert r.status_code == 200, r.text
    assert r.headers["content-type"] == "application/pdf"
    assert r.content.startswith(b"%PDF")
    assert 'filename="Fiche_Index_et_cles_etrangeres.pdf"' in r.headers["content-disposition"]
    lecteur = PdfReader(BytesIO(r.content))
    assert len(lecteur.pages) >= 2                                  # page de garde + contenu
    texte = " ".join(p.extract_text() for p in lecteur.pages)
    assert "Index B-tree" in texte and "Page 2 /" in texte          # notion (v_fiche_notions) et pied de page


def test_fiche_pdf_d_un_autre_etudiant_introuvable(client, sarra, fiche):
    assert client.get(f"/fiches/{fiche['fiche_id']}/pdf", headers=sarra).status_code == 404


def test_fiche_pdf_ancien_format_refusee(client, amine):
    """Les fiches Markdown des données de test n'ont pas de JSON : 409."""
    anciennes = [f for f in client.get("/documents/1/fiches", headers=amine).json() if f["format"] == "MARKDOWN"]
    if not anciennes:
        pytest.skip("aucune ancienne fiche Markdown dans la base")
    assert client.get(f"/fiches/{anciennes[0]['fiche_id']}/pdf", headers=amine).status_code == 409


def test_generer_qcm_sans_reveler_la_reponse(client, amine, qcm):
    detail = client.get(f"/qcm/{qcm['qcm_id']}", headers=amine)
    assert detail.status_code == 200
    questions = detail.json()["questions"]
    assert len(questions) == 3
    assert [ch["lettre"] for ch in questions[0]["choix"]] == ["A", "B", "C", "D"]
    assert "est_correct" not in json.dumps(detail.json()).lower()


def test_expliquer(client, amine, document):
    r = client.post(f"/documents/{document['document_id']}/expliquer", headers=amine,
                    json={"question": "À quoi sert une clé étrangère ?"})
    assert r.status_code == 200, r.text
    corps = r.json()
    assert "[p. 2]" in corps["reponse"]
    assert corps["mode_demo"] is False
    assert len(corps["passages"]) >= 1


# --------------------------------------------------------------------------
# Passage d'un QCM et révision
# --------------------------------------------------------------------------
def test_tentative_complete(client, amine, qcm):
    detail = client.get(f"/qcm/{qcm['qcm_id']}", headers=amine).json()
    r = client.post(f"/qcm/{qcm['qcm_id']}/tentatives", headers=amine)
    assert r.status_code == 201
    tid = r.json()["tentative_id"]

    # correction interdite tant que la tentative est en cours
    assert client.get(f"/tentatives/{tid}/correction", headers=amine).status_code == 400

    # 2 bonnes réponses (choix A) et 1 fausse (choix D) -> 66,67 %
    for i, q in enumerate(detail["questions"]):
        choix = q["choix"][0] if i < 2 else q["choix"][3]
        r = client.post(f"/tentatives/{tid}/reponses", headers=amine,
                        json={"question_id": q["question_id"], "choix_id": choix["choix_id"]})
        assert r.status_code == 200
        assert "est_juste" not in r.json()

    resultat = client.post(f"/tentatives/{tid}/terminer", headers=amine).json()
    assert resultat["score"] == pytest.approx(66.67, abs=0.01)
    assert resultat["nb_cartes_creees"] == 1
    assert sum(c["est_juste"] for c in resultat["correction"]) == 2

    # répondre après la fin : refusé par pkg_qcm (ORA-20026)
    q = detail["questions"][0]
    r = client.post(f"/tentatives/{tid}/reponses", headers=amine,
                    json={"question_id": q["question_id"], "choix_id": q["choix"][0]["choix_id"]})
    assert r.status_code == 400
    assert r.json()["code"] == -20026


def test_revision_du_jour_et_notation(client, amine, sarra):
    r = client.get("/revision/aujourdhui", headers=amine)
    assert r.status_code == 200
    cartes = r.json()
    assert cartes, "les données de test contiennent des cartes dues"
    carte = cartes[0]
    assert {"encore", "difficile", "bien", "facile"} <= set(carte["intervalles"])

    # qualité hors bornes : refusée par la validation Pydantic
    assert client.post(f"/revision/cartes/{carte['carte_id']}", headers=amine,
                       json={"qualite": 7}).status_code == 422
    # carte d'un autre étudiant : introuvable
    assert client.post(f"/revision/cartes/{carte['carte_id']}", headers=sarra,
                       json={"qualite": 4}).status_code == 404


def test_tableau_de_bord(client, amine):
    r = client.get("/stats/tableau-bord", headers=amine)
    assert r.status_code == 200
    assert r.json()["nb_documents_indexes"] >= 2


# --------------------------------------------------------------------------
# Gestion : paramètres et administration
# --------------------------------------------------------------------------
def test_parametres_lecture(client, amine):
    cles = {p["cle"] for p in client.get("/parametres", headers=amine).json()}
    assert {"taille_passage", "questions_par_qcm"} <= cles


def test_parametres_modification_reservee_admin(client, amine):
    r = client.put("/parametres", headers=amine, json={"valeurs": {"questions_par_qcm": "12"}})
    assert r.status_code == 403


def test_parametre_invalide_refuse_par_la_base(client, admin):
    r = client.put("/parametres", headers=admin, json={"valeurs": {"taille_passage": "abc"}})
    assert r.status_code == 400
    assert r.json()["code"] == -20052


def test_admin_resume_et_tables(client, admin):
    resume = client.get("/admin/resume", headers=admin).json()
    assert resume["nb_packages"] == 7   # dont pkg_fiche (11_fiche_json.sql)
    assert resume["nb_invalides"] == 0
    tables = {t["table_nom"] for t in client.get("/admin/tables", headers=admin).json()}
    assert {"CHUNK", "QCM", "CARTE_REVISION"} <= tables
