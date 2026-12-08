"""Role resolution, restricted sessions, atomic transactions and response models."""

import json
from contextlib import contextmanager
from datetime import datetime, time

from backend.core.errors import AppError, public_error
from backend.database import runtime
from backend.database.repository import Repository
from backend.schemas import models as m

READ_ROLES = {
    "customers": {"FRONT_DESK", "MANAGER"},
    "customer": {"MANAGER"},
    "devices": {"FRONT_DESK", "MANAGER"},
    "parts": set(runtime.PROFILES) - {"DIRECTORY"},
    "jobs": {"SUPERVISOR", "INSPECTOR", "MANAGER"},
    "job": set(runtime.PROFILES) - {"DIRECTORY"},
    "assigned_parts": {"SUPERVISOR", "INSPECTOR", "MANAGER"},
    "estimate": {"SUPERVISOR", "INSPECTOR", "MANAGER"},
    "inspections": {"INSPECTOR", "MANAGER"},
    "claims": {"INSPECTOR", "MANAGER"},
    "claim": {"INSPECTOR", "MANAGER"},
    "events": {"MANAGER"},
    "event": {"MANAGER"},
    "audit": {"MANAGER"},
    "catalog_audit": {"SUPERVISOR", "MANAGER"},
}
WRITE_ROLES = {
    "check_in": {"FRONT_DESK", "MANAGER"},
    "prepare_estimate": {"SUPERVISOR", "MANAGER"},
    "inspect": {"INSPECTOR", "MANAGER"},
    "update_price": {"SUPERVISOR", "MANAGER"},
}
MODELS = {
    "customers": m.Customer,
    "customer": m.Customer,
    "devices": m.Device,
    "parts": m.Part,
    "jobs": m.Job,
    "job": m.Job,
    "assigned_parts": m.AssignedPart,
    "inspections": m.Inspection,
    "claims": m.Claim,
    "claim": m.ClaimDetails,
    "events": m.Event,
    "event": m.EventDetails,
    "audit": m.Audit,
    "catalog_audit": m.Audit,
    "estimate": m.Estimate,
}


@contextmanager
def session(role, write=False):
    connection = None
    try:
        connection = runtime.connect(role)
        if not write:
            with connection.cursor() as cursor:
                cursor.execute("SET TRANSACTION READ ONLY")
        yield Repository(connection, role)
        if write:
            connection.commit()
    except Exception as error:
        if connection is not None:
            try:
                connection.rollback()
            except Exception:
                pass
        raise public_error(error) from None
    finally:
        if connection is not None:
            try:
                connection.close()
            except Exception:
                pass


def one(rows, label="Record"):
    if not rows:
        raise AppError(404, f"{label} not found.")
    return rows[0]


def oracle_date(value):
    return datetime.combine(value, time()) if value else None


class RepairService:
    def directory(self, method="list_staff"):
        with session("DIRECTORY") as repo:
            rows = repo.directory(method)
            if method == "readiness" and (
                not rows or rows[0]["compilation_errors"] or rows[0]["valid_packages"] != 16
            ):
                raise AppError(503, "The RepairTrace role packages are not ready.")
            return rows

    def actor(self, actor_id):
        for person in self.directory():
            if person["staff_id"] == actor_id:
                return m.Staff.model_validate(person)
        raise AppError(403, "Unknown acting staff member.")

    def access(self, actor_id):
        person = self.actor(actor_id)
        role = person.staff_role
        return {
            "staff": person.model_dump(),
            "permissions": {
                "check_in": role in {"FRONT_DESK", "MANAGER"},
                "estimate": role in {"SUPERVISOR", "MANAGER"},
                "inspect": role in {"INSPECTOR", "MANAGER"},
                "records": role == "MANAGER",
                "price": role in {"SUPERVISOR", "MANAGER"},
            },
        }

    def read(self, actor_id, resource, **filters):
        role = self.actor(actor_id).staff_role
        if role not in READ_ROLES.get(resource, set()):
            raise AppError(403, "You do not have permission to access this section.")
        since, until = filters.get("since"), filters.get("until")
        if since and until and datetime.fromisoformat(since) >= datetime.fromisoformat(until):
            raise AppError(422, "The start time must precede the end time.")
        with session(role) as repo:
            rows = repo.read(actor_id, resource, **filters)
            if resource == "claim" and rows:
                rows[0]["parts"] = repo.read(
                    actor_id, "decision_parts", claim_id=filters["claim_id"]
                )
            if resource == "event" and rows:
                rows[0]["audit"] = repo.read(actor_id, "audit", event_id=filters["event_id"])
            if resource == "estimate":
                if not rows:
                    return None
                rows[0]["parts"] = repo.read(actor_id, "estimate_parts", job_id=filters["job_id"])
            if resource in {"job", "claim", "customer", "event", "estimate"}:
                return MODELS[resource].model_validate(one(rows))
            return [MODELS[resource].model_validate(row) for row in rows]

    def write(self, actor_id, action, payload, *, job_id=None, part_id=None):
        role = self.actor(actor_id).staff_role
        if role not in WRITE_ROLES.get(action, set()):
            raise AppError(403, "You do not have permission for this change.")
        with session(role, write=True) as repo:
            if action == "check_in":
                customer, device = payload.customer, payload.device
                args = [
                    actor_id,
                    payload.reason,
                    payload.customer_id,
                    customer.customer_name if customer else None,
                    customer.phone if customer else None,
                    payload.device_id,
                    device.serial_number if device else None,
                    device.device_model if device else None,
                    oracle_date(device.purchase_date) if device else None,
                    oracle_date(device.warranty_expiry) if device else None,
                    oracle_date(payload.intake_date),
                    payload.fault_description,
                ]
                job_id = int(repo.write(action, args, output=True))
            elif action == "prepare_estimate":
                repo.write(
                    action,
                    [
                        actor_id,
                        job_id,
                        payload.labor_cost,
                        json.dumps([p.model_dump() for p in payload.parts]),
                        payload.reason,
                    ],
                )
            elif action == "inspect":
                repo.write(
                    action,
                    [actor_id, job_id, payload.accidental_damage, payload.findings, payload.reason],
                )
            elif action == "update_price":
                repo.write(action, [actor_id, part_id, payload.catalog_price, payload.reason])
                rows = repo.read(actor_id, "parts", search=str(part_id))
                return m.Part.model_validate(
                    one([r for r in rows if r["part_id"] == part_id], "Part")
                )
            # The refreshed record is read before commit; serialization/model failures
            # therefore roll back the entire write, including all related audit rows.
            return m.Job.model_validate(one(repo.read(actor_id, "job", job_id=job_id), "Repair"))


def get_service():
    return RepairService()
