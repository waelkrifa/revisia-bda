"""Génère le rapport du projet : docs/rapport_revisia.docx puis docs/rapport_revisia.pdf.

    backend\\.venv\\Scripts\\pip install python-docx docx2pdf     (outils du rapport, hors requirements)
    backend\\.venv\\Scripts\\python scripts\\generer_rapport.py

Le .docx est écrit avec python-docx. L'export PDF passe par Microsoft Word
(automatisation COM, comme docx2pdf) : Word met d'abord à jour la table
des matières, puis enregistre le .docx et exporte le PDF. Sans Word, seul
le .docx est produit (table des matières à mettre à jour à l'ouverture).

La page de garde et la mise en page suivent le modèle de mémoire de
l'ISIMM ; les images viennent de docs/garde/ (scripts/extraire_garde.py).
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

from docx import Document
from docx.enum.section import WD_SECTION
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_BREAK
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor

RACINE = Path(__file__).resolve().parents[1]
DOCS = RACINE / "docs"
CAPTURES = DOCS / "captures"
GARDE = DOCS / "garde"
SORTIE_DOCX = DOCS / "rapport_revisia.docx"
SORTIE_PDF = DOCS / "rapport_revisia.pdf"

NOIR = RGBColor(0, 0, 0)
POLICE = "Times New Roman"


# --------------------------------------------------------------------------
# Outils de mise en forme
# --------------------------------------------------------------------------
def ombrer(element, couleur: str) -> None:
    """Fond coloré d'un paragraphe ou d'une cellule (w:shd, motif clear)."""
    pr = element.get_or_add_pPr() if hasattr(element, "get_or_add_pPr") else element.get_or_add_tcPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:val"), "clear")
    shd.set(qn("w:color"), "auto")
    shd.set(qn("w:fill"), couleur)
    pr.append(shd)


def champ(paragraphe, instruction: str, texte_provisoire: str = "") -> None:
    """Insère un champ Word (PAGE, TOC...) dans un paragraphe."""
    run = paragraphe.add_run()
    debut = OxmlElement("w:fldChar")
    debut.set(qn("w:fldCharType"), "begin")
    instr = OxmlElement("w:instrText")
    instr.set(qn("xml:space"), "preserve")
    instr.text = instruction
    separe = OxmlElement("w:fldChar")
    separe.set(qn("w:fldCharType"), "separate")
    fin = OxmlElement("w:fldChar")
    fin.set(qn("w:fldCharType"), "end")
    run._r.append(debut)
    run._r.append(instr)
    run._r.append(separe)
    t = OxmlElement("w:t")
    t.text = texte_provisoire
    run._r.append(t)
    run._r.append(fin)


def filet(paragraphe, cote: str) -> None:
    """Trait horizontal sous (bottom) ou sur (top) un paragraphe."""
    bords = OxmlElement("w:pBdr")
    b = OxmlElement(f"w:{cote}")
    for cle, valeur in (("val", "single"), ("sz", "6"), ("space", "4"), ("color", "000000")):
        b.set(qn(f"w:{cle}"), valeur)
    bords.append(b)
    paragraphe._p.get_or_add_pPr().append(bords)


class Rapport:
    def __init__(self) -> None:
        self.doc = Document()
        self._styles()
        self.n_figure = 0
        self.n_tableau = 0

    # -- styles ---------------------------------------------------------
    def _styles(self) -> None:
        s = self.doc.styles
        normal = s["Normal"]
        normal.font.name = POLICE
        normal.font.size = Pt(11)
        normal.font.color.rgb = NOIR
        normal.element.rPr.rFonts.set(qn("w:eastAsia"), POLICE)
        pf = normal.paragraph_format
        pf.space_after = Pt(4)
        pf.line_spacing = 1.08
        for niveau, taille, avant in ((1, 18, 14), (2, 13, 8), (3, 12, 8)):
            h = s[f"Heading {niveau}"]
            h.font.name = POLICE
            # le thème Word imposerait sa police aux titres : on retire ces attributs
            polices = h.element.rPr.rFonts
            for attr in ("w:asciiTheme", "w:hAnsiTheme", "w:eastAsiaTheme", "w:cstheme"):
                if polices.get(qn(attr)) is not None:
                    del polices.attrib[qn(attr)]
            h.font.size = Pt(taille)
            h.font.bold = True
            h.font.color.rgb = NOIR
            h.paragraph_format.space_before = Pt(avant)
            h.paragraph_format.space_after = Pt(4)
            h.paragraph_format.keep_with_next = True
            if niveau == 1:   # titres de chapitre centrés, comme dans le modèle
                h.paragraph_format.alignment = WD_ALIGN_PARAGRAPH.CENTER
                h.paragraph_format.space_after = Pt(8)
        section = self.doc.sections[0]
        section.page_height, section.page_width = Cm(29.7), Cm(21.0)
        for cote in ("left_margin", "right_margin"):
            setattr(section, cote, Cm(2.5))
        section.top_margin = section.bottom_margin = Cm(2.3)
        section.header_distance = section.footer_distance = Cm(1.2)

    # -- blocs de texte -------------------------------------------------
    def titre(self, texte: str, niveau: int = 1) -> None:
        self.doc.add_heading(texte, level=niveau)

    def para(self, texte: str, italique: bool = False) -> None:
        """Paragraphe ; **gras** et `code` sont reconnus."""
        p = self.doc.add_paragraph()
        p.paragraph_format.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
        p.paragraph_format.first_line_indent = Cm(0.9)
        self._riche(p, texte, italique)

    def _riche(self, p, texte: str, italique: bool = False) -> None:
        for morceau in re.split(r"(\*\*.+?\*\*|`[^`]+`)", texte):
            if not morceau:
                continue
            if morceau.startswith("**"):
                # gras, avec éventuellement du `code` à l'intérieur
                for sous in re.split(r"(`[^`]+`)", morceau[2:-2]):
                    if not sous:
                        continue
                    r = p.add_run(sous.strip("`"))
                    r.bold = True
                    r.italic = italique
                    if sous.startswith("`"):
                        r.font.name = "Consolas"
                        r.font.size = Pt(9.5)
                continue
            elif morceau.startswith("`"):
                r = p.add_run(morceau[1:-1])
                r.font.name = "Consolas"
                r.font.size = Pt(9.5)
            else:
                r = p.add_run(morceau)
            r.italic = italique

    def puces(self, elements: list[str]) -> None:
        for e in elements:
            p = self.doc.add_paragraph(style="List Bullet")
            p.paragraph_format.space_after = Pt(2)
            self._riche(p, e)

    def code(self, lignes: str, legende: str | None = None) -> None:
        """Extrait de code (15 lignes au plus), police monospace sur fond gris."""
        lignes_ = lignes.strip("\n").splitlines()
        assert len(lignes_) <= 15, f"extrait trop long ({len(lignes_)} lignes)"
        for i, l in enumerate(lignes_):
            p = self.doc.add_paragraph()
            pf = p.paragraph_format
            pf.space_after = Pt(0)
            pf.space_before = Pt(4) if i == 0 else Pt(0)
            pf.line_spacing = 1.0
            pf.left_indent = Cm(0.2)
            pf.keep_with_next = i < len(lignes_) - 1
            ombrer(p._p, "F1F5F9")
            r = p.add_run(l if l else " ")
            r.font.name = "Consolas"
            r.font.size = Pt(8.5)
        if legende:
            self.legende(legende, "Extrait")
        else:
            self.doc.add_paragraph().paragraph_format.space_after = Pt(2)

    def terminal(self, texte: str) -> None:
        """Sortie réelle de SQL*Plus, fond sombre."""
        for i, l in enumerate(texte.strip("\n").splitlines()):
            p = self.doc.add_paragraph()
            pf = p.paragraph_format
            pf.space_after = Pt(0)
            pf.line_spacing = 1.0
            pf.keep_with_next = True
            ombrer(p._p, "0F172A")
            r = p.add_run(l if l else " ")
            r.font.name = "Consolas"
            r.font.size = Pt(8)
            if "ORA-04091" in l or "ÉCHEC" in l:
                r.font.color.rgb = RGBColor(0xF8, 0x71, 0x71)
            elif l.startswith("OK") or "réussit" in l:
                r.font.color.rgb = RGBColor(0x4A, 0xDE, 0x80)
            elif l.startswith("---"):
                r.font.color.rgb = RGBColor(0xA5, 0xB4, 0xFC)
            else:
                r.font.color.rgb = RGBColor(0xE2, 0xE8, 0xF0)
        self.doc.add_paragraph().paragraph_format.space_after = Pt(2)

    def legende(self, texte: str, prefixe: str = "Figure") -> None:
        p = self.doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p.paragraph_format.space_after = Pt(8)
        if prefixe == "Figure":
            self.n_figure += 1
            self._etiquette(p, f"Figure {self.n_figure}", 10)
        elif prefixe == "Tableau":
            self.n_tableau += 1
            self._etiquette(p, f"Tableau {self.n_tableau}", 10)
        p.add_run(texte).font.size = Pt(10)

    @staticmethod
    def _etiquette(p, texte: str, taille: float) -> None:
        """« Figure 3 – » en petites capitales."""
        r = p.add_run(texte)
        r.font.small_caps = True
        r.font.size = Pt(taille)
        p.add_run(" – ").font.size = Pt(taille)

    def image(self, fichier: str, largeur_cm: float, legende: str) -> None:
        p = self.doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p.paragraph_format.keep_with_next = True
        p.add_run().add_picture(str(CAPTURES / fichier), width=Cm(largeur_cm))
        self.legende(legende)

    def images_cote_a_cote(self, paires: list[tuple[str, str]], largeur_cm: float = 7.9) -> None:
        """Captures deux par deux dans un tableau sans bordure, avec légende."""
        t = self.doc.add_table(rows=0, cols=2)
        t.alignment = WD_TABLE_ALIGNMENT.CENTER
        for i in range(0, len(paires), 2):
            ligne = t.add_row().cells
            for j, (fichier, leg) in enumerate(paires[i:i + 2]):
                c = ligne[j]
                p = c.paragraphs[0]
                p.alignment = WD_ALIGN_PARAGRAPH.CENTER
                p.add_run().add_picture(str(CAPTURES / fichier), width=Cm(largeur_cm))
                self.n_figure += 1
                q = c.add_paragraph()
                q.alignment = WD_ALIGN_PARAGRAPH.CENTER
                q.paragraph_format.space_after = Pt(6)
                self._etiquette(q, f"Figure {self.n_figure}", 9)
                q.add_run(leg).font.size = Pt(9)
        self.doc.add_paragraph().paragraph_format.space_after = Pt(0)

    def tableau(self, entetes: list[str], lignes: list[list[str]], largeurs_cm: list[float],
                legende: str) -> None:
        t = self.doc.add_table(rows=1, cols=len(entetes))
        t.style = "Table Grid"
        t.alignment = WD_TABLE_ALIGNMENT.CENTER
        for i, (cellule, texte) in enumerate(zip(t.rows[0].cells, entetes)):
            cellule.width = Cm(largeurs_cm[i])
            ombrer(cellule._tc, "E3E3E3")
            p = cellule.paragraphs[0]
            r = p.add_run(texte)
            r.bold = True
            r.font.size = Pt(9.5)
        for ligne in lignes:
            cells = t.add_row().cells
            for i, texte in enumerate(ligne):
                cells[i].width = Cm(largeurs_cm[i])
                p = cells[i].paragraphs[0]
                p.paragraph_format.space_after = Pt(0)
                self._riche(p, texte)
                for r in p.runs:
                    r.font.size = Pt(9.5) if r.font.name != "Consolas" else Pt(8.5)
        # bordures claires
        for bord in t._tbl.tblPr.iter(qn("w:tblBorders")):
            t._tbl.tblPr.remove(bord)
        bords = OxmlElement("w:tblBorders")
        for cote in ("top", "left", "bottom", "right", "insideH", "insideV"):
            b = OxmlElement(f"w:{cote}")
            b.set(qn("w:val"), "single")
            b.set(qn("w:sz"), "4")
            b.set(qn("w:color"), "555555")
            bords.append(b)
        t._tbl.tblPr.append(bords)
        self.legende(legende, "Tableau")

    def saut_de_page(self) -> None:
        self.doc.add_paragraph().add_run().add_break(WD_BREAK.PAGE)


# --------------------------------------------------------------------------
# Contenu
# --------------------------------------------------------------------------
def _ancrer(paragraphe, fichier: str, x: float, y: float, largeur: float, hauteur: float,
            derriere: bool = False) -> None:
    """Image à une position absolue de la page (points), éventuellement derrière le texte."""
    forme = paragraphe.add_run().add_picture(str(GARDE / fichier), width=Pt(largeur), height=Pt(hauteur))
    enligne = forme._inline
    ancre = OxmlElement("wp:anchor")
    for cle, valeur in (("distT", 0), ("distB", 0), ("distL", 0), ("distR", 0), ("simplePos", 0),
                        ("relativeHeight", 0 if derriere else 10), ("behindDoc", int(derriere)),
                        ("locked", 0), ("layoutInCell", 1), ("allowOverlap", 1)):
        ancre.set(cle, str(valeur))
    simple = OxmlElement("wp:simplePos")
    simple.set("x", "0")
    simple.set("y", "0")
    ancre.append(simple)
    for axe, valeur in (("H", x), ("V", y)):
        pos = OxmlElement(f"wp:position{axe}")
        pos.set("relativeFrom", "page")
        decalage = OxmlElement("wp:posOffset")
        decalage.text = str(int(Pt(valeur)))
        pos.append(decalage)
        ancre.append(pos)
    enfants = list(enligne)
    ancre.append(enfants[0])                      # wp:extent
    ancre.append(OxmlElement("wp:wrapNone"))
    for e in enfants[1:]:                         # docPr, cNvGraphicFramePr, graphic
        ancre.append(e)
    enligne.getparent().replace(enligne, ancre)


def _cadre(d, x: float, y: float, largeur: float, hauteur: float):
    """Paragraphe dans un cadre à une position absolue de la page (points)."""
    p = d.add_paragraph()
    pf = p.paragraph_format
    pf.space_before = pf.space_after = Pt(0)
    pf.line_spacing = Pt(hauteur)                 # interligne exact
    cadre = OxmlElement("w:framePr")
    for cle, valeur in (("w", largeur * 20), ("h", hauteur * 20), ("hRule", "exact"), ("wrap", "around"),
                        ("vAnchor", "page"), ("hAnchor", "page"), ("x", x * 20), ("y", y * 20)):
        cadre.set(qn(f"w:{cle}"), valeur if isinstance(valeur, str) else str(round(valeur)))
    p._p.get_or_add_pPr().insert(0, cadre)
    return p


def page_de_titre(r: Rapport) -> None:
    """Même disposition que la page 1 du modèle (positions relevées en points)."""
    d = r.doc
    fond = d.add_paragraph()
    _ancrer(fond, "vagues.png", 0, 333, 596, 171, derriere=True)
    _ancrer(fond, "isimm.png", 53, 69, 68, 70)
    _ancrer(fond, "universite_monastir.png", 467, 71, 56, 65)
    _ancrer(fond, "revisia.png", 263, 587, 72, 71)

    def ligne(texte: str, y: float, taille: float, police: str = POLICE, gras: bool = True,
              italique: bool = False, x: float = 40, largeur: float = 515,
              alignement=WD_ALIGN_PARAGRAPH.CENTER) -> None:
        p = _cadre(d, x, y, largeur, taille * 1.25)
        p.alignment = alignement
        t = p.add_run(texte)
        t.font.name = police
        t.font.size = Pt(taille)
        t.bold, t.italic = gras, italique

    gauche = WD_ALIGN_PARAGRAPH.LEFT
    ligne("République Tunisienne", 53.7, 10, italique=True, x=50, largeur=130, alignement=gauche)
    for i, texte in enumerate(("*****", "Ministère de l’Enseignement Supérieur et de la Recherche Scientifique",
                               "*****", "Université de Monastir",
                               "*****", "Institut Supérieur d’Informatique et de Mathématiques de Monastir",
                               "*****", "Département Informatique")):
        ligne(texte, 65.2 + 11.42 * i, 10, italique=True, x=130, largeur=335)
    ligne("Version : 2.0", 166.7, 12, x=405, largeur=125, alignement=gauche)

    ligne("Rapport de Projet", 197.7, 36, "Cambria")
    ligne("Universitaire", 241.1, 36, "Cambria")
    ligne("Présenté dans le cadre du", 305.8, 12, "Arial", italique=True)
    ligne("Master Professionnel", 337.5, 16, "Arial Black", gras=False)
    ligne("Génie Logiciel", 358, 16, "Arial Black", gras=False)
    ligne("Matière :", 387.9, 12, "Arial", italique=True)
    ligne("Bases de données avancées", 411, 16, "Arial Black", gras=False)
    ligne("par", 450.8, 12, "Arial", italique=True)
    ligne("Wael Krifa", 478.1, 14, italique=True)

    for y in (514, 664.8):   # double trait, épais puis fin
        p = _cadre(d, 202.6, y, 190, 8)
        bords = OxmlElement("w:pBdr")
        b = OxmlElement("w:top")
        for cle, valeur in (("val", "thinThickSmallGap"), ("sz", "24"), ("space", "0"), ("color", "000000")):
            b.set(qn(f"w:{cle}"), valeur)
        bords.append(b)
        p._p.get_or_add_pPr().append(bords)
    ligne("RevisIA : assistant de révision", 525.2, 20)
    ligne("intelligent sur Oracle Database 23ai", 548.1, 20)

    ligne("Technologies et code source du projet :", 709.8, 10, "Arial", italique=True)
    for i, (cle, valeur) in enumerate((("Base de données", "Oracle 23ai, PL/SQL"),
                                       ("Backend et IA", "FastAPI, fastembed, LLM"),
                                       ("Interface", "Flutter Web"),
                                       ("Dépôt GitHub", "waelkrifa/revisia-bda"))):
        ligne(cle, 729.1 + 15.5 * i, 12, x=68, largeur=250, alignement=gauche)
        ligne(valeur, 729.1 + 15.5 * i, 12, x=394, largeur=170, alignement=gauche)
    ligne("__________ Année Universitaire : 2026 / 2027 ___________", 813, 11, italique=True)


def table_des_matieres(r: Rapport) -> None:
    sec = r.doc.add_section(WD_SECTION.NEW_PAGE)
    # en-tête et pied à partir de cette section (la page de garde n'en a pas)
    sec.header.is_linked_to_previous = sec.footer.is_linked_to_previous = False
    sec.different_first_page_header_footer = True      # table des matières : numéro seul
    sec.first_page_footer.is_linked_to_previous = False
    # « Chapitre 3. Conception de la base » : STYLEREF reprend le titre courant
    p = sec.header.paragraphs[0]
    p.add_run("Chapitre ").font.size = Pt(11)
    champ(p, 'STYLEREF 1', "")
    filet(p, "bottom")
    for pied in (sec.footer, sec.first_page_footer):
        p = pied.paragraphs[0]
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        champ(p, "PAGE", "2")
        if pied is sec.footer:
            filet(p, "top")

    p = r.doc.add_paragraph()
    p.paragraph_format.space_before = Pt(24)
    p.paragraph_format.space_after = Pt(18)
    t = p.add_run("Table des matières")
    t.bold = True
    t.font.size = Pt(20)
    champ(r.doc.add_paragraph(), r'TOC \o "1-2" \h \z \u',
          "Table des matières : clic droit puis « Mettre à jour les champs ».")
    r.saut_de_page()


def contenu(r: Rapport) -> None:
    # ------------------------------------------------------------------ 1
    r.titre("1. Introduction et problématique")
    r.para("Réviser un cours demande trois efforts distincts :")
    r.puces([
        "en extraire l'essentiel (fiche de synthèse) ;",
        "vérifier sa compréhension (QCM) ;",
        "revenir sur les notions au bon moment pour ne pas les oublier.",
    ])
    r.para("Les outils d'IA générative savent produire des résumés ou des questions. Leurs réponses "
           "posent toutefois trois problèmes :")
    r.puces([
        "elles ne citent pas leur source ;",
        "elles peuvent inventer des faits absents du cours ;",
        "elles ne gardent aucune trace de la progression de l'étudiant.",
    ])
    r.para("**RevisIA** répond à ces trois problèmes. L'étudiant importe un cours (PDF, Markdown ou "
           "texte), puis l'application suit quatre étapes :")
    r.puces([
        "elle le découpe en passages et calcule pour chacun un vecteur sémantique (embedding) ;",
        "elle génère des fiches, des QCM et des explications pas à pas qui citent la page source "
        "sous la forme `[p. X]` ;",
        "elle enregistre chaque tentative de QCM et transforme les erreurs en cartes de révision ;",
        "elle planifie ces cartes avec l'algorithme de répétition espacée SM-2.",
    ])
    r.para("Le projet a été conçu pour la matière Bases de données avancées. Le choix structurant est "
           "donc de placer **toute la logique métier dans Oracle Database 23ai** :")
    r.puces([
        "packages PL/SQL, triggers (dont un trigger composé), vues et vue matérialisée ;",
        "recherche vectorielle native (type `VECTOR`), job planifié, rôles.",
    ])
    r.para("Le backend Python n'écrit jamais directement dans une table : il appelle les procédures des "
           "packages et lit des vues. Les règles sont ainsi garanties quelle que soit l'application "
           "cliente, y compris SQL Developer.")

    # ------------------------------------------------------------------ 2
    r.titre("2. Analyse des besoins")
    r.titre("2.1 Acteurs", 2)
    r.puces([
        "**Étudiant** : gère ses matières, importe ses cours, génère et consulte fiches, QCM et "
        "explications, passe des QCM et révise ses cartes du jour. Il ne voit que ses propres données.",
        "**Administrateur** : a les droits de l'étudiant et modifie en plus les paramètres de "
        "l'application (modèle d'IA, taille des passages, nombre de questions). Il peut aussi "
        "recalculer les statistiques globales.",
        "**Système** : le job Oracle recalcule chaque nuit la vue matérialisée des statistiques, et "
        "les triggers alimentent le journal d'audit.",
    ])
    r.titre("2.2 Cas d'utilisation", 2)
    r.tableau(
        ["Cas d'utilisation", "Acteur", "Objets Oracle sollicités"],
        [
            ["S'inscrire, se connecter", "Étudiant", "`pkg_compte.inscrire`, `trouver_par_email`"],
            ["Gérer ses matières", "Étudiant", "`pkg_compte`, `v_progression_matiere`"],
            ["Importer et indexer un cours", "Étudiant", "`pkg_document.ajouter_chunks` (FORALL), `marquer_indexe`"],
            ["Générer une fiche ou un QCM", "Étudiant",
             "`pkg_recherche.passages_representatifs`, `pkg_qcm`, triggers de statut"],
            ["Poser une question sur le cours", "Étudiant", "`pkg_recherche.rechercher_passages` (VECTOR_DISTANCE)"],
            ["Passer un QCM et voir la correction", "Étudiant",
             "`pkg_qcm`, trigger composé, `v_qcm_choix`, `v_correction`"],
            ["Réviser les cartes du jour", "Étudiant", "`pkg_revision.cartes_du_jour`, `maj_carte_sm2`"],
            ["Suivre sa progression", "Étudiant", "`v_tableau_bord`, `v_activite_7j`, `f_serie_revision`"],
            ["Modifier les paramètres", "Administrateur", "`pkg_admin.modifier_parametre`, `trg_parametre_maj`"],
            ["Consulter le schéma et le journal", "Étudiant, administrateur",
             "`pkg_admin` (USER_TABLES, USER_OBJECTS, JOURNAL_AUDIT)"],
        ],
        [5.2, 2.8, 8.4], "Cas d'utilisation et objets de la base qui les réalisent")
    r.para("Contraintes non fonctionnelles :")
    r.puces([
        "aucun secret dans le dépôt (fichier `.env`) ;",
        "un étudiant ne doit jamais lire les données d'un autre ;",
        "la bonne réponse d'un QCM ne doit pas être lisible pendant la tentative ;",
        "l'application doit fonctionner sans clé d'API d'IA (mode démo).",
    ])

    # ------------------------------------------------------------------ 3
    r.titre("3. Conception de la base")
    r.titre("3.1 Modèle conceptuel", 2)
    r.para("Le modèle compte **14 tables**, présentées ici par groupe. Le MCD complet (diagramme "
           "Mermaid, attributs et cardinalités) se trouve dans `docs/modele_donnees.md`.")
    r.puces([
        "**Utilisateurs et contenus :** UTILISATEUR possède des MATIERE, qui regroupent des DOCUMENT. "
        "Un document est découpé en CHUNK, des passages qui portent leur page et leur vecteur.",
        "**Productions :** un document produit des FICHE et des QCM. Un QCM contient des QUESTION, "
        "qui proposent chacune quatre CHOIX ; une question peut citer le passage qui la justifie.",
        "**Suivi de l'étudiant :** une TENTATIVE comporte des REPONSE. Les erreurs deviennent des "
        "CARTE_REVISION, et chaque révision est tracée dans HISTORIQUE_REVISION.",
        "**Tables techniques :** JOURNAL_AUDIT et PARAMETRE complètent le modèle.",
    ])
    r.titre("3.2 Modèle logique et contraintes", 2)
    r.para("Toutes les clés primaires sont des colonnes `IDENTITY`. Les règles du domaine sont "
           "portées par des contraintes déclaratives plutôt que par le code :")
    r.puces([
        "`CHECK` sur les statuts (EN_ATTENTE, INDEXE, ERREUR ; EN_COURS, TERMINEE), la difficulté, "
        "la qualité SM-2 (0 à 5) et la facilité (au moins 1,3) ;",
        "un `CHECK` avec `REGEXP_LIKE` impose un e-mail en minuscules ;",
        "`UNIQUE (TENTATIVE_ID, QUESTION_ID)` : une seule réponse par question ;",
        "`UNIQUE (UTILISATEUR_ID, QUESTION_ID)` : une seule carte par question et par étudiant ;",
        "`ON DELETE CASCADE` le long de la hiérarchie et `ON DELETE SET NULL` pour la source d'une "
        "question ;",
        "le vecteur est une colonne `VECTOR(384, FLOAT32)`, de la taille de sortie du modèle "
        "all-MiniLM-L6-v2.",
    ])
    r.titre("3.3 Normalisation", 2)
    r.para("Le schéma est en troisième forme normale. Trois points le montrent :")
    r.puces([
        "chaque attribut non clé dépend de toute la clé et de rien d'autre ;",
        "les valeurs dérivées (score d'une tentative, statut d'une matière, série de révision) ne "
        "sont pas stockées, sauf le score, entretenu par trigger ;",
        "la vue `v_progression_matiere` calcule à la demande le statut d'une matière (NOUVELLE, "
        "EN_COURS, A_REVOIR, ARCHIVEE).",
    ])
    r.para("Un cas mérite d'être signalé. REPONSE porte à la fois QUESTION_ID et CHOIX_ID, alors que "
           "le choix détermine déjà la question. Plutôt que d'accepter cette dépendance, la table "
           "référence CHOIX par une **clé étrangère composée** `(QUESTION_ID, CHOIX_ID)` : "
           "l'incohérence entre les deux colonnes devient impossible, et l'unicité par question "
           "reste vérifiable.")

    # ------------------------------------------------------------------ 4
    r.titre("4. Implémentation Oracle")
    r.para("L'installation complète tient en un script, `99_installer_tout.sql`, qui crée 14 tables, "
           "7 packages, 2 fonctions, 7 triggers, 14 vues, 1 vue matérialisée, 1 job et 2 rôles. Chaque "
           "script commence par `WHENEVER SQLERROR EXIT FAILURE` et se termine par ses propres tests "
           "(101 contrôles OK à l'installation).")
    r.titre("4.1 Packages", 2)
    r.para("Sept packages regroupent la logique. Chacun déclare ses codes d'erreur (ORA-20001 à "
           "ORA-20060) et ne fait jamais de COMMIT : c'est l'appelant qui valide la transaction.")
    r.puces([
        "**`pkg_document`** reçoit les passages d'un import en une fois, sous forme de tableaux "
        "associatifs liés directement depuis python-oracledb.",
        "**`pkg_qcm`** gère les QCM et les tentatives. `pkg_revision` implémente SM-2 et crée les "
        "cartes à partir des erreurs (curseur paramétré, `BULK COLLECT … LIMIT 100`, `MERGE`).",
        "**`pkg_recherche`** fait la recherche vectorielle. `pkg_compte` gère l'inscription et les "
        "matières, et `pkg_admin` l'écran d'administration.",
        "**`pkg_fiche`** enregistre les fiches structurées au format JSON (section 4.3).",
    ])
    r.code("""
