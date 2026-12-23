"""Accès à Oracle : pool de connexions python-oracledb (mode thin).

Règle du projet : le backend n'écrit jamais dans une table. Il n'a que
trois façons de parler à la base :
  - appeler une procédure d'un package (appeler_procedure),
  - appeler une fonction qui renvoie une valeur ou un SYS_REFCURSOR
    (appeler_fonction, appeler_curseur),
  - lire une vue (lire_vue, qui refuse tout ce qui n'est pas un SELECT).
De toute façon, le compte REVISIA_APP n'a aucun droit sur les tables.
"""
from __future__ import annotations

import array
import re
from contextlib import contextmanager
from typing import Any, Iterator

import oracledb

from .config import get_config

# CLOB renvoyés directement en str (fiches, passages)
oracledb.defaults.fetch_lobs = False

_pool: oracledb.ConnectionPool | None = None


class ErreurMetier(Exception):
    """Erreur levée par un package avec RAISE_APPLICATION_ERROR (ORA-20000 à -20999)."""

    def __init__(self, code: int, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


_RE_ORA_METIER = re.compile(r"ORA-(20\d{3}): (.*?)(?:\nORA-|$)", re.S)


def traduire_erreur(exc: oracledb.DatabaseError) -> Exception:
    """Transforme une ORA-200xx en ErreurMetier avec le message du package."""
    texte = str(exc)
    trouve = _RE_ORA_METIER.search(texte)
    if trouve:
        return ErreurMetier(-int(trouve.group(1)), trouve.group(2).strip())
    return exc


def _init_session(connexion: oracledb.Connection, _tag: str | None) -> None:
    # Les noms sans préfixe désignent les objets du schéma REVISIA
    with connexion.cursor() as cur:
        cur.execute(f"ALTER SESSION SET CURRENT_SCHEMA = {get_config().db_schema}")


def ouvrir_pool() -> oracledb.ConnectionPool:
    global _pool
    if _pool is None:
        cfg = get_config()
        _pool = oracledb.create_pool(
            user=cfg.db_user, password=cfg.db_password, dsn=cfg.dsn,
            min=1, max=8, increment=1, session_callback=_init_session)
    return _pool


def fermer_pool() -> None:
    global _pool
    if _pool is not None:
        _pool.close(force=True)
        _pool = None


@contextmanager
def connexion(client_id: str | None = None) -> Iterator[oracledb.Connection]:
    """Une connexion du pool = une transaction.

    COMMIT si le bloc se termine normalement, ROLLBACK sinon : les packages
    ne valident jamais eux-mêmes. client_id (e-mail de l'étudiant) est
    transmis à Oracle et apparaît dans JOURNAL_AUDIT.
    """
    con = ouvrir_pool().acquire()
    try:
        # toujours redéfini : une connexion du pool ne garde pas l'identité
        # de la requête précédente. Une chaîne vide ferme la connexion
        # côté serveur (DPY-4011 constaté avec Oracle 23.26), d'où « anonyme ».
        con.client_identifier = client_id or "anonyme"
        yield con
        con.commit()
    except oracledb.DatabaseError as exc:
        con.rollback()
        raise traduire_erreur(exc) from exc
    except Exception:
        con.rollback()
        raise
    finally:
        ouvrir_pool().release(con)


def vecteur(valeurs) -> array.array:
    """Liste de floats -> type VECTOR(384, FLOAT32) côté Oracle."""
    return array.array("f", valeurs)


def _lignes(cur) -> list[dict[str, Any]]:
    colonnes = [d[0] for d in cur.description]
    return [dict(zip(colonnes, ligne)) for ligne in cur.fetchall()]


def lire_vue(con: oracledb.Connection, sql: str, params: dict | None = None) -> list[dict]:
    """SELECT sur une vue, avec variables liées. Tout autre ordre est refusé."""
    if not re.match(r"^\s*(SELECT|WITH)\b", sql, re.I):
        raise ValueError("lire_vue n'accepte que des SELECT")
    with con.cursor() as cur:
        cur.execute(sql, params or {})
        return _lignes(cur)


def appeler_procedure(con: oracledb.Connection, nom: str, params: list,
                      sorties: list | None = None) -> list:
    """Appelle une procédure. `sorties` = types des paramètres OUT, ajoutés
    après `params` ; renvoie leurs valeurs."""
    with con.cursor() as cur:
        variables = [cur.var(t) for t in (sorties or [])]
        cur.callproc(nom, list(params) + variables)
        return [v.getvalue() for v in variables]


def appeler_fonction(con: oracledb.Connection, nom: str, type_retour, params: list) -> Any:
    with con.cursor() as cur:
        return cur.callfunc(nom, type_retour, params)


def appeler_curseur(con: oracledb.Connection, nom: str, params: list,
                    params_nommes: dict | None = None) -> list[dict]:
    """Appelle une fonction qui renvoie un SYS_REFCURSOR et lit toutes ses lignes."""
    with con.cursor() as cur:
        resultat = cur.callfunc(nom, oracledb.DB_TYPE_CURSOR, params,
                                keyword_parameters=params_nommes or {})
        lignes = _lignes(resultat)
        resultat.close()
        return lignes


def tableau(con: oracledb.Connection, nom_type: str, valeurs: list):
    """Construit un tableau associatif PL/SQL (TYPE ... INDEX BY PLS_INTEGER)
    déclaré dans la spécification d'un package, ex. PKG_DOCUMENT.T_TAB_NOMBRE."""
    type_obj = con.gettype(f"{get_config().db_schema}.{nom_type}")
    obj = type_obj.newobject()
    for i, v in enumerate(valeurs, start=1):
        obj.setelement(i, v)
    return obj


def tester_base() -> dict:
    with connexion() as con:
        with con.cursor() as cur:
            cur.execute("SELECT SYS_CONTEXT('USERENV','SESSION_USER'), "
                        "SYS_CONTEXT('USERENV','CURRENT_SCHEMA'), "
                        "(SELECT VERSION_FULL FROM PRODUCT_COMPONENT_VERSION FETCH FIRST 1 ROW ONLY) "
                        "FROM DUAL")
            utilisateur, schema, version = cur.fetchone()
        mode = appeler_fonction(con, "pkg_recherche.mode_recherche", str, [])
    return {"utilisateur": utilisateur, "schema": schema, "version": version,
            "recherche": mode}
