"""Validate the public configuration embedded in staged Flutter clients."""

import os
import re
from urllib.parse import urlsplit

_PUBLIC_CLIENT_SETTINGS = (
    "DUVI_API_ORIGIN",
    "DUVI_KEYCLOAK_ISSUER",
    "DUVI_KEYCLOAK_CLIENT_ID",
)
_LOOPBACK_HOSTS = frozenset({"localhost", "127.0.0.1", "::1"})
_PUBLIC_CLIENT_ID = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$")


def public_client_defines(env=None):
    """Return dart-defines for the public client, or none when all three are omitted.

    Names match DuviRuntimeEndpoints.fromEnvironment. Partial configuration is
    rejected. URLs must be https, or http only for a loopback host, with no
    credentials, query, or fragment. The client id is a public identifier.
    """
    source = os.environ if env is None else env
    values = [str(source.get(name, "")).strip() for name in _PUBLIC_CLIENT_SETTINGS]
    if not any(values):
        return []
    if not all(values):
        raise ValueError(
            "DUVI_API_ORIGIN, DUVI_KEYCLOAK_ISSUER, and DUVI_KEYCLOAK_CLIENT_ID "
            "must be configured together"
        )
    origin, issuer, client_id = values
    _require_public_endpoint(origin, "DUVI_API_ORIGIN")
    _require_public_endpoint(issuer, "DUVI_KEYCLOAK_ISSUER")
    _require_public_client_id(client_id)
    return [
        f"--dart-define={name}={value}"
        for name, value in zip(_PUBLIC_CLIENT_SETTINGS, values, strict=True)
    ]


def _require_public_endpoint(value, name):
    message = f"{name} must be an https URL without credentials, a query, or a fragment"
    if any(c.isspace() or not c.isprintable() or c in "?#\\" for c in value):
        raise ValueError(message)
    try:
        parts = urlsplit(value)
        host = parts.hostname
        port = parts.port
    except ValueError as error:
        raise ValueError(message) from error
    if not host or parts.username is not None or parts.netloc.endswith(":") or port == 0:
        raise ValueError(message)
    if parts.scheme != "https" and not (parts.scheme == "http" and host in _LOOPBACK_HOSTS):
        raise ValueError(f"{name} must use https, or http only for a loopback host")
    if name == "DUVI_API_ORIGIN" and parts.path not in ("", "/"):
        raise ValueError(f"{name} must be an origin without a path")


def _require_public_client_id(value):
    if not _PUBLIC_CLIENT_ID.fullmatch(value) or "secret" in value.casefold():
        raise ValueError("DUVI_KEYCLOAK_CLIENT_ID must be a public client id, not a secret")
