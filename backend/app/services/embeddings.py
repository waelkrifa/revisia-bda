"""Embeddings locaux avec fastembed (ONNX Runtime, sans PyTorch).

Même modèle que sentence-transformers, all-MiniLM-L6-v2 : 384 dimensions,
ce qui correspond à la colonne CHUNK.EMBEDDING VECTOR(384, FLOAT32).
Le modèle (environ 90 Mo) est téléchargé au premier lancement dans
backend/models/ (ignoré par Git), puis chargé une seule fois.
"""
from __future__ import annotations

import logging
import threading

from ..config import get_config

log = logging.getLogger("revisia.embeddings")

DIMENSION = 384
_modele = None
_verrou = threading.Lock()


def charger_modele():
    global _modele
    with _verrou:
        if _modele is None:
            from fastembed import TextEmbedding
            cfg = get_config()
            log.info("Chargement du modèle d'embeddings %s", cfg.embedding_model)
            _modele = TextEmbedding(model_name=cfg.embedding_model,
                                    cache_dir=str(cfg.dossier_modeles))
    return _modele


def encoder(textes: list[str]) -> list[list[float]]:
    """Un vecteur de 384 floats par texte."""
    if not textes:
        return []
    vecteurs = [v.tolist() for v in charger_modele().embed(textes, batch_size=32)]
    if len(vecteurs[0]) != DIMENSION:
        raise RuntimeError(f"Le modèle renvoie {len(vecteurs[0])} dimensions, {DIMENSION} attendues")
    return vecteurs


def encoder_un(texte: str) -> list[float]:
    return encoder([texte])[0]


def en_texte(vecteur: list[float]) -> str:
    """Format texte « [x1,x2,...] » lu par TO_VECTOR dans pkg_document.ajouter_chunks."""
    return "[" + ",".join(f"{x:.7g}" for x in vecteur) + "]"
