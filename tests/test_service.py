from copy import deepcopy
from datetime import datetime
from decimal import Decimal
from types import SimpleNamespace

import oracledb
import pytest
from pydantic import ValidationError

from backend.core.config import RuntimeSettings
from backend.core.errors import AppError, public_error
from backend.database import runtime, service
from backend.schemas import models as m
from tests.sample_data import CHECK_IN, JOB, PART, PEOPLE


class Connection:
    def __init__(self):
        self.actions = []
        self.fail = False

    def cursor(self):
        return self

    def __enter__(self):
        return self

    def __exit__(self, *args):
        pass

    def execute(self, sql):
        self.actions.append(sql)

    def commit(self):
        self.actions.append("commit")
        if self.fail:
            raise RuntimeError("private secret")

    def rollback(self):
        self.actions.append("rollback")

    def close(self):
        self.actions.append("close")


class Repo:
    calls = []
    fail = False

    def __init__(self, connection, role):
        self.connection = connection
        self.role = role

    def directory(self, method):
        return deepcopy(PEOPLE)

    def read(self, actor, resource, **filters):
        self.calls.append((self.role, resource, filters))
        return [deepcopy(PART if resource == "parts" else JOB)]

    def write(self, method, args, output=False):
        self.calls.append((self.role, method, args))
        if self.fail:
            raise RuntimeError("failure after partial database work")
        return 1001


@pytest.fixture
def fake(monkeypatch):
    connections = []

    def connect(role):
        conn = Connection()
        connections.append((role, conn))
        return conn

    Repo.calls = []
    Repo.fail = False
    monkeypatch.setattr(service.runtime, "connect", connect)
    monkeypatch.setattr(service, "Repository", Repo)
    return service.RepairService(), connections


def test_atomic_checkin_argument_order_and_one_commit(fake):
    svc, connections = fake
    svc.write(1, "check_in", m.CheckIn.model_validate(CHECK_IN))
    call = next(c for c in Repo.calls if c[1] == "check_in")
    args = call[2]
    assert args[:8] == [1, "Walk-in repair", None, "Amina", "DEMO-101", None, "NEW-ONE", "Phone"]
    assert args[8:11] == [datetime(2026, 1, 10), datetime(2027, 1, 10), datetime(2026, 11, 20)]
    assert args[11] == "Screen fails"
    assert [role for role, _ in connections] == ["DIRECTORY", "FRONT_DESK"]
    assert connections[-1][1].actions == ["commit", "close"]


def test_returning_customer_and_device_are_only_referenced(fake):
    svc, _ = fake
    body = {k: v for k, v in CHECK_IN.items() if k not in {"customer", "device"}}
    body.update(customer_id=101, device_id=201)
    svc.write(1, "check_in", m.CheckIn.model_validate(body))
    args = Repo.calls[0][2]
    assert args[2:6] == [101, None, None, 201]
    assert args[6:10] == [None, None, None, None]


@pytest.mark.parametrize(
    "actor,action,payload",
    [
        (
            3,
            "prepare_estimate",
            m.EstimateCreate(
                labor_cost="10.25", parts=[{"part_id": 301, "quantity": 2}], reason="Estimate"
            ),
        ),
        (
            2,
            "inspect",
            m.InspectionCreate(accidental_damage="N", findings="No damage", reason="Correction"),
        ),
        (6, "update_price", m.PriceChange(catalog_price="12.20", reason="Price")),
    ],
)
def test_other_atomic_argument_orders(fake, actor, action, payload):
    svc, connections = fake
    svc.write(actor, action, payload, job_id=1001, part_id=301)
    args = Repo.calls[0][2]
    expected = {
        "prepare_estimate": [
            3,
            1001,
            Decimal("10.25"),
            '[{"part_id": 301, "quantity": 2}]',
            "Estimate",
        ],
        "inspect": [2, 1001, "N", "No damage", "Correction"],
        "update_price": [6, 301, Decimal("12.20"), "Price"],
    }[action]
    assert args == expected
    assert connections[-1][1].actions == ["commit", "close"]


def test_failed_write_rolls_back_and_closes(fake):
    svc, connections = fake
    Repo.fail = True
    with pytest.raises(AppError):
        svc.write(1, "check_in", m.CheckIn.model_validate(CHECK_IN))
    assert connections[-1][1].actions == ["rollback", "close"]


def test_response_validation_failure_also_rolls_back(fake):
    svc, connections = fake
    original = JOB.pop("phone")
    try:
        with pytest.raises(AppError):
            svc.write(1, "check_in", m.CheckIn.model_validate(CHECK_IN))
    finally:
        JOB["phone"] = original
    assert connections[-1][1].actions == ["rollback", "close"]


