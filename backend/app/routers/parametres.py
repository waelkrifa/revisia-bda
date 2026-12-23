"""Paramètres de l'application (table PARAMETRE via v_parametres et pkg_admin)."""
from fastapi import APIRouter, Depends

from .. import db
from ..schemas import MiseAJourParametres, Parametre, en_minuscules
from ..securite import UtilisateurCourant, get_admin, get_utilisateur_courant

router = APIRouter(prefix="/parametres", tags=["paramètres"])


def _lister(con) -> list[Parametre]:
    return [Parametre(**en_minuscules(l))
            for l in db.lire_vue(con, "SELECT * FROM v_parametres ORDER BY CLE")]


@router.get("", response_model=list[Parametre])
def lister(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        return _lister(con)


@router.put("", response_model=list[Parametre])
def modifier(donnees: MiseAJourParametres, u: UtilisateurCourant = Depends(get_admin)):
    """Réservé au rôle ADMIN : vérifié ici (403) ET dans pkg_admin (ORA-20050).
    Toutes les valeurs sont modifiées dans une seule transaction."""
    with db.connexion(u.email) as con:
        for cle, valeur in donnees.valeurs.items():
            db.appeler_procedure(con, "pkg_admin.modifier_parametre", [u.id, cle, valeur])
        return _lister(con)
