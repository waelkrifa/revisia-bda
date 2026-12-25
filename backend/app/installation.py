"""Premier démarrage dans Docker : installe la base si elle est vide.

Lancé par backend/Dockerfile avant l'API :
    python -m app.installation

1. attend que le compte REVISIA soit prêt (créé par l'image Oracle) ;
2. si aucune table n'existe, lance database/99_installer_tout.sql avec
   SQL*Plus, importe docs/exemple_cours.md et reconstruit l'index vectoriel ;
3. sinon, ne touche à rien : les données existantes sont conservées.

Un synonyme témoin existe pendant l'installation. Si le conteneur est arrêté
au milieu, le démarrage suivant le trouve et reprend l'installation à zéro.
(Pas une table : les tests des scripts SQL vérifient le nombre de tables.)
"""
from __future__ import annotations

import logging
import os
import subprocess
import sys
import time

import oracledb

from . import db
from .config import RACINE, get_config

logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s : %(message)s")
log = logging.getLogger("revisia.installation")

DOSSIER_SQL = RACINE / "database"
COURS = RACINE / "docs" / "exemple_cours.md"
TITRE_COURS = "Les triggers dans Oracle"
# compte et matière créés par 02_donnees_test.sql
EMAIL_DEMO, MATIERE_DEMO = "amine@revisia.tn", 1
TEMOIN = "INSTALLATION_EN_COURS"
ATTENTE_MAX_S = 600


def _mot_de_passe_proprietaire() -> str:
    valeur = os.getenv("APP_USER_PASSWORD", "").strip()
    if not valeur:
        raise RuntimeError("Variable APP_USER_PASSWORD absente du fichier .env")
    return valeur


def _compter(con: oracledb.Connection, sql: str, **params) -> int:
    with con.cursor() as cur:
        cur.execute(sql, params)
        return cur.fetchone()[0]


def _objet_existe(con: oracledb.Connection, nom: str) -> bool:
    return _compter(con, "SELECT COUNT(*) FROM USER_OBJECTS WHERE OBJECT_NAME = :n", n=nom) > 0


def _connecter() -> oracledb.Connection:
    """Connexion en propriétaire du schéma, avec attente.

    Le conteneur Oracle peut être « healthy » juste avant la fin de
    00_creer_utilisateur.sql : on attend aussi son dernier GRANT.
    """
    cfg = get_config()
    limite = time.monotonic() + ATTENTE_MAX_S
    while True:
        try:
            con = oracledb.connect(user=cfg.db_schema, password=_mot_de_passe_proprietaire(), dsn=cfg.dsn)
            if _compter(con, "SELECT COUNT(*) FROM USER_TAB_PRIVS_RECD WHERE TABLE_NAME = 'DBMS_LOCK'"):
                return con
            con.close()
            raison = "privilèges de REVISIA pas encore accordés"
        except oracledb.DatabaseError as exc:
            raison = str(exc).splitlines()[0]
        if time.monotonic() > limite:
            raise RuntimeError(f"Oracle n'est pas prêt : {raison}")
        log.info("Attente d'Oracle (%s)", raison)
        time.sleep(5)


def _sqlplus(commande: str) -> None:
    """Exécute un script SQL*Plus. Les mots de passe passent par l'entrée
    standard : ils n'apparaissent pas dans la liste des processus."""
    cfg = get_config()
    entree = (f'CONNECT {cfg.db_schema}/"{_mot_de_passe_proprietaire()}"@//{cfg.dsn}\n'
              "WHENEVER OSERROR EXIT FAILURE\n"
              f"{commande}\nEXIT\n")
    res = subprocess.run(["sqlplus", "-s", "-L", "/nolog"], input=entree, text=True, encoding="utf-8",
                         cwd=DOSSIER_SQL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    print(res.stdout, flush=True)
    if res.returncode != 0 or "SP2-" in res.stdout:
        raise RuntimeError(f"SQL*Plus a échoué (code {res.returncode}), voir le journal ci-dessus")


def _importer_cours() -> None:
    """Même chemin que l'import dans l'interface : packages PL/SQL et embeddings."""
    from .services import indexation
    db.ouvrir_pool()
    try:
        with db.connexion(EMAIL_DEMO) as con:
            (document_id,) = db.appeler_procedure(
                con, "pkg_document.ajouter_document",
                [MATIERE_DEMO, TITRE_COURS, indexation.type_depuis_nom(COURS.name), None], [int])
        res = indexation.indexer_document(int(document_id), COURS.name, COURS.read_bytes(), EMAIL_DEMO)
        log.info("Cours d'exemple indexé : %s passages", res.nb_passages)
    finally:
        db.fermer_pool()


def main() -> None:
    con = _connecter()
    try:
        interrompue = _objet_existe(con, TEMOIN)
        if _objet_existe(con, "UTILISATEUR") and not interrompue:
            log.info("Base déjà installée : données conservées")
            return
        log.info("Base vide : installation du schéma et des données de démonstration")
        with con.cursor() as cur:
            if not interrompue:
                cur.execute(f"CREATE SYNONYM {TEMOIN} FOR SYS.DUAL")
        _sqlplus(f'@99_installer_tout.sql "{get_config().db_password}"')
        _importer_cours()
        _sqlplus("@10_reconstruire_index_vectoriel.sql")
        with con.cursor() as cur:
            cur.execute(f"DROP SYNONYM {TEMOIN}")
        log.info("Installation terminée : ouvre http://localhost:%s/app", os.getenv("API_PORT", "8000"))
    finally:
        con.close()


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        log.error("Installation impossible : %s", exc)
        sys.exit(1)
