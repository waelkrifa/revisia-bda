"""Révision espacée SM-2 (pkg_revision)."""
from fastapi import APIRouter, Depends

from .. import acces, db
from ..schemas import Qualite, en_minuscules
from ..securite import UtilisateurCourant, get_utilisateur_courant

router = APIRouter(prefix="/revision", tags=["révision"])

# boutons de l'interface : Encore / Difficile / Bien / Facile
BOUTONS = {"encore": 1, "difficile": 3, "bien": 4, "facile": 5}


@router.get("/aujourdhui")
def aujourdhui(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    """Cartes dues (pkg_revision.cartes_du_jour) avec, pour chaque bouton,
    l'intervalle que donnerait SM-2 (simuler_intervalle, sans modifier la carte)."""
    with db.connexion(u.email) as con:
        cartes = db.appeler_curseur(con, "pkg_revision.cartes_du_jour", [u.id])
        resultat = []
        for c in cartes:
            carte = en_minuscules(c)
            carte["intervalles"] = {
                nom: db.appeler_fonction(con, "pkg_revision.simuler_intervalle", int, [c["CARTE_ID"], q])
                for nom, q in BOUTONS.items()}
            resultat.append(carte)
    return resultat


@router.get("/cartes")
def toutes(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        lignes = db.lire_vue(con, "SELECT * FROM v_cartes WHERE UTILISATEUR_ID = :u "
                                  "ORDER BY PROCHAINE_DATE, CARTE_ID", {"u": u.id})
    return [en_minuscules(l) for l in lignes]


@router.post("/cartes/{carte_id}")
def noter(carte_id: int, donnees: Qualite, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        acces.carte(con, carte_id, u.id)
        db.appeler_procedure(con, "pkg_revision.maj_carte_sm2", [carte_id, donnees.qualite])
        carte = acces.carte(con, carte_id, u.id)
    return en_minuscules(carte)
