"""Écran « Base de données » : tables, objets PL/SQL, journal d'audit.

Lecture seule, ouverte à tout utilisateur connecté pour la démonstration
(les données exposées sont des métadonnées du schéma et le journal).
Le recalcul de la vue matérialisée est réservé aux administrateurs.
"""
from fastapi import APIRouter, Depends

from .. import db
from ..schemas import en_minuscules
from ..securite import UtilisateurCourant, get_admin, get_utilisateur_courant

router = APIRouter(prefix="/admin", tags=["administration"])


@router.get("/resume")
def resume(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        lignes = db.appeler_curseur(con, "pkg_admin.resume", [])
        stats = db.lire_vue(con, "SELECT * FROM mv_stats_globales")
    resultat = en_minuscules(lignes[0])
    resultat["stats_globales"] = en_minuscules(stats[0]) if stats else None
    return resultat


@router.get("/tables")
def tables(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        return [en_minuscules(l) for l in db.appeler_curseur(con, "pkg_admin.lister_tables", [])]


@router.get("/objets")
def objets(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        return [en_minuscules(l) for l in db.appeler_curseur(con, "pkg_admin.lister_objets", [])]


@router.get("/journal")
def journal(nb: int = 20, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        return [en_minuscules(l) for l in db.appeler_curseur(con, "pkg_admin.journal", [nb])]


@router.post("/rafraichir-stats")
def rafraichir(u: UtilisateurCourant = Depends(get_admin)):
    with db.connexion(u.email) as con:
        db.appeler_procedure(con, "pkg_admin.rafraichir_stats", [u.id])
        return en_minuscules(db.lire_vue(con, "SELECT * FROM mv_stats_globales")[0])
