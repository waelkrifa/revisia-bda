"""Client LLM compatible OpenAI (Groq, Ollama...) : base_url configurable."""
from __future__ import annotations

from functools import lru_cache
from pathlib import Path

from ..config import get_config

DOSSIER_PROMPTS = Path(__file__).resolve().parents[1] / "prompts"

# Caractères typographiques que certains modèles (gpt-oss) emploient et que
# les polices de l'interface (Inter, Plus Jakarta Sans) n'ont pas : Flutter
# Web cherche alors des polices Noto de secours et affiche un avertissement
_REMPLACEMENTS = str.maketrans({
    "\u2011": "-",   # trait d'union insécable
    "\u2010": "-",   # trait d'union
    "\u2012": "-",   # tiret numérique
    "\u2212": "-",   # signe moins
    "\u202f": " ",   # espace fine insécable
    "\u2009": " ",   # espace fine
    "\u200b": "",    # espace sans chasse
})


def normaliser(texte: str) -> str:
    return texte.translate(_REMPLACEMENTS)


def prompt_systeme(nom: str) -> str:
    """Prompts système dans app/prompts/<nom>.txt (faciles à montrer dans le rapport)."""
    return (DOSSIER_PROMPTS / f"{nom}.txt").read_text(encoding="utf-8")


@lru_cache
def _client():
    from openai import OpenAI
    cfg = get_config()
    return OpenAI(base_url=cfg.llm_base_url, api_key=cfg.llm_api_key, timeout=60, max_retries=1)


def completer(systeme: str, utilisateur: str, json: bool = False, temperature: float = 0.3) -> str:
    options = {"response_format": {"type": "json_object"}} if json else {}
    reponse = _client().chat.completions.create(
        model=get_config().llm_model,
        messages=[{"role": "system", "content": systeme},
                  {"role": "user", "content": utilisateur}],
        temperature=temperature,
        **options)
    return normaliser(reponse.choices[0].message.content or "")
