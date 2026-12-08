from types import SimpleNamespace

import oracledb
import pytest

from backend.core.errors import AppError
from backend.database import check_role_access
from tests.sample_data import PEOPLE


@pytest.mark.parametrize("code", [1017, 12541, 1031, 6550])
def test_cli_reports_suppressed_code_without_raw_message(monkeypatch, capsys, code):
    class Service:
        def directory(self, method):
            try:
                raise oracledb.DatabaseError(
                    SimpleNamespace(
                        code=code,
                        full_code=f"ORA-{code:05d}",
                        message=f"ORA-{code:05d}: private-value and private-host",
                    )
                )
            except oracledb.Error:
                raise AppError(503, "Oracle is unavailable.") from None

    monkeypatch.setattr(check_role_access, "RepairService", Service)
    assert check_role_access.main() == 1
    text = capsys.readouterr().out
    assert f"ORA-{code:05d}" in text
    assert "RT_DIRECTORY" in text
    assert "private-value" not in text and "private-host" not in text


def test_nested_driver_error_exposes_codes_only():
    error = oracledb.OperationalError(
        SimpleNamespace(
            code=0,
            full_code="DPY-6005",
            message="private-host: ORA-12541 private-value",
        )
    )
    assert check_role_access.diagnostic_codes(error) == ["DPY-6005", "ORA-12541"]


def test_successful_cli_reads_all_roles_without_writes(monkeypatch, capsys):
    calls = []

    class Service:
        def directory(self, method="list_staff"):
            if method == "readiness":
                return [{"connected_user": "RT_DIRECTORY", "container_name": "XEPDB1"}]
            return PEOPLE

        def read(self, actor_id, resource):
            calls.append((actor_id, resource))
            return [1, 2, 3]

    monkeypatch.setattr(check_role_access, "RepairService", Service)
    assert check_role_access.main() == 0
    assert calls == [(1, "parts"), (3, "parts"), (2, "parts"), (6, "parts")]
    assert "All five restricted profiles responded" in capsys.readouterr().out
