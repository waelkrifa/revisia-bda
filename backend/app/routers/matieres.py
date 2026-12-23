"""Matières de l'étudiant connecté."""
from fastapi import APIRouter, Depends, Response

from .. import acces, db
from ..schemas import Matiere, MatiereCreation, en_minuscules
from ..securite import UtilisateurCourant, get_utilisateur_courant

router = APIRouter(prefix="/matieres", tags=["matières"])


@router.get("", response_model=list[Matiere])
def lister(statut: str | None = None, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    sql = "SELECT * FROM v_progression_matiere WHERE UTILISATEUR_ID = :u"
    params = {"u": u.id}
    if statut:
        sql += " AND STATUT = :s"
        params["s"] = statut.upper()
    with db.connexion(u.email) as con:
        lignes = db.lire_vue(con, sql + " ORDER BY MATIERE", params)
    return [Matiere(**en_minuscules(l)) for l in lignes]


@router.post("", response_model=Matiere, status_code=201)
def creer(donnees: MatiereCreation, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        (nouvel_id,) = db.appeler_procedure(
            con, "pkg_compte.creer_matiere", [u.id, donnees.nom, donnees.couleur], [int])
        ligne = acces.matiere(con, int(nouvel_id), u.id)
    return Matiere(**en_minuscules(ligne))


@router.delete("/{matiere_id}", status_code=204)
def supprimer(matiere_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        # le package vérifie lui-même que la matière appartient à l'utilisateur
        db.appeler_procedure(con, "pkg_compte.supprimer_matiere", [matiere_id, u.id])
    return Response(status_code=204)
