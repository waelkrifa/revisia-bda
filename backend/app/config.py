"""Configuration lue dans le fichier .env à la racine du dépôt.

Aucune valeur secrète n'a de valeur par défaut dans le code : si une
variable obligatoire manque, l'application refuse de démarrer.
"""
from functools import lru_cache
from pathlib import Path
import os

from dotenv import load_dotenv

RACINE = Path(__file__).resolve().parents[2]
load_dotenv(RACINE / ".env")


def _obligatoire(nom: str) -> str:
    valeur = os.getenv(nom, "").strip()
    if not valeur:
        raise RuntimeError(f"Variable {nom} absente du fichier .env")
    return valeur


class Config:
    def __init__(self) -> None:
        self.db_host = os.getenv("DB_HOST", "localhost")
        self.db_port = int(os.getenv("DB_PORT", "1521"))
        self.db_service = os.getenv("DB_SERVICE", "FREEPDB1")
        self.db_user = os.getenv("DB_USER", "REVISIA_APP")
        self.db_password = _obligatoire("DB_PASSWORD")
        # schéma propriétaire des objets (le backend se connecte en REVISIA_APP)
        self.db_schema = os.getenv("APP_USER", "REVISIA").upper()

        self.jwt_secret = _obligatoire("JWT_SECRET")
        self.jwt_duree_heures = int(os.getenv("JWT_DUREE_HEURES", "12"))

        self.llm_base_url = os.getenv("LLM_BASE_URL", "https://api.groq.com/openai/v1")
        self.llm_api_key = os.getenv("LLM_API_KEY", "").strip()
        self.llm_model = os.getenv("LLM_MODEL", "llama-3.3-70b-versatile")
        self.embedding_model = os.getenv(
            "EMBEDDING_MODEL", "sentence-transformers/all-MiniLM-L6-v2")
        self.dossier_modeles = RACINE / "backend" / "models"

        self.origines_cors = [
            o.strip() for o in os.getenv(
                "CORS_ORIGINES", "http://localhost:5000,http://127.0.0.1:5000").split(",")
            if o.strip()
        ]

    @property
    def mode_demo(self) -> bool:
        """Sans clé d'API, la génération utilise le générateur factice."""
        return not self.llm_api_key

    @property
    def dsn(self) -> str:
        return f"{self.db_host}:{self.db_port}/{self.db_service}"


@lru_cache
def get_config() -> Config:
    return Config()
