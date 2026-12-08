"""Stable public errors; never send raw Oracle messages or settings to the UI."""

import oracledb
from pydantic import ValidationError


class AppError(Exception):
    def __init__(self, status: int, message: str):
        super().__init__(message)
        self.status = status
        self.message = message


def public_error(error: Exception) -> AppError:
    if isinstance(error, AppError):
        return error
    if isinstance(error, ValidationError) and error.title in {"Settings", "RuntimeSettings"}:
        return AppError(
            503,
            "Database settings are missing or invalid. Check ORACLE_DSN and all five RT_*_PASSWORD entries in the backend .env.",
        )
    if isinstance(error, oracledb.Error):
        detail = error.args[0] if error.args else None
        code = getattr(detail, "code", None)
        full_code = getattr(detail, "full_code", "")
        if code == 20301:
            return AppError(403, "You do not have permission for this operation.")
        if code == 20302:
            return AppError(
                409,
                "The repair stage or selected device conflicts with this change. Refresh and check it.",
            )
        if code == 20310:
            return AppError(503, "The RepairTrace database upgrade is not ready.")
        if code in {20303, 1403, 2291, 20016, 20019}:
            return AppError(
                404, "A referenced customer, device, repair, staff member, or part was not found."
            )
        if code == 1:
            return AppError(
                409, "That record already exists. Device serial numbers must be unique."
            )
        if code in {54, 60, 30006}:
            return AppError(409, "Another change is using this record. Refresh and try again.")
        if code == 20010:
            return AppError(409, "Record an inspection before evaluating the warranty.")
        if code in {20001, 20003, 20005, 20006}:
            return AppError(409, "This change conflicts with the protected event or history rules.")
        if code in {
            1400,
            1438,
            2290,
            12899,
            20002,
            20011,
            20012,
            20013,
            20014,
            20015,
            20017,
            20018,
        }:
            return AppError(
                422,
                "The supplied values violate a database rule. Check dates, costs, and quantities.",
            )
        if code in {
            942,
            1017,
            1031,
            12170,
            12514,
            12541,
            3113,
            3114,
            4063,
            4065,
            4068,
            6550,
        } or full_code.startswith("DPY-"):
            return AppError(
                503,
                "Oracle is unavailable or the project installation is not ready. Check the backend connection.",
            )
    return AppError(
        500, "The operation could not be completed. Refresh the record before trying again."
    )