@pytest.mark.parametrize(
    "actor,resource", [(1, "customer"), (1, "events"), (3, "claims"), (2, "audit")]
)
def test_forbidden_operations_open_no_business_connection(fake, actor, resource):
    svc, connections = fake
    with pytest.raises(AppError) as caught:
        if resource == "check_in":
            svc.write(actor, resource, m.CheckIn.model_validate(CHECK_IN))
        else:
            svc.read(actor, resource)
    assert caught.value.status == 403
    assert [role for role, _ in connections] == ["DIRECTORY"]
    assert not Repo.calls


@pytest.mark.parametrize(
    "code,status",
    [
        (20301, 403),
        (20302, 409),
        (20303, 404),
        (54, 409),
        (1, 409),
        (2290, 422),
        (12541, 503),
        (20310, 503),
    ],
)
def test_oracle_error_translation(code, status):
    error = oracledb.DatabaseError(
        SimpleNamespace(code=code, full_code=f"ORA-{code}", message="private password")
    )
    result = public_error(error)
    assert result.status == status and "private password" not in result.message


def test_restricted_passwords_never_fall_back_to_owner(monkeypatch):
    with pytest.raises(ValidationError):
        RuntimeSettings(
            _env_file=None, oracle_dsn="x", oracle_user="repair_project", oracle_password="owner"
        )
    settings = RuntimeSettings(
        _env_file=None,
        oracle_dsn="db",
        **{f"rt_{role.lower()}_password": "private" for role in runtime.PROFILES},
    )
    assert "private" not in repr(settings)
    seen = []
    monkeypatch.setattr(runtime, "get_runtime_settings", lambda: settings)
    monkeypatch.setattr(runtime.oracledb, "connect", lambda **kw: seen.append(kw))
    for role in runtime.PROFILES:
        runtime.connect(role)
    assert [row["user"] for row in seen] == list(runtime.PROFILES.values())
    assert all(row["user"] != "repair_project" for row in seen)


def test_commit_failure_rolls_back_and_closes(monkeypatch):
    connection = Connection()
    connection.fail = True
    monkeypatch.setattr(service.runtime, "connect", lambda role: connection)
    with pytest.raises(AppError) as caught:
        with service.session("FRONT_DESK", write=True):
            pass
    assert caught.value.status == 500
    assert connection.actions == ["commit", "rollback", "close"]


@pytest.mark.parametrize(
    "actor,action",
    [
        (1, "prepare_estimate"),
        (1, "inspect"),
        (1, "update_price"),
        (2, "check_in"),
        (2, "prepare_estimate"),
        (2, "update_price"),
        (3, "check_in"),
        (3, "inspect"),
    ],
)
def test_complete_write_denial_matrix(fake, actor, action):
    svc, connections = fake
    with pytest.raises(AppError) as caught:
        svc.write(actor, action, None)
    assert caught.value.status == 403
    assert [role for role, _ in connections] == ["DIRECTORY"]


def test_date_filter_bounds_compare_instants_not_iso_text(fake):
    svc, _ = fake
    # 01:00+06:00 is earlier than 00:00 UTC on the same calendar date.
    # A lexical string comparison would incorrectly reject this interval.
    # An actually reversed pair must be rejected before a business read.
    with pytest.raises(AppError) as caught:
        svc.read(6, "audit", since="2026-12-07T00:00:00+00:00", until="2026-12-07T01:00:00+06:00")
    assert caught.value.status == 422


def test_readiness_rejects_missing_or_invalid_packages(fake, monkeypatch):
    svc, _ = fake
    monkeypatch.setattr(
        Repo, "directory", lambda self, method: [{"compilation_errors": 0, "valid_packages": 14}]
    )
    with pytest.raises(AppError) as caught:
        svc.directory("readiness")
    assert caught.value.status == 503


@pytest.mark.parametrize(
    "action,payload",
    [
        ("check_in", m.CheckIn.model_validate(CHECK_IN)),
        (
            "prepare_estimate",
            m.EstimateCreate(labor_cost="50", parts=[], reason="Manager estimate"),
        ),
        (
            "inspect",
            m.InspectionCreate(
                accidental_damage="N", findings="No impact", reason="Manager inspection"
            ),
        ),
    ],
)
def test_manager_uses_own_restricted_profile_for_all_workflows(fake, action, payload):
    svc, connections = fake
    svc.write(6, action, payload, job_id=1001)
    assert connections[-1][0] == "MANAGER"
    call = next(c for c in Repo.calls if c[1] == action)
    assert call[2][0] == 6
    assert connections[-1][1].actions == ["commit", "close"]
    assert svc.access(6)["permissions"] == {
        "check_in": True,
        "estimate": True,
        "inspect": True,
        "records": True,
        "price": True,
    }
