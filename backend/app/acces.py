"""Contrôles d'appartenance : un étudiant ne voit que ses propres données.

Chaque vue expose UTILISATEUR_ID ; une ressource qui n'appartient pas à
l'utilisateur connecté est traitée comme inexistante (404), pour ne pas
révéler qu'elle existe.
"""
from fastapi import HTTPException

from . import db


def _une_ligne(con, sql: str, params: dict, message: str) -> dict:
    lignes = db.lire_vue(con, sql, params)
    if not lignes:
        raise HTTPException(404, message)
    return lignes[0]


def document(con, document_id: int, utilisateur_id: int) -> dict:
    return _une_ligne(con, "SELECT * FROM v_documents WHERE DOCUMENT_ID = :d AND UTILISATEUR_ID = :u",
                      {"d": document_id, "u": utilisateur_id}, "Document introuvable")


def matiere(con, matiere_id: int, utilisateur_id: int) -> dict:
    return _une_ligne(con, "SELECT * FROM v_progression_matiere WHERE MATIERE_ID = :m AND UTILISATEUR_ID = :u",
                      {"m": matiere_id, "u": utilisateur_id}, "Matière introuvable")


def qcm(con, qcm_id: int, utilisateur_id: int) -> dict:
    return _une_ligne(con, "SELECT * FROM v_qcm WHERE QCM_ID = :q AND UTILISATEUR_ID = :u",
                      {"q": qcm_id, "u": utilisateur_id}, "QCM introuvable")


def tentative(con, tentative_id: int, utilisateur_id: int) -> dict:
    return _une_ligne(con, "SELECT * FROM v_tentatives WHERE TENTATIVE_ID = :t AND UTILISATEUR_ID = :u",
                      {"t": tentative_id, "u": utilisateur_id}, "Tentative introuvable")


def carte(con, carte_id: int, utilisateur_id: int) -> dict:
    return _une_ligne(con, "SELECT * FROM v_cartes WHERE CARTE_ID = :c AND UTILISATEUR_ID = :u",
                      {"c": carte_id, "u": utilisateur_id}, "Carte introuvable")
