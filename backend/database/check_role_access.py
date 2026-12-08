"""Manual, read-only verification of the five restricted profiles."""

import re
import sys

import oracledb

from backend.core.errors import AppError
from backend.database.service import RepairService


def diagnostic_codes(error):
    """Extract codes from suppressed causes without printing credentials or hosts."""
    codes = []
    seen = set()
    while error is not None and id(error) not in seen:
        seen.add(id(error))
        if isinstance(error, oracledb.Error) and error.args:
            detail = error.args[0]
            source = f"{getattr(detail, 'full_code', '')} {getattr(detail, 'message', '')}"
            found = re.findall(r"\b(?:ORA|DPY|DPI)-\d{4,5}\b", source)
            if not found and isinstance(getattr(detail, "code", None), int) and detail.code:
                found = [f"ORA-{detail.code:05d}"]
            for code in found:
                if code not in codes:
                    codes.append(code)
        error = error.__cause__ or error.__context__
    return codes


def main():
    service = RepairService()
    try:
        print("Checking RT_DIRECTORY connection and readiness package...")
        readiness = service.directory("readiness")[0]
        print(f"Directory: {readiness['connected_user']} / {readiness['container_name']}")
        people = service.directory()
        for role in ("FRONT_DESK", "SUPERVISOR", "INSPECTOR", "MANAGER"):
            person = next((p for p in people if p["staff_role"] == role), None)
            if person is None:
                raise AppError(503, f"No demonstration staff member has role {role}.")
            print(f"Checking RT_{role} catalog access...")
            parts = service.read(person["staff_id"], "parts")
            print(f"RT_{role}: granted catalog lookup succeeded ({len(parts)} parts)")
        print("All five restricted profiles responded. No business rows were changed.")
        return 0
    except AppError as error:
        print(f"CHECK FAILED: {error.message}")
        codes = diagnostic_codes(error)
        if codes:
            print(f"Database error code(s): {', '.join(codes)}")
        hints = {
            "ORA-01017": "The username/password was rejected. Check that account's .env password against the password chosen in script 12.",
            "ORA-28000": "The database account is locked. Inspect its status as SYSTEM before retrying.",
            "ORA-28001": "The database account password has expired.",
            "ORA-12541": "The Oracle listener is not reachable at ORACLE_DSN.",
            "ORA-12514": "The listener does not recognize the service in ORACLE_DSN (expected XEPDB1).",
            "ORA-01031": "The runtime account is missing a required privilege or package EXECUTE grant.",
            "ORA-06550": "The package call could not compile. Check the role-package installation and EXECUTE grant.",
            "ORA-04063": "An Oracle package has compilation errors. Inspect USER_ERRORS as REPAIR_PROJECT.",
        }
        for code in codes:
            if code in hints:
                print(f"Next check: {hints[code]}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