FORALL i IN 1 .. p_contenus.COUNT SAVE EXCEPTIONS
    INSERT INTO CHUNK (DOCUMENT_ID, NUM_PAGE, ORDRE, CONTENU, EMBEDDING)
    VALUES (p_document_id, p_num_pages(i), v_ordres(i), p_contenus(i),
            TO_VECTOR(p_embeddings(i), 384, FLOAT32));
p_nb_ajoutes := SQL%ROWCOUNT;
EXCEPTION
    WHEN e_erreurs_forall THEN          -- ORA-24381
        FOR j IN 1 .. LEAST(SQL%BULK_EXCEPTIONS.COUNT, 5) LOOP
            v_detail := v_detail || CHR(10) || '  passage '
                || SQL%BULK_EXCEPTIONS(j).ERROR_INDEX || ' : '
                || SQLERRM(-SQL%BULK_EXCEPTIONS(j).ERROR_CODE);
        END LOOP;
        ROLLBACK TO sp_ajouter_chunks;  -- tout ou rien
        RAISE_APPLICATION_ERROR(c_err_passages_rejetes, ...);""",
           "pkg_document.ajouter_chunks : un seul aller-retour pour tous les passages, toutes les "
           "erreurs signalées")
    r.para("L'algorithme SM-2 est écrit une seule fois, dans une procédure privée. Deux appelants "
           "s'en servent :")
    r.puces([
        "`maj_carte_sm2`, qui met à jour la carte et écrit HISTORIQUE_REVISION ;",
        "`simuler_intervalle`, qui affiche sous chaque bouton l'intervalle obtenu, sans rien modifier.",
    ])
    r.code("""
