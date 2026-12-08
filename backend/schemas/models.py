"""HTTP contracts mirror existing Oracle columns; money stays decimal."""

from datetime import date
from decimal import Decimal
from typing import Annotated, Any, Literal

from pydantic import AwareDatetime, BaseModel, ConfigDict, Field, StringConstraints, model_validator

Id = Annotated[int, Field(gt=0, strict=True)]
Money = Annotated[Decimal, Field(ge=0, max_digits=12, decimal_places=2, allow_inf_nan=False)]
Reason = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=500)]
Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)]
Quantity = Annotated[int, Field(strict=True, ge=1, le=999999)]


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class Action(Input):
    reason: Reason


class CustomerCreate(Input):
    customer_name: Name
    phone: Annotated[str, StringConstraints(min_length=1, max_length=30)]


class DeviceDraft(Input):
    serial_number: Annotated[str, StringConstraints(min_length=1, max_length=80)]
    device_model: Name
    purchase_date: date
    warranty_expiry: date

    @model_validator(mode="after")
    def valid_dates(self):
        if self.warranty_expiry < self.purchase_date:
            raise ValueError("Warranty expiry must be on or after purchase.")
        return self


class CheckIn(Action):
    customer_id: Id | None = None
    customer: CustomerCreate | None = None
    device_id: Id | None = None
    device: DeviceDraft | None = None
    intake_date: date
    fault_description: Annotated[str, StringConstraints(min_length=1, max_length=500)]

    @model_validator(mode="after")
    def exactly_one_source(self):
        if (self.customer_id is None) == (self.customer is None):
            raise ValueError("Choose either an existing customer or a new customer.")
        if (self.device_id is None) == (self.device is None):
            raise ValueError("Choose either an existing device or a new device.")
        if self.customer is not None and self.device_id is not None:
            raise ValueError("A new customer needs a new device.")
        if self.device and self.intake_date < self.device.purchase_date:
            raise ValueError("Intake cannot precede purchase.")
        return self


class EstimateLine(Input):
    part_id: Id
    quantity: Quantity


class EstimateCreate(Action):
    labor_cost: Money
    parts: Annotated[list[EstimateLine], Field(max_length=100)] = []

    @model_validator(mode="after")
    def unique_parts(self):
        if len({line.part_id for line in self.parts}) != len(self.parts):
            raise ValueError("Each part can appear only once in the estimate.")
        return self


class InspectionCreate(Action):
    accidental_damage: Literal["Y", "N"]
    findings: Annotated[str, StringConstraints(min_length=1, max_length=1000)]


class PriceChange(Action):
    catalog_price: Money


class Staff(BaseModel):
    staff_id: int
    staff_name: str
    staff_role: str


class Customer(BaseModel):
    customer_id: int
    customer_name: str
    phone: str


class Device(BaseModel):
    device_id: int
    customer_id: int
    serial_number: str
    device_model: str
    purchase_date: date
    warranty_expiry: date


class Part(BaseModel):
    part_id: int
    part_name: str
    catalog_price: Decimal


class AssignedPart(BaseModel):
    repair_part_id: int
    job_id: int
    part_id: int
    part_name: str
    quantity: int
    unit_price: Decimal
    catalog_price: Decimal
    line_cost: Decimal


class Inspection(BaseModel):
    inspection_id: int
    job_id: int
    revision_no: int
    accidental_damage: str
    findings: str
    inspected_by: int
    staff_name: str
    inspected_at: AwareDatetime


class Claim(BaseModel):
    claim_id: int
    job_id: int
    inspection_id: int
    event_id: int
    decision: str
    justification: str
    rule_version: str
    intake_date_used: date
    purchase_date_used: date
    warranty_expiry_used: date
    accidental_damage_used: str
    labor_cost_used: Decimal
    parts_cost_used: Decimal
    customer_charge: Decimal
    evaluated_at: AwareDatetime


class DecisionPart(BaseModel):
    claim_id: int
    repair_part_id: int
    part_id: int
    part_name_used: str
    quantity_used: int
    unit_price_used: Decimal


class ClaimDetails(Claim):
    parts: list[DecisionPart]


class Job(BaseModel):
    job_id: int
    device_id: int
    intake_date: date
    fault_description: str
    labor_cost: Decimal
    parts_cost: Decimal
    customer_charge: Decimal | None
    customer_id: int
    customer_name: str
    serial_number: str
    device_model: str
    phone: str
    purchase_date: date
    warranty_expiry: date
    stage: Literal["AWAITING_ESTIMATE", "AWAITING_INSPECTION", "EVALUATED"]
    estimate_id: int | None
    registered_by: int | None
    registration_event_id: int | None
    registered_by_name: str | None = None


class JobDetails(Job):
    customer: Customer
    device: Device
    latest_claim: Claim | None


class Event(BaseModel):
    event_id: int
    staff_id: int
    staff_name: str
    db_user: str
    event_time: AwareDatetime
    reason: str


class Audit(BaseModel):
    audit_id: int
    event_id: int
    table_name: str
    row_key: str
    operation_type: str
    changed_at: AwareDatetime
    old_data: dict[str, Any] | None
    new_data: dict[str, Any] | None
    staff_id: int
    staff_name: str
    reason: str


class EventDetails(Event):
    audit: list[Audit]


class Health(BaseModel):
    status: str


class PackageStatus(BaseModel):
    name: str
    type: str
    status: str


class DatabaseHealth(BaseModel):
    user: str
    container: str
    product: str
    version: str
    packages: list[PackageStatus]


class EstimatePart(BaseModel):
    estimate_id: int
    part_id: int
    part_name_used: str
    quantity_used: int
    unit_price_used: Decimal


class Estimate(BaseModel):
    estimate_id: int
    job_id: int
    prepared_by: int | None
    staff_name: str | None
    event_id: int
    prepared_at: AwareDatetime
    labor_cost: Decimal
    parts_cost: Decimal
    estimate_total: Decimal
    notes: str
    source_claim_id: int | None
    parts: list[EstimatePart] = []


class Permissions(BaseModel):
    check_in: bool
    estimate: bool
    inspect: bool
    records: bool
    price: bool


class Access(BaseModel):
    staff: Staff
    permissions: Permissions


class RuntimeHealth(BaseModel):
    connected_user: str
    container_name: str
    compilation_errors: int
    valid_packages: int
