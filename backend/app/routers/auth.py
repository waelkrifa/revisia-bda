"""Inscription et connexion."""
import oracledb
from fastapi import APIRouter, Depends, HTTPException

from .. import db
from ..schemas import Connexion, Inscription, Jeton, Utilisateur
from ..securite import (UtilisateurCourant, creer_jeton, get_utilisateur_courant,
                        hacher_mot_de_passe, verifier_mot_de_passe)

router = APIRouter(prefix="/auth", tags=["authentification"])


def _jeton(u: UtilisateurCourant) -> Jeton:
    return Jeton(access_token=creer_jeton(u),
                 utilisateur=Utilisateur(id=u.id, nom=u.nom, email=u.email, role=u.role))


@router.post("/inscription", response_model=Jeton, status_code=201)
def inscription(donnees: Inscription):
    # le hachage est calculé ici : le mot de passe en clair n'atteint jamais Oracle
    empreinte = hacher_mot_de_passe(donnees.mot_de_passe)
    with db.connexion(donnees.email) as con:
        (nouvel_id,) = db.appeler_procedure(
            con, "pkg_compte.inscrire", [donnees.nom, donnees.email, empreinte], [int])
    return _jeton(UtilisateurCourant(id=int(nouvel_id), nom=donnees.nom.strip(),
                                     email=donnees.email.strip().lower(), role="ETUDIANT"))


@router.post("/connexion", response_model=Jeton)
def connexion(donnees: Connexion):
    with db.connexion(donnees.email) as con:
        lignes = db.appeler_curseur(con, "pkg_compte.trouver_par_email", [donnees.email])
    # même message que l'e-mail existe ou non : on ne révèle pas les comptes
    if not lignes or not verifier_mot_de_passe(donnees.mot_de_passe, lignes[0]["MOT_DE_PASSE_HASH"]):
        raise HTTPException(401, "E-mail ou mot de passe incorrect")
    u = lignes[0]
    return _jeton(UtilisateurCourant(id=int(u["ID"]), nom=u["NOM"], email=u["EMAIL"], role=u["ROLE"]))


@router.get("/moi", response_model=Utilisateur)
def moi(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    return Utilisateur(id=u.id, nom=u.nom, email=u.email, role=u.role)
