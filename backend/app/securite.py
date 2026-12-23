"""Mots de passe (bcrypt) et jetons JWT."""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

import bcrypt
import jwt
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .config import get_config

_bearer = HTTPBearer(auto_error=False)


def hacher_mot_de_passe(mot_de_passe: str) -> str:
    # bcrypt ne prend en compte que les 72 premiers octets
    return bcrypt.hashpw(mot_de_passe.encode("utf-8")[:72], bcrypt.gensalt(rounds=12)).decode()


def verifier_mot_de_passe(mot_de_passe: str, empreinte: str) -> bool:
    try:
        return bcrypt.checkpw(mot_de_passe.encode("utf-8")[:72], empreinte.encode())
    except ValueError:  # empreinte mal formée
        return False


@dataclass
class UtilisateurCourant:
    id: int
    nom: str
    email: str
    role: str

    @property
    def est_admin(self) -> bool:
        return self.role == "ADMIN"


def creer_jeton(u: UtilisateurCourant) -> str:
    cfg = get_config()
    maintenant = datetime.now(timezone.utc)
    charge = {"sub": str(u.id), "nom": u.nom, "email": u.email, "role": u.role,
              "iat": maintenant, "exp": maintenant + timedelta(hours=cfg.jwt_duree_heures)}
    return jwt.encode(charge, cfg.jwt_secret, algorithm="HS256")


def get_utilisateur_courant(
        cred: HTTPAuthorizationCredentials | None = Depends(_bearer)) -> UtilisateurCourant:
    """Dépendance FastAPI : lit le jeton « Authorization: Bearer ... »."""
    if cred is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Authentification requise",
                            headers={"WWW-Authenticate": "Bearer"})
    try:
        charge = jwt.decode(cred.credentials, get_config().jwt_secret, algorithms=["HS256"])
    except jwt.ExpiredSignatureError:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Session expirée, reconnecte-toi")
    except jwt.InvalidTokenError:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Jeton invalide")
    return UtilisateurCourant(id=int(charge["sub"]), nom=charge["nom"],
                              email=charge["email"], role=charge["role"])


def get_admin(u: UtilisateurCourant = Depends(get_utilisateur_courant)) -> UtilisateurCourant:
    if not u.est_admin:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Réservé aux administrateurs")
    return u
