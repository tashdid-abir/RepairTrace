"""Only allowlisted definer-rights RPCs; no owner-table SQL in web requests."""

import json
from datetime import date, datetime
from decimal import Decimal

import oracledb

MONEY_COLUMNS = {
    "labor_cost",
    "parts_cost",
    "customer_charge",
    "catalog_price",
    "unit_price",
    "line_cost",
    "labor_cost_used",
    "parts_cost_used",
    "unit_price_used",
    "estimate_total",
}
ROLES = {"FRONT_DESK", "SUPERVISOR", "INSPECTOR", "MANAGER"}
READS = {
    "customers",
    "customer",
    "devices",
    "parts",
    "jobs",
    "job",
    "assigned_parts",
    "estimate",
    "estimate_parts",
    "inspections",
    "claims",
    "claim",
    "decision_parts",
    "events",
    "event",
    "audit",
    "catalog_audit",
}
METHODS = {
    "FRONT_DESK": {"check_in"},
    "SUPERVISOR": {"prepare_estimate", "update_price"},
    "INSPECTOR": {"inspect"},
    "MANAGER": {"check_in", "prepare_estimate", "inspect", "update_price"},
}


def number_handler(cursor, metadata):
    if metadata.type_code is oracledb.DB_TYPE_NUMBER:
        return cursor.var(Decimal, arraysize=cursor.arraysize)


def json_default(value):
    if isinstance(value, (datetime, date)):
        return value.isoformat()
    if isinstance(value, Decimal):
        return str(value)
    raise TypeError("Unsupported JSON value")


class Repository:
    def __init__(self, connection, role):
        if role not in ROLES | {"DIRECTORY"}:
            raise ValueError("Unknown database profile")
        self.connection = connection
        self.role = role
        self.package = f"repair_project.rt_{role.lower()}_api"

    def rows(self, method, args=()):
        with self.connection.cursor() as cursor, self.connection.cursor() as result:
            cursor.outputtypehandler = number_handler
            result.outputtypehandler = number_handler
            cursor.callproc(f"{self.package}.{method}", [*args, result])
            names = [column[0].lower() for column in result.description]
            rows = []
            for values in result.fetchall():
                row = dict(zip(names, values, strict=True))
                for name, value in row.items():
                    if name in {"old_data", "new_data"} and value is not None:
                        text = value.read() if hasattr(value, "read") else value
                        row[name] = (
                            text
                            if isinstance(text, dict)
                            else json.loads(text, parse_float=Decimal)
                        )
                    elif isinstance(value, Decimal) and name not in MONEY_COLUMNS:
                        row[name] = int(value) if value == value.to_integral_value() else value
                rows.append(row)
            return rows

    def directory(self, method):
        if self.role != "DIRECTORY" or method not in {"list_staff", "readiness"}:
            raise ValueError("Unsupported directory call")
        return self.rows(method)

    def read(self, actor, resource, **filters):
        if self.role not in ROLES or resource not in READS:
            raise ValueError("Unsupported resource")
        return self.rows(
            "read_result", [actor, resource, json.dumps(filters, default=json_default)]
        )

    def write(self, method, args, output=False):
        if method not in METHODS.get(self.role, set()):
            raise ValueError("Unsupported role operation")
        with self.connection.cursor() as cursor:
            result = cursor.var(int) if output else None
            cursor.callproc(f"{self.package}.{method}", [*args, result] if output else list(args))
            return result.getvalue() if output else None
