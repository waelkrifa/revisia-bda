"""Générateur factice, utilisé quand LLM_API_KEY est vide (mode démo).

Il ne « comprend » rien : il construit une fiche, un QCM et une
explication plausibles en réutilisant les phrases des passages, avec les
vraies pages sources. Toute la chaîne (recherche vectorielle, packages,
triggers, interface) fonctionne ainsi sans clé d'API.
"""
from __future__ import annotations

import random
import re

_RE_PHRASE = re.compile(r"(?<=[.!?])\s+(?=[A-ZÀÂÉÈÊÎÔÛÇ0-9])")
_MOTS_VIDES = set("""le la les un une des de du d l et ou en au aux a à est sont pour par sur dans
avec sans ce cet cette ces qui que quoi dont il elle ils elles on se sa son ses leur leurs ne pas plus
peut être fait comme mais donc car si tout tous toute toutes une deux même aussi très être avoir""".split())


def _phrases(texte: str) -> list[str]:
    texte = re.sub(r"```.*?```", " ", texte, flags=re.S)        # sans les blocs de code
    texte = re.sub(r"^#+\s.*$", " ", texte, flags=re.M)          # sans les titres
    # sans les lignes courtes non ponctuées (sous-titres, en-têtes de page)
    texte = "\n".join(l for l in texte.splitlines()
                      if len(l.strip()) > 80 or re.search(r"[.!?:»)]\s*$", l.strip()))
    texte = re.sub(r"\s+", " ", texte).strip()
    return [p.strip() for p in _RE_PHRASE.split(texte) if 40 <= len(p.strip()) <= 320]


def _mots(texte: str) -> set[str]:
    return {m for m in re.findall(r"[a-zà-ÿ0-9_:'-]{3,}", texte.lower()) if m not in _MOTS_VIDES}


def _terme_principal(phrase: str) -> str | None:
    """Terme technique de la phrase : mot en MAJUSCULES, sinon mot long."""
    techniques = [t for t in re.findall(r"\b[A-Z][A-Z0-9_]*(?:-[A-Z0-9_]+)*\b", phrase) if len(t) >= 3 and t not in ("ORA", "PL")]
    if techniques:
        return max(techniques, key=len)
    longs = [m for m in re.findall(r"\b[a-zà-ÿ]{8,}\b", phrase) if m.lower() not in _MOTS_VIDES]
    return max(longs, key=len) if longs else None


# --- Fiche ---------------------------------------------------------------------
def fiche(titre_document: str, passages: list[dict]) -> str:
    lignes = [f"# Fiche : {titre_document}", "", "## Définitions"]
    vus = set()
    for p in passages[:4]:
        # une définition contient en général « est » ou « sont »
        phrases = sorted(_phrases(p["CONTENU"]), key=lambda ph: (" est " not in ph and " sont " not in ph))
        for ph in phrases:
            terme = _terme_principal(ph)
            if terme and terme not in vus:
                vus.add(terme)
                lignes.append(f"- **{terme}** : {ph} [p. {p['NUM_PAGE']}]")
                break
    lignes += ["", "## Points clés"]
    for p in passages:
        phrases = _phrases(p["CONTENU"])
        if phrases:
            # la phrase la plus longue résume souvent le mieux le passage
            lignes.append(f"- {max(phrases[:4], key=len)} [p. {p['NUM_PAGE']}]")
    lignes += ["", "## Exemple"]
    code = next((m for p in passages for m in re.findall(r"```(\w*)\n(.*?)```", p["CONTENU"], re.S)), None)
    if code:
        page = next(p["NUM_PAGE"] for p in passages if "```" in p["CONTENU"])
        lignes += [f"```{code[0] or 'sql'}", code[1].strip(), "```", f"Exemple tiré du cours [p. {page}]"]
    else:
        exemple = next(((ph, p["NUM_PAGE"]) for p in passages for ph in _phrases(p["CONTENU"])
                        if "exemple" in ph.lower()), None)
        if exemple:
            lignes.append(f"{exemple[0]} [p. {exemple[1]}]")
        elif passages:
            lignes.append(f"{_phrases(passages[0]['CONTENU'])[0] if _phrases(passages[0]['CONTENU']) else passages[0]['CONTENU'][:200]} [p. {passages[0]['NUM_PAGE']}]")
    lignes += ["", "_Fiche produite en mode démo (IA factice) à partir des passages du cours._"]
    return "\n".join(lignes)


# --- QCM -----------------------------------------------------------------------
def qcm(titre_document: str, passages: list[dict], nb_questions: int, difficulte: str) -> dict:
    """Questions « à trou » : un terme technique est masqué dans une phrase
    du cours, les distracteurs sont d'autres termes du même document."""
    hasard = random.Random(len(passages) * 31 + nb_questions)
    candidats = []
    for p in passages:
        for ph in _phrases(p["CONTENU"]):
            terme = _terme_principal(ph)
            if terme and ph.count(terme) == 1:
                candidats.append((p, ph, terme))
    vocabulaire = sorted({t for _, _, t in candidats})
    questions = []
    deja = set()
    hasard.shuffle(candidats)
    for p, ph, terme in candidats:
        if len(questions) >= nb_questions:
            break
        # distracteurs de même nature : termes techniques entre eux, mots courants entre eux
        technique = terme.isupper()
        autres = [t for t in vocabulaire if t.lower() != terme.lower() and t.isupper() == technique]
        if terme in deja or len(autres) < 3:
            continue
        deja.add(terme)
        distracteurs = hasard.sample(autres, 3)
        index = hasard.randrange(4)
        choix = distracteurs[:index] + [terme] + distracteurs[index:]
        questions.append({
            "enonce": "Complète la phrase du cours : « " + ph.replace(terme, "_____", 1) + " »",
            "choix": choix,
            "index_correct": index,
            "explication": f"Le cours indique : « {ph} » [p. {p['NUM_PAGE']}]",
            "chunk_id": p["CHUNK_ID"],
        })
    return {"titre": f"QCM : {titre_document}"[:255], "questions": questions}


# --- Explication ---------------------------------------------------------------------
def explication(question: str, passages: list[dict]) -> str:
    mots_question = _mots(question)
    scores = []
    for p in passages:
        for ph in _phrases(p["CONTENU"]):
            commun = len(mots_question & _mots(ph))
            if commun:
                scores.append((commun, p.get("SIMILARITE") or 0, ph, p["NUM_PAGE"]))
    meilleure_similarite = max((p.get("SIMILARITE") or 0 for p in passages), default=0)
    if not scores or meilleure_similarite < 0.35:
        return ("Les passages du cours ne permettent pas de répondre à cette question.\n\n"
                "_Réponse produite en mode démo (IA factice)._")
    scores.sort(key=lambda s: (-s[0], -s[1]))
    etapes = []
    for _, _, ph, page in scores[:4]:
        if ph not in [e[0] for e in etapes]:
            etapes.append((ph, page))
    lignes = [f"{i}. {ph} [p. {page}]" for i, (ph, page) in enumerate(etapes, start=1)]
    lignes.append("")
    lignes.append(f"En résumé : {etapes[0][0]} [p. {etapes[0][1]}]")
    lignes.append("")
    lignes.append("_Réponse produite en mode démo (IA factice) à partir des passages les plus proches._")
    return "\n".join(lignes)
