"""Import d'un document : extraction, découpage, embeddings, envoi à Oracle.

Le fichier n'est jamais stocké : seuls les passages et leurs vecteurs
sont enregistrés, par pkg_document.ajouter_chunks.
"""
from __future__ import annotations

import io
import logging
import re
import time

from fastapi import HTTPException

from .. import db
from ..schemas import ResultatImport
from . import embeddings

log = logging.getLogger("revisia.indexation")

TAILLE_DEFAUT = 800
CHEVAUCHEMENT = 100
# un fichier texte n'a pas de pages : on découpe en « pages » d'environ
# 3 000 caractères (une page imprimée), sauf si le fichier contient des
# sauts de page (\f) ou des marqueurs <!-- page N -->
TAILLE_PAGE_TEXTE = 3000
_RE_MARQUEUR_PAGE = re.compile(r"<!--\s*page\s*\d*\s*-->", re.I)


def type_depuis_nom(nom: str) -> str:
    ext = nom.rsplit(".", 1)[-1].lower() if "." in nom else ""
    return {"pdf": "PDF", "md": "MD", "markdown": "MD", "txt": "TXT"}.get(ext, "NOTES")


# --- 1. Extraction page par page -------------------------------------------------
def extraire_pages(nom: str, contenu: bytes) -> list[str]:
    if type_depuis_nom(nom) == "PDF":
        from pypdf import PdfReader
        lecteur = PdfReader(io.BytesIO(contenu))
        pages = [(p.extract_text() or "") for p in lecteur.pages]
    else:
        try:
            texte = contenu.decode("utf-8")
        except UnicodeDecodeError:
            texte = contenu.decode("latin-1")
        if "\f" in texte:
            pages = texte.split("\f")
        elif _RE_MARQUEUR_PAGE.search(texte):
            pages = _RE_MARQUEUR_PAGE.split(texte)
            # le texte avant le premier marqueur (titre) appartient à la page 1
            if len(pages) > 1:
                pages = [pages[0] + "\n\n" + pages[1]] + pages[2:]
        else:
            pages = _decouper_longueur(texte, TAILLE_PAGE_TEXTE)
    pages = [_nettoyer(p) for p in pages]
    if not any(pages):
        raise ValueError("Aucun texte extractible (PDF scanné ou vide ?)")
    return pages


def _nettoyer(texte: str) -> str:
    texte = texte.replace("\x00", "")
    texte = re.sub(r"[ \t]+", " ", texte)
    texte = re.sub(r"\n{3,}", "\n\n", texte)
    return texte.strip()


def _decouper_longueur(texte: str, taille: int) -> list[str]:
    """Découpe en blocs de `taille` caractères environ, aux fins de paragraphe."""
    blocs, courant = [], ""
    for paragraphe in re.split(r"\n\s*\n", texte):
        if courant and len(courant) + len(paragraphe) > taille:
            blocs.append(courant)
            courant = ""
        courant = f"{courant}\n\n{paragraphe}" if courant else paragraphe
    if courant:
        blocs.append(courant)
    return blocs


# --- 2. Découpage en passages -----------------------------------------------------
def decouper(pages: list[str], taille: int = TAILLE_DEFAUT,
             chevauchement: int = CHEVAUCHEMENT) -> list[tuple[int, str]]:
    """Passages d'environ `taille` caractères, avec `chevauchement` caractères
    repris du passage précédent pour ne pas couper une idée en deux.
    Un passage ne déborde jamais sur la page suivante : la citation [p. X]
    reste exacte. Renvoie des couples (numéro de page, texte)."""
    passages: list[tuple[int, str]] = []
    for num_page, texte in enumerate(pages, start=1):
        debut = 0
        while debut < len(texte):
            fin = min(debut + taille, len(texte))
            if fin < len(texte):
                # couper de préférence à une fin de phrase, sinon à un espace
                coupe = max(texte.rfind(". ", debut + taille // 2, fin),
                            texte.rfind("\n", debut + taille // 2, fin))
                if coupe == -1:
                    coupe = texte.rfind(" ", debut + taille // 2, fin)
                if coupe != -1:
                    fin = coupe + 1
            morceau = texte[debut:fin].strip()
            if len(morceau) >= 20:  # ignore les miettes (numéros de page...)
                passages.append((num_page, morceau))
            if fin >= len(texte):
                break
            debut = max(fin - chevauchement, debut + 1)
            # repartir au début d'un mot
            espace = texte.find(" ", debut, fin)
            if espace != -1 and espace - debut < 30:
                debut = espace + 1
    return passages


def _taille_parametree(con) -> int:
    """Taille des passages lue dans PARAMETRE (écran Paramètres)."""
    lignes = db.lire_vue(con, "SELECT VALEUR FROM v_parametres WHERE CLE = 'taille_passage'")
    try:
        return int(lignes[0]["VALEUR"]) if lignes else TAILLE_DEFAUT
    except ValueError:
        return TAILLE_DEFAUT


# --- 3 et 4. Embeddings et envoi en une fois ------------------------------------
def indexer_document(document_id: int, nom: str, contenu: bytes, client_id: str) -> ResultatImport:
    debut = time.perf_counter()
    etapes: list[str] = []

    with db.connexion(client_id) as con:
        doc = db.lire_vue(con, "SELECT STATUT, NB_PASSAGES FROM v_documents WHERE DOCUMENT_ID = :d",
                          {"d": document_id})[0]
        taille = _taille_parametree(con)
    if doc["NB_PASSAGES"] > 0:
        raise HTTPException(400, "Ce document est déjà indexé : supprime-le pour le réimporter")

    try:
        pages = extraire_pages(nom, contenu)
        etapes.append(f"Extraction : {len(pages)} page(s)")
        passages = decouper(pages, taille)
        if not passages:
            raise ValueError("Le document ne contient pas assez de texte")
        etapes.append(f"Découpage : {len(passages)} passage(s) de {taille} caractères environ")
    except Exception as exc:
        log.warning("Extraction impossible pour le document %s : %s", document_id, exc)
        with db.connexion(client_id) as con:
            db.appeler_procedure(con, "pkg_document.marquer_erreur", [document_id])
        raise HTTPException(400, f"Extraction impossible : {exc}")

    vecteurs = embeddings.encoder([texte for _, texte in passages])
    etapes.append(f"Embeddings : {len(vecteurs)} vecteur(s) de {embeddings.DIMENSION} dimensions")

    # une seule transaction : ajouter_chunks (FORALL côté Oracle) puis
    # marquer_indexe. Si l'une échoue, rien n'est enregistré.
    with db.connexion(client_id) as con:
        num_pages = db.tableau(con, "PKG_DOCUMENT.T_TAB_NOMBRE", [p for p, _ in passages])
        contenus = db.tableau(con, "PKG_DOCUMENT.T_TAB_TEXTE", [t for _, t in passages])
        vecteurs_txt = db.tableau(con, "PKG_DOCUMENT.T_TAB_TEXTE",
                                  [embeddings.en_texte(v) for v in vecteurs])
        (nb_ajoutes,) = db.appeler_procedure(
            con, "pkg_document.ajouter_chunks", [document_id, num_pages, contenus, vecteurs_txt], [int])
        db.appeler_procedure(con, "pkg_document.marquer_indexe", [document_id, len(pages)])
    etapes.append(f"Enregistrement Oracle : {nb_ajoutes} passage(s), statut INDEXE")

    return ResultatImport(document_id=document_id, statut="INDEXE", nb_pages=len(pages),
                          nb_passages=int(nb_ajoutes), etapes=etapes,
                          duree_ms=int((time.perf_counter() - debut) * 1000))
