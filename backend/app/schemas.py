"""Schémas Pydantic des requêtes et réponses."""
from __future__ import annotations

from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator


class Schema(BaseModel):
    model_config = ConfigDict(from_attributes=True)


# --- Authentification ------------------------------------------------------
class Inscription(Schema):
    nom: str = Field(min_length=2, max_length=100)
    email: str = Field(max_length=255)
    mot_de_passe: str = Field(min_length=8, max_length=72)


class Connexion(Schema):
    email: str
    mot_de_passe: str


class Utilisateur(Schema):
    id: int
    nom: str
    email: str
    role: str


class Jeton(Schema):
    access_token: str
    token_type: str = "bearer"
    utilisateur: Utilisateur


# --- Matières --------------------------------------------------------------
class MatiereCreation(Schema):
    nom: str = Field(min_length=1, max_length=100)
    couleur: str | None = Field(default=None, pattern=r"^#[0-9A-Fa-f]{6}$")


class Matiere(Schema):
    matiere_id: int
    matiere: str
    couleur: str
    nb_documents: int
    nb_documents_indexes: int
    nb_qcm: int
    nb_tentatives: int
    score_moyen: float | None
    cartes_dues: int
    dernier_passage: datetime | None
    derniere_activite: datetime | None
    statut: str


# --- Documents ---------------------------------------------------------------
TypeSource = Literal["PDF", "TXT", "MD", "NOTES"]


class DocumentCreation(Schema):
    matiere_id: int
    titre: str = Field(min_length=1, max_length=255)
    type_source: TypeSource = "PDF"
    nb_pages: int | None = Field(default=None, ge=1)


class Document(Schema):
    document_id: int
    matiere_id: int
    matiere: str
    couleur: str
    titre: str
    type_source: str
    nb_pages: int | None
    statut: str
    date_import: datetime
    nb_passages: int
    nb_passages_vectorises: int
    nb_fiches: int
    nb_qcm: int


class Passage(Schema):
    chunk_id: int
    document_id: int
    num_page: int
    ordre: int | None = None
    contenu: str
    distance: float | None = None
    similarite: float | None = None


class ResultatImport(Schema):
    document_id: int
    statut: str
    nb_pages: int
    nb_passages: int
    duree_ms: int
    etapes: list[str]


# --- Statistiques ------------------------------------------------------------
class JourActivite(Schema):
    jour: date
    nb_cartes: int


class TableauBord(Schema):
    nb_documents_indexes: int
    nb_qcm_passes: int
    taux_reussite: float | None
    serie_jours: int
    cartes_dues: int
    nb_cartes: int
    activite_7j: list[JourActivite]
    matieres: list[Matiere]
    dernier_document: Document | None
    derniere_tentative: dict | None


# --- Génération ------------------------------------------------------------
class Fiche(Schema):
    fiche_id: int
    document_id: int
    titre: str
    contenu: str
    date_generation: datetime
    passages: list[Passage] = []


class DemandeQcm(Schema):
    nb_questions: int = Field(default=5, ge=1, le=30)
    difficulte: Literal["FACILE", "MOYEN", "DIFFICILE"] = "MOYEN"


class DemandeExplication(Schema):
    question: str = Field(min_length=3, max_length=1000)


class Explication(Schema):
    question: str
    reponse: str
    passages: list[Passage]
    mode_demo: bool


# Format JSON strict attendu du LLM pour un QCM
class QuestionGeneree(Schema):
    enonce: str = Field(min_length=5, max_length=1000)
    choix: list[str] = Field(min_length=4, max_length=4)
    index_correct: int = Field(ge=0, le=3)
    explication: str = Field(min_length=3)
    chunk_id: int | None = None

    @field_validator("choix")
    @classmethod
    def choix_distincts(cls, v: list[str]) -> list[str]:
        v = [c.strip()[:500] for c in v]
        if any(not c for c in v) or len(set(v)) != 4:
            raise ValueError("4 choix non vides et distincts attendus")
        return v


class QcmGenere(Schema):
    titre: str = Field(min_length=3, max_length=255)
    questions: list[QuestionGeneree] = Field(min_length=1)


# --- QCM et tentatives -------------------------------------------------------
class ChoixPublic(Schema):
    choix_id: int
    lettre: str
    libelle: str


class QuestionPublique(Schema):
    question_id: int
    numero: int
    enonce: str
    choix: list[ChoixPublic]


class QcmPublic(Schema):
    qcm_id: int
    document_id: int
    document: str
    matiere: str
    titre: str
    difficulte: str
    nb_questions: int
    questions: list[QuestionPublique]


class ReponseDonnee(Schema):
    question_id: int
    choix_id: int


class Correction(Schema):
    question_id: int
    numero: int
    enonce: str
    explication: str | None
    choix_donne_id: int | None
    choix_donne: str | None
    bonne_reponse_id: int
    bonne_reponse: str
    est_juste: int
    num_page: int | None


class ResultatTentative(Schema):
    tentative_id: int
    score: float
    nb_cartes_creees: int
    correction: list[Correction]


# --- Révision ----------------------------------------------------------------
class Qualite(Schema):
    qualite: int = Field(ge=0, le=5)


# --- Paramètres --------------------------------------------------------------
class Parametre(Schema):
    cle: str
    valeur: str
    description: str | None
    date_maj: datetime


class MiseAJourParametres(Schema):
    valeurs: dict[str, str]


def en_minuscules(ligne: dict) -> dict:
    """Clés Oracle (MAJUSCULES) -> attributs Pydantic (minuscules)."""
    return {k.lower(): v for k, v in ligne.items()}
