"""Routes d'une fiche : lecture et export PDF."""
from urllib.parse import quote

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import Response

from .. import db
from ..pdf import rendu
from ..schemas import Fiche, FicheStructuree, en_minuscules
from ..securite import UtilisateurCourant, get_utilisateur_courant

router = APIRouter(prefix="/fiches", tags=["fiches"])


def _fiche(con, fiche_id: int, utilisateur_id: int) -> dict:
    # une fiche d'un autre étudiant est traitée comme inexistante (404)
    lignes = db.lire_vue(con, "SELECT FICHE_ID, DOCUMENT_ID, DOCUMENT, MATIERE, TITRE, CONTENU, "
                              "CONTENU_JSON, FORMAT, DATE_GENERATION FROM v_fiches "
                              "WHERE FICHE_ID = :f AND UTILISATEUR_ID = :u",
                         {"f": fiche_id, "u": utilisateur_id})
    if not lignes:
        raise HTTPException(404, "Fiche introuvable")
    return lignes[0]


@router.get("/{fiche_id}", response_model=Fiche)
def lire(fiche_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        ligne = _fiche(con, fiche_id, u.id)
    return Fiche(**en_minuscules(ligne))


@router.get("/{fiche_id}/pdf", response_class=Response,
            responses={200: {"content": {"application/pdf": {}}}})
def pdf(fiche_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    """PDF A4 de la fiche. Les notions sont lues dans v_fiche_notions, qui
    les extrait du JSON avec JSON_TABLE : c'est Oracle qui fournit le tableau."""
    with db.connexion(u.email) as con:
        ligne = _fiche(con, fiche_id, u.id)
        if ligne["FORMAT"] != "JSON":
            raise HTTPException(409, "Ancienne fiche au format Markdown : convertis-la au nouveau format "
                                     "pour la télécharger en PDF")
        notions = db.lire_vue(con, "SELECT RANG, TERME, DEFINITION, NUM_PAGE FROM v_fiche_notions "
                                   "WHERE FICHE_ID = :f ORDER BY RANG", {"f": fiche_id})
    fiche = FicheStructuree.model_validate(ligne["CONTENU_JSON"])
    contenu = rendu.pdf_fiche(fiche, notions, ligne["MATIERE"], ligne["DOCUMENT"], ligne["DATE_GENERATION"])
    nom = rendu.nom_fichier(fiche.titre)
    # filename pour les anciens navigateurs, filename* (RFC 5987) pour l'UTF-8
    return Response(content=contenu, media_type="application/pdf", headers={
        "Content-Disposition": f"attachment; filename=\"{nom}\"; filename*=UTF-8''{quote(nom)}",
        "Access-Control-Expose-Headers": "Content-Disposition",
    })
