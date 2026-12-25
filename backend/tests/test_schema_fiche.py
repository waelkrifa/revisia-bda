"""Tests du schéma de la fiche structurée (sans base ni LLM)."""
from __future__ import annotations

import copy
import sys
from pathlib import Path

import pytest
from pydantic import ValidationError

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.pdf import rendu  # noqa: E402
from app.schemas import FicheStructuree  # noqa: E402
from app.services import llm_factice  # noqa: E402
from app.services.generation import fiche_en_markdown  # noqa: E402

from .test_api import FICHE_VALIDE  # noqa: E402

PASSAGES = [
    {"CHUNK_ID": 1, "NUM_PAGE": 3, "CONTENU": "# Héritage\nUne classe Java est un modèle d'objets. "
     "L'héritage permet à une sous-classe de réutiliser le code de sa classe mère. "
     "Attention : Java n'autorise pas l'héritage multiple de classes."},
    {"CHUNK_ID": 2, "NUM_PAGE": 5, "CONTENU": "# Collections\nUne LIST conserve l'ordre d'insertion des éléments. "
     "Un SET est une collection qui refuse les doublons.\n```java\nList<String> l = new ArrayList<>();\n```"},
]


def _variante(**modifs) -> dict:
    d = copy.deepcopy(FICHE_VALIDE)
    d.update(modifs)
    return d


def test_fiche_valide():
    f = FicheStructuree.model_validate(FICHE_VALIDE)
    assert f.notions[1].page == 2                 # « p. 2 » -> 2
    assert f.comparaison.lignes[1] == ["Toute la table", ""]


@pytest.mark.parametrize("modifs", [
    {"notions": [{"terme": "X", "definition": "Y", "page": 0}]},        # page < 1
    {"notions": []},                                                    # au moins une notion
    {"a_retenir": ["a", "b", "c", "d", "e", "f"]},                      # 5 phrases au plus
    {"resume": "Trop court"},                                           # résumé de 20 caractères minimum
    {"sections": [{"titre": "Vide", "points": []}]},                    # section sans point
    {"pieges": [{"texte": "Sans page"}]},                               # page obligatoire
    {"comparaison": {"titre": "T", "colonnes": ["Seule"], "lignes": [["a"]]}},  # 2 colonnes minimum
])
def test_fiche_invalide(modifs):
    with pytest.raises(ValidationError):
        FicheStructuree.model_validate(_variante(**modifs))


def test_champ_obligatoire_absent():
    d = _variante()
    del d["notions"]
    with pytest.raises(ValidationError):
        FicheStructuree.model_validate(d)


def test_generateur_factice_produit_le_meme_format():
    f = FicheStructuree.model_validate(llm_factice.fiche("Java : POO", PASSAGES))
    assert {n.page for n in f.notions} <= {3, 5}
    assert f.exemple is not None and f.exemple.langage == "java"
    assert f.pieges and f.pieges[0].page == 3          # phrase « Attention : ... »
    assert len(f.a_retenir) <= 5


def test_markdown_et_utilitaires_pdf():
    f = FicheStructuree.model_validate(FICHE_VALIDE)
    md = fiche_en_markdown(f)
    assert md.startswith("# Index et clés étrangères") and "```sql" in md
    assert rendu.nom_fichier("Fiche : Java — Collections & Streams") == "Fiche_Java_Collections_Streams.pdf"
    assert rendu.temps_lecture(f) >= 1
    html = rendu.html_fiche(f, [{"TERME": "Index B-tree", "DEFINITION": "Arbre", "NUM_PAGE": 1}],
                            "BD", "Cours", __import__("datetime").datetime(2026, 12, 24))
    assert "24 décembre 2026" in html and "@font-face" in html


# --- QCM : la bonne réponse est donnée par son texte ---------------------------
def _question(**champs):
    from app.schemas import QuestionGeneree
    return QuestionGeneree.model_validate({
        "enonce": "Que contient un trigger ?", "choix": ["Un index", "Un bloc PL/SQL", "Une vue", "Un rôle"],
        "explication": "Un trigger est un bloc PL/SQL [p. 1]", **champs})


def test_qcm_index_deduit_du_texte():
    # l'index donné par le modèle (faux) ne l'emporte pas sur le texte recopié
    assert _question(bonne_reponse="un bloc PL/SQL ", index_correct=3).index_correct == 1


def test_qcm_identifiant_retire_de_l_explication():
    q = _question(bonne_reponse="Une vue", explication="C'est écrit [p. 1] (id=37).")
    assert q.explication == "C'est écrit [p. 1]."


@pytest.mark.parametrize("champs", [{}, {"bonne_reponse": "Une séquence"}])
def test_qcm_bonne_reponse_introuvable(champs):
    with pytest.raises(ValidationError):
        _question(**champs)