IF p_qualite >= 3 THEN                              -- réponse réussie
    IF    p_repetitions = 0 THEN p_intervalle := 1;
    ELSIF p_repetitions = 1 THEN p_intervalle := 6;
    ELSE  p_intervalle := ROUND(p_intervalle * p_facilite);
    END IF;
    p_repetitions := p_repetitions + 1;
ELSE                                                -- échec : la série repart
    p_repetitions := 0;
    p_intervalle  := 1;
END IF;
-- EF' = EF + (0,1 - (5 - q) x (0,08 + (5 - q) x 0,02)), plancher 1,3
p_facilite := GREATEST(1.3, ROUND(p_facilite
              + (0.1 - (5 - p_qualite) * (0.08 + (5 - p_qualite) * 0.02)), 2));""",
           "Cœur de SM-2 dans pkg_revision.calculer_sm2 (forme condensée)")

    r.titre("4.2 Triggers, dont le trigger composé et la table mutante", 2)
    r.para("Sept triggers garantissent des règles que les contraintes ne peuvent pas exprimer :")
    r.puces([
        "`trg_reponse_correction` calcule `EST_JUSTE` à partir du choix ;",
        "`trg_doc_statut_qcm` et `trg_doc_statut_fiche` refusent une génération sur un document non "
        "indexé (ORA-20010) ;",
        "trois triggers d'audit écrivent dans JOURNAL_AUDIT, avec l'e-mail de l'utilisateur de "
        "l'application transmis par `CLIENT_IDENTIFIER` ;",
        "`trg_tentative_score` tient le score de la tentative à jour.",
    ])
    r.para("Ce dernier illustre le problème de la **table mutante**. Le score se calcule en lisant "
           "REPONSE, et un trigger de ligne sur REPONSE ne peut pas lire REPONSE pendant qu'elle est "
           "modifiée (ORA-04091). La solution est un **trigger composé**, en deux temps :")
    r.puces([
        "la section AFTER EACH ROW mémorise seulement l'identifiant de la tentative touchée ;",
        "la section AFTER STATEMENT, une fois l'instruction terminée, recalcule chaque score une "
        "seule fois.",
    ])
    r.code("""
