"""Export PDF d'une fiche structurée.

La fiche est mise en page en HTML + CSS (template Jinja2 fiche.html),
puis Chromium (Playwright) l'imprime en PDF A4. Choix : le même moteur de
rendu que le navigateur, donc la même typographie que l'application, des
tableaux et encadrés en CSS, et la pagination, les numéros de page et le
pied de page gérés par Chromium. Les polices Inter, Plus Jakarta Sans et
JetBrains Mono (licence OFL, dossier polices/) sont intégrées au HTML en
base64 : le PDF ne dépend d'aucune police installée sur la machine.
"""
from __future__ import annotations

import base64
import io
import logging
import re
import unicodedata
from datetime import datetime
from functools import lru_cache
from pathlib import Path

from jinja2 import Environment, FileSystemLoader, select_autoescape

from ..schemas import FicheStructuree

log = logging.getLogger("revisia.pdf")

DOSSIER = Path(__file__).resolve().parent
# (famille CSS, graisse) -> fichier. Instances statiques des polices
# variables, réduites aux caractères latins : Chromium les intègre au PDF
# comme de vraies polices TrueType (une police variable serait convertie
# en glyphes Type 3).
POLICES = [
    ("Inter", 400), ("Inter", 500), ("Inter", 600), ("Inter", 700), ("Inter", 800),
    ("Plus Jakarta Sans", 700), ("Plus Jakarta Sans", 800),
    ("JetBrains Mono", 400),
]
MOIS = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août",
        "septembre", "octobre", "novembre", "décembre"]


@lru_cache
def _css_polices() -> str:
    """@font-face en data URI, calculé une seule fois par processus."""
    regles = []
    for famille, graisse in POLICES:
        fichier = DOSSIER / "polices" / f"{famille.replace(' ', '')}-{graisse}.ttf"
        donnees = base64.b64encode(fichier.read_bytes()).decode("ascii")
        regles.append(f"@font-face {{ font-family: '{famille}'; font-weight: {graisse}; "
                      f"src: url(data:font/ttf;base64,{donnees}) format('truetype'); }}")
    return "\n".join(regles)


@lru_cache
def _environnement() -> Environment:
    return Environment(loader=FileSystemLoader(DOSSIER), autoescape=select_autoescape(["html"]),
                       trim_blocks=True, lstrip_blocks=True)


def date_longue(d: datetime) -> str:
    return f"{d.day} {MOIS[d.month - 1]} {d.year}"


def temps_lecture(fiche: FicheStructuree) -> int:
    """Minutes de lecture estimées, à 200 mots par minute (même calcul que Flutter)."""
    textes = [fiche.resume, *fiche.objectifs, *fiche.a_retenir]
    textes += [f"{n.terme} {n.definition}" for n in fiche.notions]
    textes += [p.texte for s in fiche.sections for p in s.points]
    textes += [p.texte for p in fiche.pieges]
    textes += [f"{q.question} {q.reponse}" for q in fiche.mini_quiz]
    if fiche.exemple:
        textes += [fiche.exemple.code, fiche.exemple.explication]
    if fiche.comparaison:
        textes += [" ".join(l) for l in fiche.comparaison.lignes]
    mots = sum(len(t.split()) for t in textes)
    return max(1, round(mots / 200))


def nom_fichier(titre: str) -> str:
    """Fiche_<titre>.pdf, sans accents ni caractères interdits dans un nom de fichier."""
    titre = re.sub(r"^\s*fiche\s*[:\-–]\s*", "", titre, flags=re.I)
    ascii_ = unicodedata.normalize("NFKD", titre).encode("ascii", "ignore").decode()
    mots = re.findall(r"[A-Za-z0-9]+", ascii_)
    return "Fiche_" + ("_".join(mots)[:80] or "revision") + ".pdf"


def html_fiche(fiche: FicheStructuree, notions: list[dict], matiere: str, document: str,
               date_generation: datetime) -> str:
    """HTML complet de la fiche (utile aussi pour déboguer la mise en page)."""
    return _environnement().get_template("fiche.html").render(
        f=fiche, notions=notions, matiere=matiere, document=document,
        date=date_longue(date_generation), minutes=temps_lecture(fiche),
        css_polices=_css_polices())


def prechauffer() -> None:
    """Lance puis ferme Chromium une fois. Le premier lancement lit tout le
    navigateur sur le disque (15 s ou plus sur un petit PC) : autant le faire
    au démarrage du conteneur que pendant le premier téléchargement."""
    from playwright.sync_api import sync_playwright

    try:
        with sync_playwright() as p:
            navigateur = p.chromium.launch()
            page = navigateur.new_page()
            page.set_content("<p>RevisIA</p>")
            page.pdf()
            navigateur.close()
    except Exception as exc:   # simple optimisation : jamais bloquante
        log.warning("Préchauffage de Chromium impossible : %s", exc)


def pdf_fiche(fiche: FicheStructuree, notions: list[dict], matiere: str, document: str,
              date_generation: datetime) -> bytes:
    from playwright.sync_api import sync_playwright   # import tardif : démarrage de l'API plus rapide

    html = html_fiche(fiche, notions, matiere, document, date_generation)
    pied = ("<div style=\"width:100%;padding:0 16mm;font-family:Helvetica,Arial,sans-serif;"
            "font-size:8px;color:#64748B;display:flex;justify-content:space-between\">"
            f"<span>RevisIA – fiche générée le {date_longue(date_generation)}</span>"
            "<span>Page <span class=\"pageNumber\"></span> / <span class=\"totalPages\"></span></span></div>")
    # API synchrone : la route FastAPI est une fonction def, exécutée dans
    # un thread du pool, hors de la boucle asyncio
    with sync_playwright() as p:
        navigateur = p.chromium.launch()
        try:
            page = navigateur.new_page()
            page.set_content(html, wait_until="load")
            page.evaluate("document.fonts.ready")
            options = dict(format="A4", print_background=True, prefer_css_page_size=True)
            # Chromium imprime le pied de page sur toutes les pages : la page
            # de garde est donc imprimée seule sans pied de page, le reste
            # avec, puis les deux PDF sont réunis. La numérotation reste
            # celle du document complet (« Page 2 / 5 »).
            garde = page.pdf(**options, page_ranges="1")
            suite = page.pdf(**options, page_ranges="2-", display_header_footer=True,
                             header_template="<div></div>", footer_template=pied)
        finally:
            navigateur.close()
    return _assembler(garde, suite)


def _assembler(*pdfs: bytes) -> bytes:
    from pypdf import PdfReader, PdfWriter

    sortie = PdfWriter()
    for contenu in pdfs:
        for page in PdfReader(io.BytesIO(contenu)).pages:
            sortie.add_page(page)
    sortie.add_metadata({"/Producer": "RevisIA"})
    tampon = io.BytesIO()
    sortie.write(tampon)
    return tampon.getvalue()
