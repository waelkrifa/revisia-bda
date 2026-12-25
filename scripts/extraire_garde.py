"""Images de la page de garde du rapport -> docs/garde/.

Extrait de la page 1 du mémoire modèle (docs/modele/*.pdf, ignoré par Git)
les logos ISIMM et Université de Monastir et le fond de vagues, puis dessine
le logo RevisIA. À relancer seulement si le modèle change : les images
extraites sont versionnées, generer_rapport.py n'a pas besoin du PDF.

    pip install pymupdf pillow
    python scripts/extraire_garde.py
"""
from pathlib import Path

import pymupdf
from PIL import Image, ImageDraw

DOCS = Path(__file__).resolve().parents[1] / "docs"
GARDE = DOCS / "garde"


def extraire(doc, xref: int, masque: int, fichier: str) -> None:
    pix = pymupdf.Pixmap(doc, xref)
    if pix.colorspace is None or pix.colorspace.n > 3:
        pix = pymupdf.Pixmap(pymupdf.csRGB, pix)
    if masque:   # transparence stockée à part dans le PDF
        pix = pymupdf.Pixmap(pix, pymupdf.Pixmap(doc, masque))
    pix.save(GARDE / fichier)
    if fichier == "vagues.png":   # le modèle les affiche en demi-transparence
        img = Image.open(GARDE / fichier).convert("RGBA")
        img.putalpha(img.getchannel("A").point(lambda a: a // 2))
        img.save(GARDE / fichier, optimize=True)
    print(fichier, pix.width, "x", pix.height)


def logo_revisia() -> None:
    """Carré indigo aux coins arrondis et trois étoiles, comme dans l'application."""
    n = 1200
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, n - 1, n - 1), radius=270, fill="#4F46E5")

    def etoile(x, y, r):
        c = r * 0.27
        d.polygon([(x, y - r), (x + c, y - c), (x + r, y), (x + c, y + c),
                   (x, y + r), (x - c, y + c), (x - r, y), (x - c, y - c)], fill="white")

    etoile(515, 610, 330)
    etoile(860, 330, 130)
    etoile(860, 890, 130)
    img.resize((400, 400), Image.LANCZOS).save(GARDE / "revisia.png")


def main() -> None:
    GARDE.mkdir(exist_ok=True)
    modele = next((DOCS / "modele").glob("*.pdf"))
    doc = pymupdf.open(modele)
    page = doc[0]
    # images reconnues à leur position : vagues (pleine largeur), ISIMM (haut
    # à gauche), université (haut à droite)
    for xref, masque, *_ in page.get_images(full=True):
        r = page.get_image_rects(xref)[0]
        if r.width > 500:
            extraire(doc, xref, masque, "vagues.png")
        elif r.y0 < 100:
            extraire(doc, xref, masque, "isimm.png" if r.x0 < 300 else "universite_monastir.png")
    logo_revisia()


if __name__ == "__main__":
    main()
