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
_MOTS_PIEGE = ("attention", "ne pas", "n'est pas", "jamais", "erreur", "éviter", "interdit",
               "sauf", "seulement", "uniquement", "obligatoire")


def _titre_passage(contenu: str) -> str | None:
    """Premier titre Markdown du passage (« # Les index B-tree »)."""
    trouve = re.search(r"^#+\s+(.+)$", contenu, re.M)
    return trouve.group(1).strip()[:120] if trouve else None


def _court(phrase: str, n: int = 160) -> str:
    return phrase if len(phrase) <= n else phrase[: n - 1].rsplit(" ", 1)[0] + "…"


def fiche(titre_document: str, passages: list[dict]) -> dict:
    """Fiche structurée au format de FicheStructuree, construite avec les
    phrases des passages et leurs vraies pages."""
    phrases = [(ph, p["NUM_PAGE"]) for p in passages for ph in _phrases(p["CONTENU"])]
    if not phrases:   # passages trop courts : on garde le texte brut
        phrases = [(re.sub(r"\s+", " ", p["CONTENU"]).strip()[:300], p["NUM_PAGE"]) for p in passages]

    # notions : une phrase de définition (« est », « sont ») par terme
    notions, vus = [], set()
    for ph, page in sorted(phrases, key=lambda x: (" est " not in x[0] and " sont " not in x[0])):
        terme = _terme_principal(ph)
        if terme and terme.lower() not in vus:
            vus.add(terme.lower())
            notions.append({"terme": terme, "definition": ph, "page": page})
        if len(notions) == 6:
            break
    if not notions:
        notions = [{"terme": titre_document[:60], "definition": phrases[0][0], "page": phrases[0][1]}]

    # sections : une par titre de passage (ou par page), 3 points au plus
    sections: dict[str, list[dict]] = {}
    for p in passages:
        titre = _titre_passage(p["CONTENU"]) or f"Page {p['NUM_PAGE']}"
        points = sections.setdefault(titre, [])
        for ph in _phrases(p["CONTENU"])[:3]:
            if len(points) < 4 and all(ph != x["texte"] for x in points):
                points.append({"texte": ph, "page": p["NUM_PAGE"]})
    sections_liste = [{"titre": t, "points": pts} for t, pts in sections.items() if pts][:5]
    if not sections_liste:
        sections_liste = [{"titre": "Points clés", "points": [{"texte": ph, "page": pg} for ph, pg in phrases[:4]]}]

    pieges = [{"texte": ph, "page": pg} for ph, pg in phrases
              if any(m in ph.lower() for m in _MOTS_PIEGE)][:3]

    exemple = None
    for p in passages:
        code = re.search(r"```(\w*)\n(.*?)```", p["CONTENU"], re.S)
        if code:
            exemple = {"titre": _titre_passage(p["CONTENU"]) or "Exemple du cours",
                       "langage": code.group(1) or "sql", "code": code.group(2).strip(),
                       "explication": "Exemple recopié du cours.", "page": p["NUM_PAGE"]}
            break

    comparaison = None
    if len(notions) >= 3:
        comparaison = {"titre": "Vue d'ensemble des notions", "colonnes": ["Notion", "Idée clé", "Page"],
                       "lignes": [[n["terme"], _court(n["definition"], 90), str(n["page"])] for n in notions[:5]]}

    resume = " ".join(ph for ph, _ in sorted(phrases[:6], key=lambda x: -len(x[0]))[:3])
    return {
        "titre": f"Fiche : {titre_document}"[:255],
        "sous_titre": "Fiche produite en mode démo (IA factice) à partir des passages du cours",
        "resume": resume if len(resume) >= 20 else (resume + " " + titre_document).strip().ljust(20, "."),
        "objectifs": [f"Définir {n['terme']}" for n in notions[:3]] + ["Citer les points clés du cours"],
        "notions": notions,
        "sections": sections_liste,
        "comparaison": comparaison,
        "exemple": exemple,
        "pieges": pieges,
        "a_retenir": [_court(ph, 140) for ph, _ in sorted(phrases, key=lambda x: len(x[0]))[:4]],
        "mini_quiz": [{"question": f"Que désigne « {n['terme']} » ?", "reponse": _court(n["definition"], 200),
                       "page": n["page"]} for n in notions[:4]],
    }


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
