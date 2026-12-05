import oracledb

from backend.core.config import get_settings

EXPECTED_PACKAGES = ("PROVENANCE_CTX", "REPAIR_API")

def get_connection() -> oracledb.Connection:

    settings = get_settings()
    return oracledb.connect(
        user=settings.oracle_user,
        password=settings.oracle_password.get_secret_value(),
        dsn=settings.oracle_dsn,
    )

def check_connection() -> dict[str, object]:

    with get_connection() as connection, connection.cursor() as cursor:
        cursor.execute(
            "SELECT USER, SYS_CONTEXT('USERENV', 'CON_NAME') FROM dual"
        )
        user, container = cursor.fetchone()

        cursor.execute(
            "SELECT product, version FROM product_component_version "
            "FETCH FIRST 1 ROW ONLY"
        )
        product, version = cursor.fetchone()

        cursor.execute(
            "SELECT object_name, object_type, status FROM user_objects "
            "WHERE object_type IN ('PACKAGE', 'PACKAGE BODY') "
            "AND object_name IN (:1, :2) ORDER BY object_name, object_type",
            EXPECTED_PACKAGES,
        )
        packages = [
            {"name": name, "type": kind, "status": status}
            for name, kind, status in cursor.fetchall()
        ]

    return {
        "user": user,
        "container": container,
        "product": product,
        "version": version,
        "packages": packages,
    }