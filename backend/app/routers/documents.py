"""Documents : liste, création, suppression, passages, import."""
from fastapi import APIRouter, Depends, File, Form, HTTPException, Response, UploadFile

from .. import acces, db
from ..schemas import Document, DocumentCreation, Fiche, Passage, ResultatImport, en_minuscules
from ..securite import UtilisateurCourant, get_utilisateur_courant

router = APIRouter(prefix="/documents", tags=["documents"])

TAILLE_MAX = 20 * 1024 * 1024  # 20 Mo


@router.get("", response_model=list[Document])
def lister(matiere_id: int | None = None, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    sql = "SELECT * FROM v_documents WHERE UTILISATEUR_ID = :u"
    params: dict = {"u": u.id}
    if matiere_id is not None:
        sql += " AND MATIERE_ID = :m"
        params["m"] = matiere_id
    with db.connexion(u.email) as con:
        lignes = db.lire_vue(con, sql + " ORDER BY DATE_IMPORT DESC, DOCUMENT_ID DESC", params)
    return [Document(**en_minuscules(l)) for l in lignes]


@router.get("/{document_id}", response_model=Document)
def detail(document_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        return Document(**en_minuscules(acces.document(con, document_id, u.id)))


@router.post("", response_model=Document, status_code=201)
def creer(donnees: DocumentCreation, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        acces.matiere(con, donnees.matiere_id, u.id)
        (nouvel_id,) = db.appeler_procedure(
            con, "pkg_document.ajouter_document",
            [donnees.matiere_id, donnees.titre, donnees.type_source, donnees.nb_pages], [int])
        return Document(**en_minuscules(acces.document(con, int(nouvel_id), u.id)))


@router.delete("/{document_id}", status_code=204)
def supprimer(document_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        acces.document(con, document_id, u.id)
        db.appeler_procedure(con, "pkg_document.supprimer_document", [document_id])
    return Response(status_code=204)


@router.get("/{document_id}/passages", response_model=list[Passage])
def passages(document_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        acces.document(con, document_id, u.id)
        lignes = db.lire_vue(con, "SELECT CHUNK_ID, DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU "
                                  "FROM v_passages WHERE DOCUMENT_ID = :d ORDER BY ORDRE", {"d": document_id})
    return [Passage(**en_minuscules(l)) for l in lignes]


@router.get("/{document_id}/fiches", response_model=list[Fiche])
def fiches(document_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        acces.document(con, document_id, u.id)
        lignes = db.lire_vue(con, "SELECT FICHE_ID, DOCUMENT_ID, TITRE, CONTENU, DATE_GENERATION, "
                                  "FORMAT, CONTENU_JSON, MATIERE FROM v_fiches WHERE DOCUMENT_ID = :d ORDER BY DATE_GENERATION DESC",
                             {"d": document_id})
    return [Fiche(**en_minuscules(l)) for l in lignes]


@router.get("/{document_id}/qcm")
def qcm_du_document(document_id: int, u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    with db.connexion(u.email) as con:
        acces.document(con, document_id, u.id)
        lignes = db.lire_vue(con, "SELECT * FROM v_qcm WHERE DOCUMENT_ID = :d ORDER BY QCM_ID DESC",
                             {"d": document_id})
    return [en_minuscules(l) for l in lignes]


# --- Import --------------------------------------------------------------------
async def _lire_fichier(fichier: UploadFile) -> bytes:
    contenu = await fichier.read()
    if not contenu:
        raise HTTPException(400, "Fichier vide")
    if len(contenu) > TAILLE_MAX:
        raise HTTPException(413, "Fichier trop volumineux (20 Mo maximum)")
    return contenu


@router.post("/{document_id}/importer", response_model=ResultatImport)
async def importer(document_id: int, fichier: UploadFile = File(...),
                   u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    """Importe le fichier d'un document existant (statut EN_ATTENTE)."""
    from ..services import indexation
    contenu = await _lire_fichier(fichier)
    with db.connexion(u.email) as con:
        acces.document(con, document_id, u.id)
    return indexation.indexer_document(document_id, fichier.filename or "", contenu, u.email)


@router.post("/importer", response_model=ResultatImport, status_code=201)
async def creer_et_importer(matiere_id: int = Form(...), titre: str | None = Form(None),
                            fichier: UploadFile = File(...),
                            u: UtilisateurCourant = Depends(get_utilisateur_courant)):
    """Crée le document puis l'importe : ce qu'utilise la zone de dépôt de l'interface."""
    from ..services import indexation
    contenu = await _lire_fichier(fichier)
    nom = fichier.filename or "document"
    type_source = indexation.type_depuis_nom(nom)
    with db.connexion(u.email) as con:
        acces.matiere(con, matiere_id, u.id)
        (nouvel_id,) = db.appeler_procedure(
            con, "pkg_document.ajouter_document",
            [matiere_id, (titre or nom.rsplit(".", 1)[0])[:255], type_source, None], [int])
    return indexation.indexer_document(int(nouvel_id), nom, contenu, u.email)