CREATE OR REPLACE TRIGGER trg_tentative_score
FOR INSERT OR UPDATE OF CHOIX_ID, EST_JUSTE ON REPONSE
COMPOUND TRIGGER
    TYPE t_ensemble IS TABLE OF BOOLEAN INDEX BY PLS_INTEGER;
    v_tentatives t_ensemble;                  -- tentatives touchées
    AFTER EACH ROW IS
    BEGIN
        v_tentatives(:NEW.TENTATIVE_ID) := TRUE;   -- aucune lecture de REPONSE
    END AFTER EACH ROW;
    AFTER STATEMENT IS
        v_id PLS_INTEGER := v_tentatives.FIRST;
    BEGIN   -- REPONSE n'est plus mutante : recalcul de chaque score (UPDATE ... SUM(EST_JUSTE))
        WHILE v_id IS NOT NULL LOOP ... v_id := v_tentatives.NEXT(v_id); END LOOP;
    END AFTER STATEMENT;
END trg_tentative_score;""", "Le trigger composé trg_tentative_score (condensé)")
    r.para("Le script `tests/test_triggers.sql` le démontre en trois temps :")
    r.puces([
        "il remplace temporairement le trigger composé par un trigger de ligne simple qui lit REPONSE ;",
        "il exécute la même opération dans les deux cas : un INSERT d'une ligne, puis un "
        "INSERT … SELECT de quatre lignes ;",
        "il remet en place le trigger composé.",
    ])
    r.para("Voici la sortie réelle de SQL*Plus. Fait notable, sous Oracle 23ai l'erreur apparaît dès "
           "l'insertion d'une seule ligne.")
    r.terminal(DEMO_ORA_04091)
    r.legende("Sortie réelle de la démonstration ORA-04091 (tests/test_triggers.sql, partie 5)")

    r.titre("4.3 Vues et vue matérialisée", 2)
    r.para("Le backend se connecte avec un compte qui n'a **aucun droit sur les tables** : il lit "
           "14 vues. Certaines portent une règle de sécurité :")
    r.puces([
        "`v_qcm_choix` expose les choix d'une question **sans** la colonne `EST_CORRECT` ;",
        "`v_correction` ne renvoie une correction que pour une tentative TERMINEE ;",
        "`v_progression_matiere` regroupe ses agrégats dans des sous-requêtes nommées (WITH) et "
        "calcule le statut de chaque matière.",
    ])
    r.code("""
