"""Statistiques : v_progression_matiere, v_tableau_bord, mv_stats_globales."""
from fastapi import APIRouter, Depends

from .. import db
from ..schemas import Document, JourActivite, Matiere, TableauBord, en_minuscules
from ..securite import UtilisateurCourant, get_utilisateur_courant

router = APIRouter(prefix="/stats", tags=["statistiques"])


@router.get("/tableau-bord", response_model=TableauBord)
def tableau_bord(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        chiffres = db.lire_vue(con, "SELECT * FROM v_tableau_bord WHERE UTILISATEUR_ID = :u", {"u": u.id})[0]
        activite = db.lire_vue(con, "SELECT JOUR, NB_CARTES FROM v_activite_7j "
                                    "WHERE UTILISATEUR_ID = :u ORDER BY JOUR", {"u": u.id})
        matieres = db.lire_vue(con, "SELECT * FROM v_progression_matiere "
                                    "WHERE UTILISATEUR_ID = :u ORDER BY MATIERE", {"u": u.id})
        docs = db.lire_vue(con, "SELECT * FROM v_documents WHERE UTILISATEUR_ID = :u "
                                "ORDER BY DATE_IMPORT DESC, DOCUMENT_ID DESC FETCH FIRST 1 ROW ONLY", {"u": u.id})
        tentatives = db.lire_vue(con, "SELECT * FROM v_tentatives WHERE UTILISATEUR_ID = :u "
                                      "ORDER BY DATE_DEBUT DESC, TENTATIVE_ID DESC FETCH FIRST 1 ROW ONLY",
                                 {"u": u.id})
    c = en_minuscules(chiffres)
    return TableauBord(
        nb_documents_indexes=c["nb_documents_indexes"], nb_qcm_passes=c["nb_qcm_passes"],
        taux_reussite=c["taux_reussite"], serie_jours=c["serie_jours"],
        cartes_dues=c["cartes_dues"], nb_cartes=c["nb_cartes"],
        activite_7j=[JourActivite(jour=a["JOUR"].date(), nb_cartes=a["NB_CARTES"]) for a in activite],
        matieres=[Matiere(**en_minuscules(m)) for m in matieres],
        dernier_document=Document(**en_minuscules(docs[0])) if docs else None,
        derniere_tentative=en_minuscules(tentatives[0]) if tentatives else None)


@router.get("/matieres", response_model=list[Matiere])
def progression(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        lignes = db.lire_vue(con, "SELECT * FROM v_progression_matiere "
                                  "WHERE UTILISATEUR_ID = :u ORDER BY MATIERE", {"u": u.id})
    return [Matiere(**en_minuscules(l)) for l in lignes]


@router.get("/globales")
def globales(u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    """Statistiques de la plateforme (vue matérialisée recalculée chaque nuit)."""
    with db.connexion(u.email) as con:
        lignes = db.lire_vue(con, "SELECT * FROM mv_stats_globales")
    return en_minuscules(lignes[0]) if lignes else {}
