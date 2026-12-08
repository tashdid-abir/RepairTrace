from copy import deepcopy

import pytest
from fastapi.testclient import TestClient

from backend.core.errors import AppError
from backend.database.service import get_service
from backend.main import app
from backend.schemas import models as m
from tests.sample_data import AUDIT, CHECK_IN, CLAIM, CUSTOMER, DEVICE, EVENT, JOB, PART, PEOPLE


class FakeService:
    def __init__(self):
        self.calls = []
        self.failure = None

    def directory(self, method="list_staff"):
        return (
            PEOPLE
            if method == "list_staff"
            else [
                {
                    "connected_user": "RT_DIRECTORY",
                    "container_name": "XEPDB1",
                    "compilation_errors": 0,
                }
            ]
        )

    def access(self, actor):
        return {"staff": PEOPLE[actor - 1], "permissions": {}}

    def read(self, actor, resource, **filters):
        self.calls.append((actor, resource, filters))
        if self.failure:
            raise self.failure
        data = {
            "customers": [CUSTOMER],
            "customer": CUSTOMER,
            "devices": [DEVICE],
            "jobs": [JOB],
            "job": m.Job.model_validate(JOB),
            "parts": [PART],
            "claims": [CLAIM],
            "claim": {**CLAIM, "parts": []},
            "events": [EVENT],
            "event": {**EVENT, "audit": [AUDIT]},
            "audit": [AUDIT],
            "catalog_audit": [AUDIT],
            "estimate": None,
            "assigned_parts": [],
            "inspections": [],
        }
        return deepcopy(data[resource])

    def write(self, actor, action, payload, **ids):
        self.calls.append((actor, action, payload.model_dump(), ids))
        if self.failure:
            raise self.failure
        return (
            m.Part.model_validate(PART) if action == "update_price" else m.Job.model_validate(JOB)
        )


@pytest.fixture
def api():
    service = FakeService()
    app.dependency_overrides[get_service] = lambda: service
    with TestClient(app, raise_server_exceptions=False) as client:
        yield client, service
    app.dependency_overrides.clear()


@pytest.mark.parametrize(
    "path",
    [
        "/customers",
        "/devices?customer_id=101",
        "/jobs",
        "/jobs/1001",
        "/jobs/1001/parts",
        "/jobs/1001/estimate",
        "/jobs/1001/inspections",
        "/jobs/1001/claims",
        "/jobs/1001/events",
        "/claims/4",
        "/events/13",
        "/audit",
        "/parts",
        "/parts/history",
        "/customers/101",
    ],
)
def test_read_routes_propagate_staff_header(api, path):
    client, service = api
    response = client.get(path, headers={"X-Staff-Id": "6"})
    assert response.status_code == 200, response.text
    assert service.calls[-1][0] == 6


def test_health_and_directory_need_no_actor(api):
    client, _ = api
    for path in ["/health", "/health/db", "/staff"]:
        assert client.get(path).status_code == 200
    assert client.get("/jobs").status_code == 422


@pytest.mark.parametrize(
    "path,payload,method,status",
    [
        ("/check-ins", CHECK_IN, "post", 201),
        (
            "/jobs/1001/estimate",
            {
                "labor_cost": "123.45",
                "parts": [{"part_id": 301, "quantity": 2}],
                "reason": "Estimate",
            },
            "post",
            200,
        ),
        (
            "/jobs/1001/inspections",
            {"accidental_damage": "N", "findings": "No damage", "reason": "Inspection"},
            "post",
            200,
        ),
        ("/parts/301/price", {"catalog_price": "800.25", "reason": "Price revision"}, "patch", 200),
    ],
)
def test_only_atomic_write_routes(api, path, payload, method, status):
    client, service = api
    response = getattr(client, method)(path, json=payload, headers={"X-Staff-Id": "3"})
    assert response.status_code == status, response.text
    assert len(service.calls) == 1


@pytest.mark.parametrize(
    "payload",
    [
        {**CHECK_IN, "customer_id": 101},
        {**CHECK_IN, "customer": None},
        {**CHECK_IN, "device": None},
        {**CHECK_IN, "staff_role": "MANAGER"},
        {**CHECK_IN, "reason": " "},
        {**CHECK_IN, "customer": {"customer_name": "X" * 101, "phone": "1"}},
    ],
)
def test_invalid_checkin_never_reaches_service(api, payload):
    client, service = api
    assert client.post("/check-ins", json=payload, headers={"X-Staff-Id": "1"}).status_code == 422
    assert not service.calls


@pytest.mark.parametrize("quantity", [0, -1, 1.5, "1", True, 1000000])
def test_quantity_boundaries(api, quantity):
    client, service = api
    response = client.post(
        "/jobs/1/estimate",
        headers={"X-Staff-Id": "3"},
        json={
            "labor_cost": "1",
            "parts": [{"part_id": 301, "quantity": quantity}],
            "reason": "Estimate",
        },
    )
    assert response.status_code == 422
    assert not service.calls


def test_money_null_and_dates_are_exact(api):
    client, _ = api
    row = client.get("/jobs/1001", headers={"X-Staff-Id": "6"}).json()
    assert row["labor_cost"] == "1700.10"
    assert row["customer_charge"] is None
    assert row["intake_date"] == "2026-11-20"
    claim = client.get("/claims/4", headers={"X-Staff-Id": "6"}).json()
    assert claim["evaluated_at"].endswith("+00:00")
    assert claim["customer_charge"] == "0.00"


def test_readable_403_and_unexpected_errors_hide_details(api):
    client, service = api
    service.failure = AppError(403, "You do not have permission.")
    assert client.get("/jobs", headers={"X-Staff-Id": "1"}).status_code == 403
    service.failure = RuntimeError("private-password")
    response = client.get("/jobs", headers={"X-Staff-Id": "1"})
    assert response.status_code == 500 and "private-password" not in response.text


def test_filter_validation_and_timezone_precision(api):
    client, service = api
    assert client.get("/audit?table_name=staff", headers={"X-Staff-Id": "6"}).status_code == 422
    assert (
        client.get("/audit?since=2026-11-20T00:00:00", headers={"X-Staff-Id": "6"}).status_code
        == 422
    )
    client.get("/audit?since=2026-11-20T00:00:00%2B06:00", headers={"X-Staff-Id": "6"})
    assert service.calls[-1][2]["since"] == "2026-11-20T00:00:00.000000+06:00"


@pytest.mark.parametrize(
    "path,method",
    [
        ("/customers", "post"),
        ("/devices", "post"),
        ("/jobs", "post"),
        ("/jobs/1/labor", "patch"),
        ("/jobs/1/evaluate", "post"),
        ("/jobs/1/parts/301", "put"),
    ],
)
def test_old_nonatomic_write_paths_are_absent(api, path, method):
    client, service = api
    assert getattr(client, method)(path, json={}, headers={"X-Staff-Id": "1"}).status_code in {
        404,
        405,
    }
    assert not service.calls