CREATE OR REPLACE VIEW v_qcm_choix AS
SELECT ch.ID AS CHOIX_ID, ch.QUESTION_ID, qu.QCM_ID, m.UTILISATEUR_ID,
       CHR(64 + ROW_NUMBER() OVER (PARTITION BY ch.QUESTION_ID ORDER BY ch.ID)) AS LETTRE,
       ch.LIBELLE                          -- pas de EST_CORRECT
  FROM CHOIX ch
  JOIN QUESTION qu ON qu.ID = ch.QUESTION_ID
  JOIN QCM q       ON q.ID = qu.QCM_ID
  JOIN DOCUMENT d  ON d.ID = q.DOCUMENT_ID
  JOIN MATIERE m   ON m.ID = d.MATIERE_ID;""", "Vue de lecture des choix : la bonne réponse ne peut pas fuiter")
    r.para("La vue matérialisée `mv_stats_globales` (`REFRESH COMPLETE ON DEMAND`) précalcule les "
           "statistiques de l'écran d'administration. Sa première version utilisait des sous-requêtes "
           "scalaires, interdites dans une vue matérialisée (ORA-22818) ; elle a été réécrite comme "
           "un produit cartésien d'agrégats.")

    r.para("Les fiches structurées utilisent le **type JSON natif d'Oracle 23ai** : la colonne "
           "`FICHE.CONTENU_JSON` est validée par un schéma JSON (`CHECK (CONTENU_JSON IS JSON VALIDATE "
           "'…')`, qui impose par exemple une page entière ≥ 1 sur chaque notion et 5 phrases « à "
           "retenir » au plus), et la vue `v_fiche_notions` en extrait les notions avec **`JSON_TABLE`** "
           "pour que l'export PDF les lise comme des lignes relationnelles.")
    r.code("""
