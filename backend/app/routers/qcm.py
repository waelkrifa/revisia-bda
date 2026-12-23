"""Passage d'un QCM : questions sans réponses, tentative, correction."""
from fastapi import APIRouter, Depends, HTTPException

from .. import acces, db
from ..schemas import (ChoixPublic, Correction, QcmPublic, QuestionPublique, ReponseDonnee,
                       ResultatTentative, en_minuscules)
from ..securite import UtilisateurCourant, get_utilisateur_courant

router = APIRouter(tags=["QCM"])


@router.get("/qcm")
def lister(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        lignes = db.lire_vue(con, "SELECT * FROM v_qcm WHERE UTILISATEUR_ID = :u ORDER BY QCM_ID DESC",
                             {"u": u.id})
    return [en_minuscules(l) for l in lignes]


@router.get("/qcm/{qcm_id}", response_model=QcmPublic)
def detail(qcm_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    """Le QCM tel que l'étudiant le voit : v_qcm_choix n'a pas de colonne EST_CORRECT."""
    with db.connexion(u.email) as con:
        q = acces.qcm(con, qcm_id, u.id)
        questions = db.lire_vue(con, "SELECT QUESTION_ID, NUMERO, ENONCE FROM v_qcm_questions "
                                     "WHERE QCM_ID = :q ORDER BY NUMERO", {"q": qcm_id})
        choix = db.lire_vue(con, "SELECT CHOIX_ID, QUESTION_ID, LETTRE, LIBELLE FROM v_qcm_choix "
                                 "WHERE QCM_ID = :q ORDER BY QUESTION_ID, LETTRE", {"q": qcm_id})
    par_question: dict[int, list[ChoixPublic]] = {}
    for c in choix:
        par_question.setdefault(c["QUESTION_ID"], []).append(
            ChoixPublic(choix_id=c["CHOIX_ID"], lettre=c["LETTRE"], libelle=c["LIBELLE"]))
    return QcmPublic(
        qcm_id=q["QCM_ID"], document_id=q["DOCUMENT_ID"], document=q["DOCUMENT"], matiere=q["MATIERE"],
        titre=q["TITRE"], difficulte=q["DIFFICULTE"], nb_questions=len(questions),
        questions=[QuestionPublique(question_id=x["QUESTION_ID"], numero=x["NUMERO"], enonce=x["ENONCE"],
                                    choix=par_question.get(x["QUESTION_ID"], [])) for x in questions])


@router.post("/qcm/{qcm_id}/tentatives", status_code=201)
def demarrer(qcm_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        acces.qcm(con, qcm_id, u.id)
        (tentative_id,) = db.appeler_procedure(con, "pkg_qcm.demarrer_tentative", [qcm_id, u.id], [int])
    return {"tentative_id": int(tentative_id), "qcm_id": qcm_id}


@router.get("/tentatives")
def historique(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        lignes = db.lire_vue(con, "SELECT * FROM v_tentatives WHERE UTILISATEUR_ID = :u "
                                  "ORDER BY DATE_DEBUT DESC, TENTATIVE_ID DESC", {"u": u.id})
    return [en_minuscules(l) for l in lignes]


@router.post("/tentatives/{tentative_id}/reponses")
def repondre(tentative_id: int, reponse: ReponseDonnee,
             u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    """Enregistre (ou remplace) la réponse. Le résultat n'est pas renvoyé :
    la correction n'est visible qu'à la fin de la tentative."""
    with db.connexion(u.email) as con:
        acces.tentative(con, tentative_id, u.id)
        db.appeler_procedure(con, "pkg_qcm.enregistrer_reponse",
                             [tentative_id, reponse.question_id, reponse.choix_id], [int])
    return {"enregistree": True}


def _correction(con, tentative_id: int) -> list[Correction]:
    lignes = db.lire_vue(con, "SELECT * FROM v_correction WHERE TENTATIVE_ID = :t ORDER BY NUMERO",
                         {"t": tentative_id})
    return [Correction(**en_minuscules(l)) for l in lignes]


@router.post("/tentatives/{tentative_id}/terminer", response_model=ResultatTentative)
def terminer(tentative_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        acces.tentative(con, tentative_id, u.id)
        # score, statut TERMINEE et cartes de révision : tout est fait par pkg_qcm
        score, nb_cartes = db.appeler_procedure(con, "pkg_qcm.terminer_tentative",
                                                [tentative_id], [float, int])
        correction = _correction(con, tentative_id)
    return ResultatTentative(tentative_id=tentative_id, score=score, nb_cartes_creees=nb_cartes,
                             correction=correction)


@router.get("/tentatives/{tentative_id}/correction", response_model=ResultatTentative)
def correction(tentative_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        t = acces.tentative(con, tentative_id, u.id)
        if t["STATUT"] != "TERMINEE":
            raise HTTPException(400, "La correction est disponible à la fin de la tentative")
        lignes = _correction(con, tentative_id)
    return ResultatTentative(tentative_id=tentative_id, score=t["SCORE"] or 0,
                             nb_cartes_creees=0, correction=lignes)
