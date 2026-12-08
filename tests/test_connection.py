import pytest

from backend.core.config import get_settings
from backend.database import connection as db


class FakeCursor:
    def __init__(self):
        self.answers = [
            [("REPAIR_PROJECT", "XEPDB1")],
            [("Oracle Database 21c Express Edition", "21.0.0.0.0")],
            [
                ("PROVENANCE_CTX", "PACKAGE", "VALID"),
                ("PROVENANCE_CTX", "PACKAGE BODY", "VALID"),
                ("REPAIR_API", "PACKAGE", "VALID"),
                ("REPAIR_API", "PACKAGE BODY", "VALID"),
            ],
        ]
        self.current = []

    def execute(self, sql, params=None):
        self.current = self.answers.pop(0)

    def fetchone(self):
        return self.current[0]

    def fetchall(self):
        return self.current

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class FakeConnection:
    def __init__(self):
        self.closed = False

    def cursor(self):
        return FakeCursor()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.closed = True
        return False


@pytest.fixture(autouse=True)
def fake_environment(monkeypatch):
    monkeypatch.setenv("ORACLE_USER", "repair_project")
    monkeypatch.setenv("ORACLE_PASSWORD", "secret-pw")
    monkeypatch.setenv("ORACLE_DSN", "localhost:1521/XEPDB1")
    get_settings.cache_clear()
    yield
    get_settings.cache_clear()


def test_get_connection_passes_the_settings_to_oracledb(monkeypatch):
    seen = {}

    def fake_connect(**kwargs):
        seen.update(kwargs)
        return FakeConnection()

    monkeypatch.setattr(db.oracledb, "connect", fake_connect)
    db.get_connection()
    assert seen == {
        "user": "repair_project",
        "password": "secret-pw",
        "dsn": "localhost:1521/XEPDB1",
    }


def test_check_connection_reports_what_oracle_said(monkeypatch):
    monkeypatch.setattr(db.oracledb, "connect", lambda **kwargs: FakeConnection())
    result = db.check_connection()
    assert result["user"] == "REPAIR_PROJECT"
    assert result["container"] == "XEPDB1"
    assert len(result["packages"]) == 4
    assert all(package["status"] == "VALID" for package in result["packages"])
