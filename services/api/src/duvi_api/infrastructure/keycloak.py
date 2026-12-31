from datetime import date

import jwt
from jwt import PyJWKClient
from pydantic import BaseModel, ValidationError

from duvi_api.domain.student_identity import IdentityRole, Principal


class _RealmAccess(BaseModel):
    roles: list[str]


class _AccessClaims(BaseModel):
    sub: str
    typ: str
    realm_access: _RealmAccess | None = None
    birthdate: date | None = None


class KeycloakTokenVerifier:
    def __init__(self, issuer: str, audience: str, *, jwks: PyJWKClient | None = None) -> None:
        self._issuer = issuer
        self._audience = audience
        self._jwks = jwks or PyJWKClient(
            f"{issuer}/protocol/openid-connect/certs", timeout=3, lifespan=300
        )

    def verify(self, token: str) -> Principal | None:
        if len(token) > 16_384:
            return None
        try:
            header = jwt.get_unverified_header(token)
            if header.get("alg") != "RS256" or not isinstance(header.get("kid"), str):
                return None
            key = self._jwks.get_signing_key_from_jwt(token)
            if key.algorithm_name != "RS256":
                return None
            payload = jwt.decode(
                token,
                key.key,
                algorithms=["RS256"],
                issuer=self._issuer,
                audience=self._audience,
                options={"require": ["exp", "iat", "iss", "aud", "sub", "typ"]},
            )
            claims = _AccessClaims.model_validate(payload)
        except (jwt.PyJWTError, ValidationError, TypeError, ValueError):
            return None
        if claims.typ != "Bearer" or not claims.sub.strip() or len(claims.sub) > 128:
            return None
        roles = claims.realm_access.roles if claims.realm_access is not None else []
        return Principal(
            claims.sub,
            frozenset(role for role in IdentityRole if role.value in roles),
            claims.birthdate,
        )
