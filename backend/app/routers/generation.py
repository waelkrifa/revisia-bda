"""Routes de génération : fiche, QCM, explication."""
from fastapi import APIRouter, Depends

from .. import acces, db
from ..config import get_config
from ..schemas import DemandeExplication, DemandeQcm, Explication, Fiche, Passage, en_minuscules
from ..securite import UtilisateurCourant, get_utilisateur_courant
from ..services import generation

router = APIRouter(prefix="/documents", tags=["génération"])


def _passages(lignes: list[dict]) -> list[Passage]:
    return [Passage(**en_minuscules(l)) for l in lignes]


@router.post("/{document_id}/fiche", response_model=Fiche, status_code=201)
def fiche(document_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        doc = acces.document(con, document_id, u.id)
        fiche_id, _fiche, passages = generation.generer_fiche(con, doc)
        ligne = db.lire_vue(con, "SELECT FICHE_ID, DOCUMENT_ID, TITRE, CONTENU, DATE_GENERATION, "
                                 "FORMAT, CONTENU_JSON, MATIERE FROM v_fiches WHERE FICHE_ID = :f",
                            {"f": fiche_id})[0]
    return Fiche(**en_minuscules(ligne), passages=_passages(passages))


@router.post("/{document_id}/qcm", status_code=201)
def qcm(document_id: int, demande: DemandeQcm, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        doc = acces.document(con, document_id, u.id)
        qcm_id, titre, nb = generation.generer_qcm(con, doc, demande.nb_questions, demande.difficulte)
    return {"qcm_id": qcm_id, "titre": titre, "nb_questions": nb, "mode_demo": get_config().mode_demo}


@router.post("/{document_id}/expliquer", response_model=Explication)
def expliquer(document_id: int, demande: DemandeExplication,
              u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        doc = acces.document(con, document_id, u.id)
        generation._verifier_indexe(doc)
        reponse, passages = generation.expliquer(con, doc, demande.question)
    return Explication(question=demande.question, reponse=reponse,
                       passages=_passages(passages), mode_demo=get_config().mode_demo)
