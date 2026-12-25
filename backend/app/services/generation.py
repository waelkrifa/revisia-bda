"""Génération RAG : fiches, QCM et explications à partir des passages
trouvés par pkg_recherche. Le LLM réel est utilisé si LLM_API_KEY est
défini, sinon le générateur factice (mode démo).
"""
from __future__ import annotations

import json
import logging

import oracledb

from fastapi import HTTPException
from pydantic import ValidationError

from .. import db
from ..config import get_config
from ..schemas import FicheStructuree, QcmGenere
from . import embeddings, llm, llm_factice

log = logging.getLogger("revisia.generation")


def _contexte(passages: list[dict]) -> str:
    """Passages numérotés, avec leur page et leur identifiant, pour le prompt."""
    return "\n\n".join(f"[id={p['CHUNK_ID']}] [p. {p['NUM_PAGE']}]\n{p['CONTENU']}" for p in passages)


def _verifier_indexe(doc: dict) -> None:
    if doc["STATUT"] != "INDEXE":
        raise HTTPException(400, f"Le document est au statut {doc['STATUT']} : il doit être INDEXE")


# --- Fiche ---------------------------------------------------------------------
def fiche_en_markdown(f: FicheStructuree) -> str:
    """Version Markdown d'une fiche structurée, rangée dans FICHE.CONTENU :
    lisible par les écrans et les outils qui ne connaissent que le texte."""
    l = [f"# {f.titre}"]
    if f.sous_titre:
        l.append(f"_{f.sous_titre}_")
    l += ["", "## Résumé", f.resume, "", "## Objectifs"] + [f"- {o}" for o in f.objectifs]
    l += ["", "## Notions clés"] + [f"- **{n.terme}** : {n.definition} [p. {n.page}]" for n in f.notions]
    for s in f.sections:
        l += ["", f"## {s.titre}"] + [f"- {p.texte} [p. {p.page}]" for p in s.points]
    if f.comparaison:
        c = f.comparaison
        l += ["", f"## {c.titre}", "| " + " | ".join(c.colonnes) + " |",
              "|" + "---|" * len(c.colonnes)] + ["| " + " | ".join(r) + " |" for r in c.lignes]
    if f.exemple:
        e = f.exemple
        l += ["", f"## Exemple : {e.titre}", f"```{e.langage}", e.code.rstrip(), "```", e.explication]
    if f.pieges:
        l += ["", "## Pièges à éviter"] + [f"- {p.texte} [p. {p.page}]" for p in f.pieges]
    l += ["", "## À retenir"] + [f"- {a}" for a in f.a_retenir]
    if f.mini_quiz:
        l += ["", "## Mini-quiz"] + [f"- {q.question} → {q.reponse}" for q in f.mini_quiz]
    return "\n".join(l)


def _demander_fiche(doc: dict, passages: list[dict]) -> FicheStructuree:
    if get_config().mode_demo:
        return FicheStructuree.model_validate(llm_factice.fiche(doc["TITRE"], passages))
    # rappel des clés placé en dernier : sur une longue réponse, le modèle
    # oublie sinon parfois une clé
    cles = ", ".join(FicheStructuree.model_fields)
    demande = (f"Document : {doc['TITRE']}\n\nPassages :\n{_contexte(passages)}\n\n"
               f"L'objet JSON doit contenir toutes ces clés, au premier niveau : {cles}.")
    log.info("Génération de la fiche du document %s", doc["DOCUMENT_ID"])
    erreur = None
    # même principe que le QCM : un essai, puis un second avec l'erreur
    # de validation renvoyée au modèle pour qu'il la corrige
    for essai in range(2):
        message = demande if erreur is None else (
            f"{demande}\n\nTa réponse précédente était invalide ({erreur}). "
            "Renvoie uniquement le JSON demandé, conforme au format.")
        texte = llm.completer(llm.prompt_systeme("fiche"), message, json=True)
        try:
            return FicheStructuree.model_validate(json.loads(texte))
        except (json.JSONDecodeError, ValidationError) as exc:
            erreur = str(exc)[:800]
            log.warning("Fiche invalide (essai %s) : %s", essai + 1, erreur)
    raise HTTPException(502, "Le modèle n'a pas produit une fiche valide après deux essais")


def generer_fiche(con, doc: dict) -> tuple[int, FicheStructuree, list[dict]]:
    passages = db.appeler_curseur(con, "pkg_recherche.passages_representatifs", [doc["DOCUMENT_ID"], 10])
    if not passages:
        raise HTTPException(400, "Le document n'a aucun passage")
    fiche = _demander_fiche(doc, passages)
    # JSON et Markdown transmis en CLOB : une fiche peut dépasser les
    # 32 767 caractères d'un VARCHAR2 PL/SQL. pkg_fiche lit le titre dans
    # le JSON et la contrainte ck_fiche_json valide sa structure.
    texte_json = fiche.model_dump_json()
    (fiche_id,) = db.appeler_procedure(con, "pkg_fiche.enregistrer_fiche_json", [
        doc["DOCUMENT_ID"],
        con.createlob(oracledb.DB_TYPE_CLOB, texte_json),
        con.createlob(oracledb.DB_TYPE_CLOB, fiche_en_markdown(fiche)),
    ], [int])
    return int(fiche_id), fiche, passages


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
