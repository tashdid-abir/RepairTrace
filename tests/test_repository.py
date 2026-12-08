import json
from decimal import Decimal
from io import StringIO

import pytest

from backend.database.repository import Repository


class Cursor:
    def __init__(self, connection):
        self.connection = connection
        self.description = [("PART_ID",), ("CATALOG_PRICE",), ("NEW_DATA",)]
        self.outputtypehandler = None

    def __enter__(self):
        return self

    def __exit__(self, *args):
        self.connection.closed_cursors += 1

    def fetchall(self):
        return [(Decimal(301), Decimal("12.20"), StringIO('{"price":12.20}'))]

    def callproc(self, name, args):
        self.connection.calls.append((name, args))
        if args and hasattr(args[-1], "setvalue"):
            args[-1].setvalue(1004)

    def var(self, kind):
        class Out:
            def setvalue(self, value):
                self.value = value

            def getvalue(self):
                return self.value

        return Out()


class Connection:
    def __init__(self):
        self.calls = []
        self.closed_cursors = 0

    def cursor(self):
        return Cursor(self)


def test_refcursor_materializes_clob_and_preserves_decimal_before_close():
    connection = Connection()
    rows = Repository(connection, "MANAGER").read(6, "parts", search="' OR 1=1 --")
    assert rows == [
        {"part_id": 301, "catalog_price": Decimal("12.20"), "new_data": {"price": Decimal("12.20")}}
    ]
    name, args = connection.calls[0]
    assert name == "repair_project.rt_manager_api.read_result"
    assert json.loads(args[2])["search"] == "' OR 1=1 --"
    assert connection.closed_cursors == 2


def test_refcursor_accepts_oracle_json_already_decoded_as_a_mapping():
    class DecodedCursor(Cursor):
        def fetchall(self):
            return [(Decimal(301), Decimal("12.20"), {"price": Decimal("12.20")})]

    class DecodedConnection(Connection):
        def cursor(self):
            return DecodedCursor(self)

    rows = Repository(DecodedConnection(), "SUPERVISOR").read(3, "catalog_audit")
    assert rows[0]["new_data"] == {"price": Decimal("12.20")}


@pytest.mark.parametrize(
    "role,method",
    [
        ("FRONT_DESK", "check_in"),
        ("SUPERVISOR", "prepare_estimate"),
        ("INSPECTOR", "inspect"),
        ("SUPERVISOR", "update_price"),
        ("MANAGER", "update_price"),
    ],
)
def test_each_write_uses_only_its_role_package(role, method):
    connection = Connection()
    result = Repository(connection, role).write(method, [1, "test"], output=method == "check_in")
    assert connection.calls[0][0] == f"repair_project.rt_{role.lower()}_api.{method}"
    assert connection.calls[0][1][:2] == [1, "test"]
    if method == "check_in":
        assert result == 1004


@pytest.mark.parametrize(
    "role,method",
    [("FRONT_DESK", "inspect"), ("DIRECTORY", "check_in"), ("INSPECTOR", "update_price")],
)
def test_ungranted_calls_are_not_sent(role, method):
    connection = Connection()
    with pytest.raises(ValueError):
        Repository(connection, role).write(method, [])
    assert not connection.calls


def test_unknown_resource_cannot_become_sql_or_rpc():
    connection = Connection()
    with pytest.raises(ValueError):
        Repository(connection, "MANAGER").read(6, "customers; DROP TABLE staff")
    assert not connection.calls
