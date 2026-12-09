/*
==============================================================================
    RESTRICTED ACCOUNT PERMISSION DEMONSTRATION
==============================================================================

    Purpose:
    Show denied table access, denied cross-role package access,
    a rejected actor-role mismatch, and an allowed front-desk lookup.

    How to run in CMD / SQL*Plus:
    @14_demo_permissions.sql

    Requirements:
    Run separately after packages and runtime accounts are installed.
    The script connects as RT_FRONT_DESK and prompts for its password.
    Expected permission errors are displayed and execution continues
    for those cases only. No business rows are changed.
*/


/*
==============================================================================
    EXECUTION CONFIGURATION
==============================================================================
*/

WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET ECHO ON


/*
==============================================================================
    01. FRONT-DESK CONNECTION
==============================================================================

    Connect as the restricted account and declare output cursors.
*/

CONNECT rt_front_desk@localhost:1521/XEPDB1
SHOW USER
VARIABLE staff_rows REFCURSOR
VARIABLE denied_rows REFCURSOR


/*
==============================================================================
    02. DENIED DIRECT TABLE ACCESS
==============================================================================

    Expected ORA-00942: no direct owner-table grant. Continue
    past this deliberate failure.
*/

PROMPT Direct owner-table access should fail with ORA-00942:
WHENEVER SQLERROR CONTINUE NONE
SELECT * FROM repair_project.customers;


/*
==============================================================================
    03. DENIED CROSS-ROLE PACKAGE ACCESS
==============================================================================

    Expected privilege/identifier error: the front-desk account
    has no EXECUTE grant on the Manager package.
*/

PROMPT Another role's package should fail with a privilege/identifier error:
EXEC repair_project.rt_manager_api.read_result(6,'customers','{}',:denied_rows)


/*
==============================================================================
    04. DENIED ACTOR-ROLE MISMATCH
==============================================================================

    Expected ORA-20301: the Manager staff ID does not match
    the role of the front-desk Oracle session.
*/

PROMPT Our own package with the wrong staff role should fail with ORA-20301:
EXEC repair_project.rt_front_desk_api.read_result(6,'customers','{}',:denied_rows)


/*
==============================================================================
    05. ALLOWED FRONT-DESK LOOKUP
==============================================================================

    Restore stop-on-error behavior. A permitted lookup using
    a front-desk identity must return customer rows.
*/

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
PROMPT Our granted lookup with a front-desk staff member should succeed:
EXEC repair_project.rt_front_desk_api.read_result(1,'customers','{}',:staff_rows)
PRINT staff_rows


/*
==============================================================================
    06. DEMONSTRATION CLEANUP
==============================================================================

    End the transaction; no business rows were changed.
*/

ROLLBACK;
SET ECHO OFF
