import sys

import oracledb
from pydantic import ValidationError

from backend.db.connection import EXPECTED_PACKAGES, check_connection


def main() -> int:
    try:
        result = check_connection()
    except ValidationError as error:
        print("SETTINGS PROBLEM: the .env file is missing or incomplete.")
        for item in error.errors():
            field = ".".join(str(part) for part in item["loc"])
            print(f"  - {field}: {item['msg']}")
        return 1
    except oracledb.Error as error:
        print("DATABASE PROBLEM: could not talk to Oracle.")
        print(f"  {error}")
        return 1

    print("Connected to Oracle.")
    print(f"  Database user : {result['user']}")
    print(f"  Container     : {result['container']}")
    print(f"  Product       : {result['product']} {result['version']}")
    print("  Project packages:")

    packages = result["packages"]
    for package in packages:
        print(f"    {package['name']:<16} {package['type']:<13} {package['status']}")

    expected_rows = len(EXPECTED_PACKAGES) * 2 
    all_valid = len(packages) == expected_rows and all(
        package["status"] == "VALID" for package in packages
    )
    if not all_valid:
        print("PROBLEM: a project package is missing or not VALID.")
        return 1

    print("All good: the backend can reach the repair_api procedures.")
    return 0

if __name__ == "__main__":
    sys.exit(main())