CREATE OR REPLACE VIEW v_fiche_notions AS
SELECT f.ID AS FICHE_ID, m.UTILISATEUR_ID, n.RANG, n.TERME, n.DEFINITION, n.NUM_PAGE
  FROM FICHE f
  JOIN DOCUMENT d ON d.ID = f.DOCUMENT_ID
  JOIN MATIERE m  ON m.ID = d.MATIERE_ID
 CROSS JOIN JSON_TABLE(f.CONTENU_JSON, '$.notions[*]'
        COLUMNS (RANG       FOR ORDINALITY,
                 TERME      VARCHAR2(200 CHAR)  PATH '$.terme',
                 DEFINITION VARCHAR2(4000 CHAR) PATH '$.definition',
                 NUM_PAGE   NUMBER              PATH '$.page')) n;""",
           "11_fiche_json.sql : les notions du document JSON deviennent des lignes")

    r.titre("4.4 Recherche vectorielle", 2)
    r.para("Chaque passage porte un vecteur de 384 dimensions, calculé localement par le modèle "
           "all-MiniLM-L6-v2. Pour expliquer une notion, la question est vectorisée, puis "
           "`pkg_recherche.rechercher_passages` trie les passages par `VECTOR_DISTANCE(…, COSINE)`.")
    r.para("Deux modes coexistent, et le package choisit selon le volume indexé :")
    r.puces([
        "**exact** (`FETCH EXACT FIRST k ROWS ONLY`) sous 10 000 vecteurs ;",
        "**approché** (`FETCH APPROX`, index IVF `idx_chunk_vec`) au-delà.",
    ])
    r.para("La requête est construite en SQL dynamique avec des variables liées. Pour les fiches, "
           "`passages_representatifs` découpe le document en segments (`NTILE`) et garde dans chacun "
           "le passage le plus proche du vecteur moyen (`AVG` sur le type `VECTOR`).")
    r.code("""
v_sql := v_sql
 || ' ORDER BY VECTOR_DISTANCE(c.EMBEDDING, :v3, COSINE) '
 || CASE WHEN v_mode = 'APPROCHEE'
         THEN ' FETCH APPROX FIRST :k ROWS ONLY'     -- index IVF
         ELSE ' FETCH EXACT FIRST :k ROWS ONLY' END; -- parcours complet garanti
