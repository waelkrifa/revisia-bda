"""Génération RAG : fiches, QCM et explications à partir des passages
trouvés par pkg_recherche. Le LLM réel est utilisé si LLM_API_KEY est
défini, sinon le générateur factice (mode démo).
"""
from __future__ import annotations

import json
import logging

from fastapi import HTTPException
from pydantic import ValidationError

from .. import db
from ..config import get_config
from ..schemas import QcmGenere
from . import embeddings, llm, llm_factice

log = logging.getLogger("revisia.generation")


def _contexte(passages: list[dict]) -> str:
    """Passages numérotés, avec leur page et leur identifiant, pour le prompt."""
    return "\n\n".join(f"[id={p['CHUNK_ID']}] [p. {p['NUM_PAGE']}]\n{p['CONTENU']}" for p in passages)


def _verifier_indexe(doc: dict) -> None:
    if doc["STATUT"] != "INDEXE":
        raise HTTPException(400, f"Le document est au statut {doc['STATUT']} : il doit être INDEXE")


# --- Fiche ---------------------------------------------------------------------
def generer_fiche(con, doc: dict) -> tuple[int, str, str, list[dict]]:
    passages = db.appeler_curseur(con, "pkg_recherche.passages_representatifs", [doc["DOCUMENT_ID"], 8])
    if not passages:
        raise HTTPException(400, "Le document n'a aucun passage")
    if get_config().mode_demo:
        contenu = llm_factice.fiche(doc["TITRE"], passages)
    else:
        contenu = llm.completer(llm.prompt_systeme("fiche"),
                                f"Document : {doc['TITRE']}\n\nPassages :\n{_contexte(passages)}")
    titre = next((l[2:].strip() for l in contenu.splitlines() if l.startswith("# ")),
                 f"Fiche : {doc['TITRE']}")[:255]
    # INSERT par le package ; trg_doc_statut_fiche vérifie le statut INDEXE
    (fiche_id,) = db.appeler_procedure(con, "pkg_document.enregistrer_fiche",
                                       [doc["DOCUMENT_ID"], titre, contenu], [int])
    return int(fiche_id), titre, contenu, passages


# --- QCM -----------------------------------------------------------------------
def _demander_qcm(doc: dict, passages: list[dict], nb: int, difficulte: str) -> QcmGenere:
    if get_config().mode_demo:
        return QcmGenere.model_validate(llm_factice.qcm(doc["TITRE"], passages, nb, difficulte))
    systeme = (llm.prompt_systeme("qcm")
               .replace("{nb_questions}", str(nb)).replace("{difficulte}", difficulte))
    demande = f"Document : {doc['TITRE']}\n\nPassages :\n{_contexte(passages)}"
    erreur = None
    # un essai, puis un second en renvoyant l'erreur de validation au modèle
    for essai in range(2):
        message = demande if erreur is None else (
            f"{demande}\n\nTa réponse précédente était invalide ({erreur}). "
            "Renvoie uniquement le JSON demandé, conforme au format.")
        texte = llm.completer(systeme, message, json=True)
        try:
            return QcmGenere.model_validate(json.loads(texte))
        except (json.JSONDecodeError, ValidationError) as exc:
            erreur = str(exc)[:500]
            log.warning("QCM invalide (essai %s) : %s", essai + 1, erreur)
    raise HTTPException(502, "Le modèle n'a pas produit un QCM valide après deux essais")


def generer_qcm(con, doc: dict, nb_questions: int, difficulte: str) -> tuple[int, str, int]:
    k = min(max(nb_questions, 8), 20)
    passages = db.appeler_curseur(con, "pkg_recherche.passages_representatifs", [doc["DOCUMENT_ID"], k])
    if not passages:
        raise HTTPException(400, "Le document n'a aucun passage")
    resultat = _demander_qcm(doc, passages, nb_questions, difficulte)
    questions = resultat.questions[:nb_questions]
    if not questions:
        raise HTTPException(400, "Pas assez de contenu pour construire des questions")

    ids_valides = {p["CHUNK_ID"] for p in passages}
    (qcm_id,) = db.appeler_procedure(con, "pkg_qcm.creer_qcm",
                                     [doc["DOCUMENT_ID"], resultat.titre, len(questions), difficulte], [int])
    for q in questions:
        # un chunk_id inventé par le modèle est ignoré plutôt que de faire
        # échouer tout le QCM (le package refuserait un passage étranger)
        chunk = q.chunk_id if q.chunk_id in ids_valides else None
        libelles = db.tableau(con, "PKG_QCM.T_LIBELLES", q.choix)
        corrects = db.tableau(con, "PKG_QCM.T_INDICATEURS",
                              [1 if i == q.index_correct else 0 for i in range(4)])
        db.appeler_procedure(con, "pkg_qcm.ajouter_question",
                             [qcm_id, q.enonce, q.explication, chunk, libelles, corrects], [int])
    return int(qcm_id), resultat.titre, len(questions)


# --- Explication -----------------------------------------------------------------
def expliquer(con, doc: dict, question: str) -> tuple[str, list[dict]]:
    vecteur = db.vecteur(embeddings.encoder_un(question))
    passages = db.appeler_curseur(con, "pkg_recherche.rechercher_passages",
                                  [vecteur, doc["DOCUMENT_ID"], 5])
    if get_config().mode_demo:
        return llm_factice.explication(question, passages), passages
    reponse = llm.completer(llm.prompt_systeme("explication"),
                            f"Question : {question}\n\nPassages :\n{_contexte(passages)}")
    return reponse, passages
