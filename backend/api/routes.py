"""Explicit atomic writes and role-checked reads. Staff roles come from Oracle."""

from datetime import date, datetime
from decimal import Decimal
from typing import Annotated

from fastapi import APIRouter, Depends, Header, Path, Query
from fastapi.responses import JSONResponse
from pydantic import AwareDatetime, BaseModel

from backend.database.service import get_service
from backend.schemas import models as m

router = APIRouter()
Actor = Annotated[int, Header(alias="X-Staff-Id", gt=0)]
Key = Annotated[int, Path(gt=0)]
Service = Annotated[object, Depends(get_service)]


def wire(value):
    if isinstance(value, BaseModel):
        return value.model_dump(mode="json")
    if isinstance(value, Decimal):
        return format(value, "f")
    if isinstance(value, (datetime, date)):
        return value.isoformat()
    if isinstance(value, dict):
        return {k: wire(v) for k, v in value.items()}
    if isinstance(value, list):
        return [wire(v) for v in value]
    return value


def reply(value, status=200):
    return JSONResponse(wire(value), status_code=status)


@router.get("/health", response_model=m.Health)
def health():
    return {"status": "ok"}


@router.get("/health/db", response_model=list[m.RuntimeHealth])
def database_health(service: Service):
    return reply(service.directory("readiness"))


@router.get("/staff", response_model=list[m.Staff])
def staff(service: Service):
    return service.directory()


@router.get("/access", response_model=m.Access)
def access(actor: Actor, service: Service):
    return reply(service.access(actor))


@router.get("/customers", response_model=list[m.Customer])
def customers(actor: Actor, service: Service, search: str = Query("", max_length=100)):
    return reply(service.read(actor, "customers", search=search))


@router.get("/customers/{id}", response_model=m.Customer)
def customer(id: Key, actor: Actor, service: Service):
    return reply(service.read(actor, "customer", customer_id=id))


@router.get("/devices", response_model=list[m.Device])
def devices(actor: Actor, service: Service, customer_id: int = Query(gt=0)):
    return reply(service.read(actor, "devices", customer_id=customer_id))


@router.get("/jobs", response_model=list[m.Job])
def jobs(
    actor: Actor,
    service: Service,
    search: str = Query("", max_length=100),
    customer_id: int | None = Query(None, gt=0),
    stage: str | None = Query(None, pattern="^(AWAITING_ESTIMATE|AWAITING_INSPECTION|EVALUATED)$"),
):
    return reply(service.read(actor, "jobs", search=search, customer_id=customer_id, stage=stage))


@router.get("/jobs/{id}", response_model=m.Job)
def job(id: Key, actor: Actor, service: Service):
    return reply(service.read(actor, "job", job_id=id))


@router.post("/check-ins", response_model=m.Job, status_code=201)
def check_in(payload: m.CheckIn, actor: Actor, service: Service):
    return reply(service.write(actor, "check_in", payload), 201)


@router.post("/jobs/{id}/estimate", response_model=m.Job)
def prepare(id: Key, payload: m.EstimateCreate, actor: Actor, service: Service):
    return reply(service.write(actor, "prepare_estimate", payload, job_id=id))


@router.post("/jobs/{id}/inspections", response_model=m.Job)
def inspect(id: Key, payload: m.InspectionCreate, actor: Actor, service: Service):
    return reply(service.write(actor, "inspect", payload, job_id=id))


@router.patch("/parts/{id}/price", response_model=m.Part)
def price(id: Key, payload: m.PriceChange, actor: Actor, service: Service):
    return reply(service.write(actor, "update_price", payload, part_id=id))


@router.get("/parts", response_model=list[m.Part])
def parts(actor: Actor, service: Service, search: str = Query("", max_length=100)):
    return reply(service.read(actor, "parts", search=search))


@router.get("/parts/history", response_model=list[m.Audit])
def catalog_history(actor: Actor, service: Service):
    return reply(service.read(actor, "catalog_audit"))


@router.get("/jobs/{id}/estimate", response_model=m.Estimate | None)
def estimate(id: Key, actor: Actor, service: Service):
    return reply(service.read(actor, "estimate", job_id=id))


@router.get("/jobs/{id}/parts", response_model=list[m.AssignedPart])
def assigned_parts(id: Key, actor: Actor, service: Service):
    return reply(service.read(actor, "assigned_parts", job_id=id))


@router.get("/jobs/{id}/inspections", response_model=list[m.Inspection])
def inspections(id: Key, actor: Actor, service: Service):
    return reply(service.read(actor, "inspections", job_id=id))


@router.get("/jobs/{id}/claims", response_model=list[m.Claim])
def claims(id: Key, actor: Actor, service: Service):
    return reply(service.read(actor, "claims", job_id=id))


@router.get("/claims/{id}", response_model=m.ClaimDetails)
def claim(id: Key, actor: Actor, service: Service):
    return reply(service.read(actor, "claim", claim_id=id))


@router.get("/jobs/{id}/events", response_model=list[m.Event])
def events(id: Key, actor: Actor, service: Service):
    return reply(service.read(actor, "events", job_id=id))


@router.get("/events/{id}", response_model=m.EventDetails)
def event(id: Key, actor: Actor, service: Service):
    return reply(service.read(actor, "event", event_id=id))


@router.get("/audit", response_model=list[m.Audit])
def audit(
    actor: Actor,
    service: Service,
    job_id: int | None = Query(None, gt=0),
    staff_id: int | None = Query(None, gt=0),
    table_name: str | None = Query(
        None,
        pattern="^(CUSTOMERS|DEVICES|REPAIR_JOBS|INSPECTIONS|PARTS|REPAIR_PARTS|WARRANTY_CLAIMS|DECISION_PARTS|REPAIR_WORKFLOW|REPAIR_ESTIMATES|ESTIMATE_PARTS)$",
    ),
    since: AwareDatetime | None = None,
    until: AwareDatetime | None = None,
):
    # Six fractional digits match the Oracle format; upper bound is exclusive.
    return reply(
        service.read(
            actor,
            "audit",
            job_id=job_id,
            staff_id=staff_id,
            table_name=table_name,
            since=since.isoformat(timespec="microseconds") if since else None,
            until=until.isoformat(timespec="microseconds") if until else None,
        )
    )
