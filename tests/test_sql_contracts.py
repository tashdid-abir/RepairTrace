"""Offline security/transaction regression checks, not Oracle compilation tests."""

import re
from pathlib import Path

SQL = Path(__file__).resolve().parents[1] / "sql"


def test_runtime_grants_expose_only_corresponding_role_packages():
    text = (SQL / "12_create_runtime_accounts.sql").read_text(encoding="utf-8")
    grants = re.findall(r"GRANT EXECUTE ON (\S+) TO (\S+);", text, flags=re.I)
    assert len(grants) == 5
    for package, account in grants:
        assert package.lower() == f"repair_project.{account.lower()}_api"
    assert not re.search(r"GRANT (SELECT|INSERT|UPDATE|DELETE|DBA|CONNECT|RESOURCE)\b", text, re.I)
    assert "repair_project.repair_api TO" not in text
    # Oracle treats '' as NULL, so an empty LIKE escape breaks verification
    # after account creation has already committed.
    assert "ESCAPE ''" not in text


def test_atomic_operations_use_savepoints_without_committing():
    text = (SQL / "10_repair_workflows.sql").read_text(encoding="utf-8")
    body = text.split("CREATE OR REPLACE PACKAGE BODY repair_workflow_api", 1)[1]
    body = body.split("END repair_workflow_api;", 1)[0]
    assert body.count("SAVEPOINT workflow_action;") == 3
    assert body.count("ROLLBACK TO workflow_action;") == 3
    assert not re.search(r"\bCOMMIT\s*;", body, re.I)
    for role in ("FRONT_DESK", "SUPERVISOR", "INSPECTOR"):
        assert re.search(
            rf"SAVEPOINT workflow_action;\s+repair_access.require_actor\(p_actor,'{role}'\)", body
        )
    assert text.index("@@10_workflow_audit_triggers.sql") < text.index("03. IMPORT EXISTING")


def test_definer_wrappers_have_no_generic_dynamic_sql_or_other_role_forwarding():
    text = (SQL / "11_staff_role_apis.sql").read_text(encoding="utf-8")
    assert "EXECUTE IMMEDIATE" not in text.upper()
    assert len(re.findall(r"^CREATE OR REPLACE PACKAGE \w+ AUTHID DEFINER$", text, re.M)) == 6
    for role in ("FRONT_DESK", "SUPERVISOR", "INSPECTOR", "MANAGER"):
        assert f"repair_read_api.read_result(p_actor,'{role}'" in text
    access = (SQL / "10_repair_workflows.sql").read_text(encoding="utf-8")
    assert "SYS_CONTEXT('USERENV','SESSION_USER')<>'RT_'||p_role" in access


def test_manager_update_replaces_only_packages_and_checks_the_real_session():
    text = (SQL / "15_update_manager_access.sql").read_text(encoding="utf-8")
    assert "v_role='MANAGER' AND SYS_CONTEXT('USERENV','SESSION_USER')='RT_MANAGER'" in text
    assert not re.search(r"\b(CREATE TABLE|DROP TABLE|DELETE FROM|GRANT|INSERT INTO)\b", text, re.I)
    for method in ("check_in", "prepare_estimate", "inspect", "update_price"):
        assert f"PROCEDURE {method}(" in text
    assert "AUTHID DEFINER" in text