OPEN v_curseur FOR v_sql USING p_embedding, p_embedding, p_document_id, p_embedding, p_k;""",
           "Choix du mode de recherche dans pkg_recherche")
    r.para("Les mesures de performance ont révélé un point important. Sous Oracle 23.26, un "
           "`FETCH FIRST` sans mot-clé passe déjà par l'index IVF dès qu'il existe (vu dans "
           "EXPLAIN PLAN) : la recherche « exacte » était en réalité approchée. Seul "
           "`FETCH EXACT` garantit le parcours complet, et le package a été corrigé en conséquence.")

    r.titre("4.5 Job, rôles et sécurité", 2)
    r.para("Le job `JOB_CARTES_DU_JOUR` (`DBMS_SCHEDULER`) recalcule la vue matérialisée chaque "
           "nuit à 2 h, heure de Tunis. Le conteneur étant en UTC, la date de départ est exprimée "
           "avec un fuseau.")
    r.para("Le modèle de sécurité repose sur deux rôles et un compte applicatif :")
    r.puces([
        "`role_etudiant` donne l'exécution des packages et la lecture des vues ;",
        "`role_admin` y ajoute la lecture des tables ;",
        "le backend se connecte avec `REVISIA_APP`, qui n'a que `role_etudiant`.",
    ])
    r.para("Les packages s'exécutent avec les droits de leur propriétaire : ils peuvent écrire, "
           "mais seulement selon leurs règles. Le mot de passe de REVISIA_APP vient du fichier "
           "`.env`. Il est passé en argument au script, avec l'écho désactivé, et n'est écrit dans "
           "aucun fichier versionné. Le contrôle du rôle administrateur est fait dans "
           "`pkg_admin.modifier_parametre` lui-même, pas seulement par l'API.")

    # ------------------------------------------------------------------ 5
    r.titre("5. Intégration : backend, IA et Flutter")
    r.para("L'application se répartit en trois couches :")
    r.puces([
        "**Backend :** FastAPI en Python 3.11, avec un pool de connexions python-oracledb en mode "
        "thin. Chaque connexion passe en `CURRENT_SCHEMA = REVISIA` et transmet l'e-mail de "
        "l'utilisateur dans `client_identifier`, que les triggers d'audit récupèrent.",
        "**Traduction des erreurs :** les erreurs ORA-200xx des packages deviennent des réponses "
        "HTTP 400 avec le message métier. Une ressource d'un autre étudiant renvoie 404.",
        "**Interface :** Flutter Web (Riverpod, go_router, dio, fl_chart) reprend le prototype "
        "(couleur #4F46E5, polices Inter, Plus Jakarta Sans et JetBrains Mono).",
    ])
    r.para("**Embeddings et RAG.** Les vecteurs sont calculés localement avec fastembed (ONNX, sans "
           "PyTorch). La génération suit le principe RAG (Retrieval-Augmented Generation) : le "
           "modèle de langage ne reçoit que les passages retrouvés par Oracle, avec leur numéro de "
           "page, et doit citer `[p. X]`. Il est interrogé par une API compatible OpenAI (Groq par "
           "défaut).")
    r.para("Trois garde-fous encadrent les réponses du modèle :")
    r.puces([
        "pour un QCM, le JSON est validé par Pydantic, avec un second essai en cas d'erreur ;",
        "un identifiant de passage inventé est remplacé par NULL ;",
        "une question sans passage suffisamment proche reçoit un refus explicite.",
    ])
    r.para("Sans clé d'API, un générateur factice prend le relais à partir des mêmes passages, et "
           "l'interface affiche « Mode démo : IA factice ».")

    # ------------------------------------------------------------------ 6
    r.titre("6. Tests et mesures de performance")
    r.para("Le script `tests/lancer_tous_les_tests.sql` enchaîne trois scripts et affiche un "
           "récapitulatif OK/ECHEC :")
    r.puces([
        "`test_plsql.sql` : 28 cas de bout en bout (QCM, tentative notée 75 %, SM-2 avec les "
        "qualités 5, 5 puis 2, ORA-20010, trigger composé sur un INSERT multi-lignes) ;",
        "`test_triggers.sql` : 14 cas ;",
        "`test_securite.sql` : 10 cas, exécutés connecté en REVISIA_APP (tables refusées par "
        "ORA-00942, bonne réponse invisible).",
    ])
    r.para("Côté API, pytest exécute 39 tests : 24 sur les routes, avec la vraie base et un "
           "modèle de langage simulé, et 15 sur la validation des réponses du modèle. Résultat : "
           "**52 tests PL/SQL OK et 39 tests pytest OK**.")
    r.image("08_tests_plsql.png", 9.5, "Résultat de lancer_tous_les_tests.sql : 52 OK, 0 ECHEC")
    r.para("Le script `08_performance.sql` génère un volume de test, puis mesure le temps moyen "
           "(cache chaud) et affiche le plan d'exécution de chaque requête. Le volume comprend "
           "100 étudiants, 1 000 documents, 20 000 passages vectorisés, 2 000 QCM, 20 000 "
           "tentatives et 10 000 cartes.")
    r.tableau(
        ["Cas mesuré", "Temps moyen", "Analyse"],
        [
            ["Recherche exacte, 20 000 passages", "15,3 ms", "Parcours complet et tri"],
            ["Recherche approchée (index IVF)", "2,6 ms", "6 fois plus rapide, rappel@10 = 100 %"],
            ["Recherche exacte dans un document", "0,2 ms", "Cas réel : index (DOCUMENT_ID, ORDRE), 20 vecteurs"],
            ["Recherche approchée sans index", "13,8 ms", "Retombe sur un parcours complet"],
            ["Création de l'index IVF", "44 s", "À faire hors ligne (script 10)"],
            ["v_progression_matiere, un étudiant (avec / sans index FK)", "2,0 / 2,2 ms",
             "Prédicat poussé dans la vue ; tables en mémoire"],
            ["Suppression en cascade d'une matière (avec / sans index FK)", "18,5 / 74,7 ms",
             "Les index FK évitent un parcours par table fille"],
        ],
        [6.4, 2.6, 7.4], "Temps mesurés sur Oracle 23ai Free (détail dans docs/performance.md)")
    r.para("Ces chiffres justifient le seuil de `pkg_recherche`. En dessous de 10 000 vecteurs, la "
           "recherche exacte reste à quelques millisecondes et toujours juste. Au-delà, l'index IVF "
           "divise le temps par six.")
    r.para("Les index sur les clés étrangères servent peu aux lectures à ce volume, mais rendent les "
           "suppressions en cascade quatre fois plus rapides et évitent le verrouillage des tables "
           "filles.")

    # ------------------------------------------------------------------ 7
    r.titre("7. Captures d'écran commentées")
    r.para("Les captures ont été prises automatiquement avec Playwright sur l'application réelle, "
           "connectée à Oracle. Le compte utilisé est celui d'Amine, avec le cours d'exemple sur "
           "les triggers.")
    r.images_cote_a_cote([
        ("01_tableau_de_bord.png", "Tableau de bord : chiffres de v_tableau_bord, activité sur 7 jours"),
        ("02_matieres.png", "Matières : statut calculé par v_progression_matiere, zone d'import"),
        ("07_parametres.png", "Paramètres : valeurs lues dans la table PARAMETRE (pkg_admin)"),
        ("04_qcm.png", "QCM : une question à la fois, sans la bonne réponse (v_qcm_choix)"),
        ("05_revision.png", "Révision du jour : intervalles SM-2 sous chaque bouton"),
        ("06_base_de_donnees.png", "Base de données : tables, objets PL/SQL et journal (pkg_admin)"),
    ])
    r.para("La fiche de révision a ensuite été refondue : le modèle renvoie un JSON strict (validé par "
           "Pydantic puis par le schéma JSON d'Oracle), affiché en cartes avec un sommaire fixe, et "
           "exportable en PDF A4 (template HTML imprimé par Chromium).")
    r.image("10_fiche_moderne.png", 11.5,
            "Nouvelle fiche : en-tête et badges, résumé mis en avant, sommaire fixe à droite")
    r.image("11_fiche_pdf.png", 11.5,
            "Export PDF de la fiche : page de garde et page de contenu (notions lues dans v_fiche_notions)")

    r.para("**Démonstration sans installation.** `docker compose up -d` démarre Oracle et un conteneur "
           "qui regroupe l'API et l'interface. Si la base est vide, ce conteneur exécute "
           "`99_installer_tout.sql` avec SQL*Plus, puis importe le cours d'exemple par les packages "
           "PL/SQL. Une vidéo de démonstration se trouve dans `docs/demo/`.")

    # ------------------------------------------------------------------ 8
    r.titre("8. Difficultés, limites et perspectives")
    r.titre("8.1 Difficultés rencontrées", 2)
    r.puces([
        "**Image Docker :** l'image Oracle « slim » publiée à cette date contenait une archive vide ; "
        "le projet utilise l'image complète.",
        "**Commentaires SQL*Plus :** un commentaire terminé par un point-virgule coupait "
        "l'instruction. Cela a donné une règle du projet.",
        "**Table mutante :** sous 23ai, ORA-04091 survient dès un INSERT d'une seule ligne ; d'où le "
        "trigger composé.",
        "**Vue matérialisée :** sous-requêtes scalaires refusées (ORA-22818).",
        "**Rôles :** `DROP ROLE IF EXISTS` lève ORA-01924 quand le rôle n'existe pas.",
        "**Vecteur moyen :** `AVG` sur des vecteurs renvoie du FLOAT64, incompatible avec les "
        "passages en FLOAT32 (ORA-51812).",
        "**`FETCH FIRST` approché** en présence de l'index IVF (section 4.4).",
        "**Environnement :** Git Bash convertissait les chemins `/tmp` passés à `docker exec`, et un "
        "`client_identifier` vide fermait la connexion python-oracledb.",
        "**Corrigé des QCM :** le modèle donnait parfois une mauvaise position pour la bonne réponse, "
        "malgré une explication juste. Il recopie maintenant le texte du bon choix, et l'API en "
        "déduit la position.",
    ])
    r.titre("8.2 Limites", 2)
    r.puces([
        "La qualité des fiches dépend du modèle de langage. En mode démo, le générateur factice "
        "produit des fiches et des QCM « à trou » corrects mais simples.",
        "Les PDF scannés (images) ne sont pas lus, faute d'OCR.",
        "L'index IVF doit être reconstruit après de gros imports pour garder de bons centroïdes.",
        "L'interface est une application web pour navigateur de bureau. Les rappels quotidiens ne "
        "sont visibles que dans l'application (pas d'e-mail).",
    ])
    r.titre("8.3 Perspectives", 2)
    r.puces([
        "Index vectoriel HNSW en mémoire (vector pool) pour les gros volumes.",
        "Recherche hybride : Oracle Text pour les mots-clés, combiné à la similarité vectorielle.",
        "Rappels envoyés par `DBMS_SCHEDULER` et un service d'e-mail.",
        "Version mobile Flutter et OCR des documents scannés.",
    ])

    # ------------------------------------------------------------------ 9
    r.titre("9. Conclusion")
    r.para("RevisIA montre qu'une base de données peut porter l'essentiel d'une application moderne, "
           "IA comprise. Oracle 23ai y joue plusieurs rôles :")
    r.puces([
        "il garantit les règles métier (packages, contraintes, triggers) ;",
        "il protège les données (vues de lecture, rôles, compte applicatif sans accès aux tables) ;",
        "il fournit la recherche sémantique nécessaire au RAG (type VECTOR, index IVF).",
    ])
    r.para("Le backend se contente d'orchestrer, et le modèle de langage ne fait que rédiger à "
           "partir des passages qu'Oracle lui fournit. La démarche a été la même du début à la fin : "
           "tester chaque script dans le conteneur, mesurer plutôt que supposer. Elle a fait "
           "apparaître des comportements réels du moteur, comme ORA-04091 sur une seule ligne et la "
           "recherche approchée implicite, qui sont désormais documentés et couverts par les tests.")


DEMO_ORA_04091 = """
--- 5a. Trigger de ligne simple à la place du trigger composé
INSERT INTO REPONSE ... VALUES      (question 1, une ligne)
-> ÉCHEC
ORA-04091: table REVISIA.REPONSE is mutating, trigger/function may not see it
     ORA-06512: at "REVISIA.TRG_TENTATIVE_SCORE_SIMPLE", line 3
