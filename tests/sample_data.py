from datetime import datetime, timezone
from decimal import Decimal

STAMP = datetime(2026, 12, 7, 10, tzinfo=timezone.utc)
CUSTOMER = dict(customer_id=101, customer_name="Amina", phone="DEMO-101")
DEVICE = dict(
    device_id=201,
    customer_id=101,
    serial_number="DEMO-SN-201",
    device_model="Phone A",
    purchase_date=datetime(2026, 1, 10),
    warranty_expiry=datetime(2027, 1, 10),
)
JOB = dict(
    job_id=1001,
    device_id=201,
    intake_date=datetime(2026, 11, 20),
    fault_description="Screen fails",
    labor_cost=Decimal("1700.10"),
    parts_cost=Decimal("2500.20"),
    customer_charge=None,
    customer_id=101,
    customer_name="Amina",
    serial_number="DEMO-SN-201",
    device_model="Phone A",
)
CLAIM = dict(
    claim_id=4,
    job_id=1001,
    inspection_id=4,
    event_id=13,
    decision="APPROVED",
    justification="Within warranty, no accidental damage.",
    rule_version="WARRANTY_V1",
    intake_date_used=datetime(2026, 11, 20),
    purchase_date_used=datetime(2026, 1, 10),
    warranty_expiry_used=datetime(2027, 1, 10),
    accidental_damage_used="N",
    labor_cost_used=Decimal("1700.10"),
    parts_cost_used=Decimal("2500.20"),
    customer_charge=Decimal("0.00"),
    evaluated_at=STAMP,
)
DECISION_PART = dict(
    claim_id=4,
    repair_part_id=1,
    part_id=301,
    part_name_used="Display assembly",
    quantity_used=1,
    unit_price_used=Decimal("2500.20"),
)
PART = dict(part_id=301, part_name="Display assembly", catalog_price=Decimal("2500.20"))
STAFF = dict(staff_id=1, staff_name="Sadia", staff_role="SERVICE_ADVISOR")
AUDIT = dict(
    audit_id=25,
    event_id=13,
    table_name="PARTS",
    row_key="399",
    operation_type="UPDATE",
    changed_at=STAMP,
    old_data={"catalog_price": Decimal("450.00")},
    new_data={"catalog_price": Decimal("500.00")},
    staff_id=1,
    staff_name="Sadia",
    reason="Correction",
)
EVENT = dict(
    event_id=13,
    staff_id=1,
    staff_name="Sadia",
    db_user="REPAIR_PROJECT",
    event_time=STAMP,
    reason="Correction",
)


def details():
    return {**JOB, "customer": CUSTOMER, "device": DEVICE, "latest_claim": None}


ASSIGNED = dict(
    repair_part_id=1,
    job_id=1001,
    part_id=301,
    part_name="Display assembly",
    quantity=1,
    unit_price=Decimal("2500.20"),
    catalog_price=Decimal("2500.20"),
    line_cost=Decimal("2500.20"),
)

JOB.update(
    phone=CUSTOMER["phone"],
    purchase_date=DEVICE["purchase_date"],
    warranty_expiry=DEVICE["warranty_expiry"],
    stage="AWAITING_ESTIMATE",
    estimate_id=None,
    registered_by=1,
    registration_event_id=13,
)
STAFF["staff_role"] = "FRONT_DESK"
PEOPLE = [
    STAFF,
    dict(staff_id=2, staff_name="Tanvir", staff_role="INSPECTOR"),
    dict(staff_id=3, staff_name="Farhana", staff_role="SUPERVISOR"),
    dict(staff_id=4, staff_name="Nafisa", staff_role="FRONT_DESK"),
    dict(staff_id=5, staff_name="Rayan", staff_role="FRONT_DESK"),
    dict(staff_id=6, staff_name="Mahmud", staff_role="MANAGER"),
]
ESTIMATE = dict(
    estimate_id=1,
    job_id=1001,
    prepared_by=3,
    staff_name="Farhana",
    event_id=13,
    prepared_at=STAMP,
    labor_cost=Decimal("1700.10"),
    parts_cost=Decimal("2500.20"),
    estimate_total=Decimal("4200.30"),
    notes="Replace the display",
    source_claim_id=None,
    parts=[],
)
CHECK_IN = dict(
    customer=dict(customer_name="Amina", phone="DEMO-101"),
    device=dict(
        serial_number="NEW-ONE",
        device_model="Phone",
        purchase_date="2026-01-10",
        warranty_expiry="2027-01-10",
    ),
    intake_date="2026-11-20",
    fault_description="Screen fails",
    reason="Walk-in repair",
)
