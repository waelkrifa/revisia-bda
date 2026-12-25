"""Schémas Pydantic des requêtes et réponses."""
from __future__ import annotations

import re
from datetime import date, datetime
from decimal import Decimal
from typing import Annotated, Literal

from pydantic import BaseModel, BeforeValidator, ConfigDict, Field, field_validator, model_validator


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


# --- Fiche structurée (format JSON strict attendu du LLM) ---------------------
# Même structure que le schéma JSON de la contrainte ck_fiche_json
# (database/11_fiche_json.sql) : Pydantic refuse une réponse invalide
# avant l'appel au package, Oracle reste le dernier rempart.
_RE_NOMBRE = re.compile(r"\d+")


def _page(v):
    """Page source : accepte 3, "3", "p. 3" ou 3.0 (Decimal lu dans Oracle)."""
    if isinstance(v, str):
        trouve = _RE_NOMBRE.search(v)
        return int(trouve.group()) if trouve else v
    if isinstance(v, (float, Decimal)) and v == int(v):
        return int(v)
    return v


Page = Annotated[int, BeforeValidator(_page), Field(ge=1, le=100000)]
Texte = Annotated[str, Field(min_length=1, max_length=4000)]


class ElementCite(Schema):
    texte: Texte
    page: Page


class Notion(Schema):
    terme: str = Field(min_length=1, max_length=200)
    definition: Texte
    page: Page


class SectionFiche(Schema):
    titre: str = Field(min_length=1, max_length=200)
    points: list[ElementCite] = Field(min_length=1, max_length=12)


class Comparaison(Schema):
    titre: str = Field(min_length=1, max_length=200)
    colonnes: list[str] = Field(min_length=2, max_length=6)
    lignes: list[list[str]] = Field(min_length=1, max_length=15)
    page: Page | None = None

    @field_validator("lignes")
    @classmethod
    def lignes_completes(cls, v: list[list[str]], info) -> list[list[str]]:
        # une ligne trop courte est complétée, une ligne trop longue coupée :
        # le tableau reste rectangulaire sans rejeter toute la fiche
        n = len(info.data.get("colonnes") or [])
        return [[str(c) for c in (l + [""] * n)[:n]] for l in v] if n else v


class ExempleCode(Schema):
    titre: str = Field(min_length=1, max_length=200)
    langage: str = Field(default="", max_length=30)
    code: str = Field(min_length=1, max_length=8000)
    explication: str = Field(default="", max_length=4000)
    page: Page | None = None


class QuestionQuiz(Schema):
    question: Texte
    reponse: Texte
    page: Page | None = None


class FicheStructuree(Schema):
    titre: str = Field(min_length=3, max_length=255)
    sous_titre: str | None = Field(default=None, max_length=255)
    resume: str = Field(min_length=20, max_length=2000)
    objectifs: list[str] = Field(min_length=1, max_length=8)
    notions: list[Notion] = Field(min_length=1, max_length=16)
    sections: list[SectionFiche] = Field(min_length=1, max_length=10)
    comparaison: Comparaison | None = None
    exemple: ExempleCode | None = None
    pieges: list[ElementCite] = Field(default_factory=list, max_length=8)
    a_retenir: list[str] = Field(min_length=1, max_length=5)
    mini_quiz: list[QuestionQuiz] = Field(default_factory=list, max_length=8)


# --- Génération ------------------------------------------------------------
class Fiche(Schema):
    fiche_id: int
    document_id: int
    titre: str
    contenu: str
    date_generation: datetime
    # MARKDOWN (anciennes fiches) ou JSON (fiche structurée)
    format: str = "MARKDOWN"
    contenu_json: FicheStructuree | None = None
    matiere: str | None = None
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
    explication: str = Field(min_length=3)
    # Le modèle recopie le bon choix : il se trompait parfois en donnant sa
    # position, avec une explication pourtant juste. L'index en est déduit.
    bonne_reponse: str | None = None
    index_correct: int | None = Field(default=None, ge=0, le=3)
    chunk_id: int | None = None

    @field_validator("choix")
    @classmethod
    def choix_distincts(cls, v: list[str]) -> list[str]:
        v = [c.strip()[:500] for c in v]
        if any(not c for c in v) or len(set(v)) != 4:
            raise ValueError("4 choix non vides et distincts attendus")
        return v

    @field_validator("explication")
    @classmethod
    def sans_identifiant(cls, v: str) -> str:
        # l'identifiant interne du passage, parfois recopié : « (id=37) »
        return re.sub(r"\s*[(\[]id\s*=\s*\d+[)\]]", "", v)

    @model_validator(mode="after")
    def situer_bonne_reponse(self):
        if self.bonne_reponse is not None:
            cible = self.bonne_reponse.strip()[:500].casefold()
            positions = [i for i, c in enumerate(self.choix) if c.casefold() == cible]
            if len(positions) != 1:
                raise ValueError("bonne_reponse doit recopier exactement un des 4 choix")
            self.index_correct = positions[0]
        elif self.index_correct is None:
            raise ValueError("bonne_reponse est obligatoire")
        return self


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
