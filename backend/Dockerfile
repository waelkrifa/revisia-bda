# Image « tout-en-un » de RevisIA : API FastAPI + interface Flutter compilée.
# Construite par docker-compose.yml, avec la racine du dépôt comme contexte.
#
# L'arborescence du dépôt est reproduite dans /srv/revisia : le code retrouve
# ainsi database/, docs/ et backend/models/ aux mêmes endroits qu'en local.
FROM python:3.11-slim-bookworm

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PLAYWRIGHT_BROWSERS_PATH=/opt/navigateurs \
    LD_LIBRARY_PATH=/opt/oracle \
    PATH=/opt/oracle:$PATH \
    NLS_LANG=.AL32UTF8

# SQL*Plus (Oracle Instant Client) : installe le schéma au premier démarrage
# avec les mêmes scripts SQL qu'en développement. x64 et ARM (Mac M1 et suivants).
RUN set -eu; \
    apt-get update; \
    apt-get install -y --no-install-recommends libaio1 curl unzip; \
    case "$(dpkg --print-architecture)" in \
      amd64) arch=linuxx64 ;; \
      arm64) arch=linux-arm64 ;; \
      *) echo "Architecture non prise en charge" >&2; exit 1 ;; \
    esac; \
    url=https://download.oracle.com/otn_software/linux/instantclient; \
    mkdir /tmp/ic; \
    for paquet in basiclite sqlplus; do \
      curl -fsSL --retry 5 -o "/tmp/ic/$paquet.zip" "$url/instantclient-$paquet-$arch.zip"; \
      unzip -qo "/tmp/ic/$paquet.zip" -d /tmp/ic; \
    done; \
    mv /tmp/ic/instantclient_* /opt/oracle; \
    rm -rf /tmp/ic /var/lib/apt/lists/*; \
    sqlplus -V

WORKDIR /srv/revisia/backend

COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Chromium (version sans interface) : export PDF des fiches.
# libatomic1 : nécessaire au Node.js de Playwright, absente de l'image slim
RUN apt-get update && apt-get install -y --no-install-recommends libatomic1 \
    && python -m playwright install --with-deps --only-shell chromium \
    && rm -rf /var/lib/apt/lists/*

# Modèle d'embeddings téléchargé à la construction (même modèle que
# EMBEDDING_MODEL) : le premier démarrage ne dépend plus de Hugging Face
RUN python -c "from fastembed import TextEmbedding; \
m = TextEmbedding('sentence-transformers/all-MiniLM-L6-v2', cache_dir='models'); \
assert len(next(iter(m.embed(['test'])))) == 384"
ENV HF_HUB_OFFLINE=1 \
    PRECHAUFFER_PDF=1

COPY database /srv/revisia/database
COPY docs/exemple_cours.md /srv/revisia/docs/exemple_cours.md
COPY backend/app app
# Interface précompilée par scripts/construire_web.ps1
COPY backend/web web

RUN useradd --create-home revisia
USER revisia

EXPOSE 8000
# Installe la base si elle est vide, puis lance l'API (exec : uvicorn reçoit
# le signal d'arrêt de Docker)
CMD ["sh", "-c", "python -m app.installation && exec uvicorn app.main:app --host 0.0.0.0 --port 8000"]
