"""Fixed runtime identities. Never fall back to the database owner."""

import oracledb

from backend.core.config import get_runtime_settings

PROFILES = {
    role: f"RT_{role}" for role in ("DIRECTORY", "FRONT_DESK", "SUPERVISOR", "INSPECTOR", "MANAGER")
}


def connect(role):
    user = PROFILES[role]
    settings = get_runtime_settings()
    password = getattr(settings, f"{user.lower()}_password").get_secret_value()
    return oracledb.connect(user=user, password=password, dsn=settings.oracle_dsn)
