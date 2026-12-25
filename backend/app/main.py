"""Point d'entrée de l'API RevisIA.

Lancement (depuis /backend, venv activé) :
    uvicorn app.main:app --reload --port 8000
"""
from contextlib import asynccontextmanager
import importlib
import logging
import os
import threading
from pathlib import Path

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import JSONResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles

from . import db
from .config import get_config

logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s : %(message)s")
log = logging.getLogger("revisia")

# routeurs ajoutés au fur et à mesure (absents = ignorés au démarrage)
ROUTEURS = ["auth", "matieres", "documents", "stats", "generation",
            "fiches", "qcm", "revision", "parametres", "admin"]


@asynccontextmanager
async def cycle_de_vie(_app: FastAPI):
    db.ouvrir_pool()
    try:
        # chargement unique du modèle d'embeddings (s'il est disponible)
        from .services import embeddings
        embeddings.charger_modele()
    except ImportError:
        pass
    if os.getenv("PRECHAUFFER_PDF") == "1":   # image Docker uniquement
        from .pdf.rendu import prechauffer
        threading.Thread(target=prechauffer, daemon=True).start()
    yield
    db.fermer_pool()


app = FastAPI(title="RevisIA API", version="1.0", lifespan=cycle_de_vie)

# Compression gzip : l'application web (main.dart.js, 5 Mo) passe à environ
# 1,3 Mo, ce qui compte avec le lien de partage, limité par le débit montant
app.add_middleware(GZipMiddleware, minimum_size=1024)

app.add_middleware(
    CORSMiddleware,
    # Flutter Web en développement (flutter run -d chrome --web-port 5000)
    allow_origins=get_config().origines_cors,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.exception_handler(db.ErreurMetier)
async def erreur_metier(_request: Request, exc: db.ErreurMetier):
    # ORA-200xx : règle métier violée -> 400 avec le message du package
    return JSONResponse(status_code=400, content={"detail": exc.message, "code": exc.code})


@app.get("/health", tags=["système"])
def health():
    """Vérifie que l'API joint Oracle avec le compte applicatif."""
    try:
        return {"statut": "ok", "base": db.tester_base(), "mode_demo": get_config().mode_demo}
    except Exception as exc:  # la route doit répondre même si Oracle est arrêté
        log.exception("Base injoignable")
        return JSONResponse(status_code=503, content={"statut": "erreur", "detail": str(exc)})


@app.get("/config", tags=["système"])
def config_publique():
    """Informations non sensibles utiles à l'interface (bandeau mode démo)."""
    cfg = get_config()
    return {"mode_demo": cfg.mode_demo,
            "modele_llm": "IA factice" if cfg.mode_demo else cfg.llm_model,
            "modele_embeddings": cfg.embedding_model}


for nom in ROUTEURS:
    try:
        module = importlib.import_module(f".routers.{nom}", __package__)
    except ModuleNotFoundError as exc:
        if exc.name and exc.name.endswith(f"routers.{nom}"):
            continue
        raise
    app.include_router(module.router)


# Interface Flutter compilée (scripts/partager.ps1) :
#   flutter build web --release --base-href /app/ --dart-define=API_URL=same-origin
# Servie sur /app, à la même adresse que l'API : un seul port à exposer par le
# tunnel, et pas de CORS. Monté après les routeurs : les routes de l'API ne
# changent pas.
# Le build de développement est prioritaire ; sinon la version précompilée du
# dépôt (backend/web, scripts/construire_web.ps1), celle de l'image Docker.
RACINE = Path(__file__).resolve().parents[2]
DOSSIER_WEB = next((d for d in (RACINE / "frontend" / "build" / "web", RACINE / "backend" / "web")
                    if (d / "index.html").is_file()), None)
if DOSSIER_WEB:
    app.mount("/app", StaticFiles(directory=DOSSIER_WEB, html=True), name="app")

    @app.get("/", include_in_schema=False)
    def accueil():
        return RedirectResponse("/app/")