INSERT INTO REPONSE ... SELECT      (questions 2 à 5, 4 lignes)
-> ÉCHEC
ORA-04091: table REVISIA.REPONSE is mutating, trigger/function may not see it
     ORA-06512: at "REVISIA.TRG_TENTATIVE_SCORE_SIMPLE", line 3

--- 5b. Trigger composé remis en place, même opération
INSERT INTO REPONSE ... VALUES      (question 1, une ligne)
-> réussit, score = 20
INSERT INTO REPONSE ... SELECT      (questions 2 à 5, 4 lignes)
-> réussit, 4 lignes, score recalculé une seule fois = 60
"""


# --------------------------------------------------------------------------
# Export PDF par Word
# --------------------------------------------------------------------------
def exporter_pdf() -> bool:
    try:
        import pythoncom
        import win32com.client
    except ImportError:
        print("pywin32 absent : pas d'export PDF (pip install docx2pdf)")
        return False
    pythoncom.CoInitialize()
    word = None
    try:
        word = win32com.client.DispatchEx("Word.Application")
        word.Visible = False
        word.DisplayAlerts = 0
        doc = word.Documents.Open(str(SORTIE_DOCX))
        for toc in doc.TablesOfContents:
            toc.Update()
        doc.Fields.Update()
        doc.Save()
        doc.ExportAsFixedFormat(str(SORTIE_PDF), 17)   # 17 = wdExportFormatPDF
        pages = doc.ComputeStatistics(2)               # 2 = wdStatisticPages
        doc.Close(False)
        print(f"PDF exporté par Word : {SORTIE_PDF.name} ({pages} pages)")
        return True
    except Exception as exc:  # Word absent ou erreur COM
        print("Export PDF impossible :", exc)
        return False
    finally:
        if word is not None:
            try:
                word.Quit()
            except Exception:   # Word se ferme parfois avant de répondre (RPC) ou Quit introuvable
                pass


def main() -> None:
    r = Rapport()
    page_de_titre(r)
    table_des_matieres(r)
    contenu(r)
    r.doc.core_properties.title = "RevisIA – Rapport de projet"
    r.doc.core_properties.author = "Wael Krifa"
    r.doc.core_properties.subject = "Bases de données avancées – Master Pro Génie Logiciel, ISIMM"
    r.doc.save(SORTIE_DOCX)
    print("Écrit :", SORTIE_DOCX)
    if "--sans-pdf" not in sys.argv:
        exporter_pdf()


if __name__ == "__main__":
    main()
