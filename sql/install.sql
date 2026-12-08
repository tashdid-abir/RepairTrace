/*
==============================================================================
                        MASTER INSTALLATION SCRIPT
==============================================================================

Purpose:
    This file serves as the master installation script for the Oracle
    database project. It executes the schema, audit, and procedure
    scripts in the correct order, checks for compilation errors,
    loads sample data, and displays a setup completion message.

    If an error occurs, it stops execution and rolls back uncommitted
    changes.

How to run:
    1. Open the project folder in VS Code.
    2. Open the terminal in the directory containing this file.
    3. Connect to the Oracle database using SQL*Plus:

        sqlplus repair_project@localhost:1521/XEPDB1

    4. Once connected, execute the following command:

        @install.sql

Requirements:
    - SQL*Plus must be installed.
    - All required SQL files must be in the same directory.
    - The project user needs CREATE SESSION, CREATE TABLE, CREATE SEQUENCE,
      CREATE PROCEDURE, CREATE TRIGGER, and sufficient tablespace quota.
      Identity columns need CREATE SEQUENCE for their internal sequences.
    - The connected Oracle user must not contain existing project tables
      or other project-related database objects.
    - Replace the connection details with your own database credentials.

Note:
    Run this installation script only once.

==============================================================================
*/


/*
==============================================================================
    01. EXECUTION CONFIGURATION
==============================================================================

    WHENEVER SQLERROR:
        Stops execution and rolls back uncommitted changes if an
        SQL error occurs.

    SET SERVEROUTPUT ON:
        Enables messages generated using DBMS_OUTPUT.PUT_LINE().

    SET DEFINE OFF:
        Disables substitution variables using the ampersand (&).
*/

WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT FAILURE ROLLBACK

SET SERVEROUTPUT ON
SET DEFINE OFF
SET SQLBLANKLINES ON


/*
==============================================================================
    02. DATABASE STRUCTURE AND LOGIC INSTALLATION
==============================================================================

    Executes the schema, audit, and procedure scripts in the
    required order.

    The @@ command executes SQL files relative to the directory
    containing this installation script.
*/

PROMPT
PROMPT ================================================================
PROMPT    INSTALLING DATABASE STRUCTURE AND LOGIC
PROMPT ================================================================
PROMPT

/*
==============================================================================
    INSTALLATION PREFLIGHT
==============================================================================

    Reject administrative accounts, unsupported versions, missing creation
    privileges, and existing project objects before issuing CREATE statements.
    DDL commits automatically; an error after object creation can leave a partial
    installation. Inspect any error instead of rerunning the installer blindly.
*/

DECLARE
    v_existing NUMBER;
    v_major NUMBER;
    v_privileges NUMBER;
BEGIN
    IF USER IN ('SYS','SYSTEM') THEN
        RAISE_APPLICATION_ERROR(-20093,'Connect to a dedicated project schema.');
    END IF;

    SELECT TO_NUMBER(REGEXP_SUBSTR(version,'^[0-9]+')) INTO v_major
    FROM product_component_version WHERE product LIKE 'Oracle Database%';
    IF v_major<19 THEN
        RAISE_APPLICATION_ERROR(-20094,'Oracle Database 19c or newer is required.');
    END IF;

    SELECT COUNT(*) INTO v_privileges FROM session_privs
    WHERE privilege IN ('CREATE SESSION','CREATE TABLE','CREATE SEQUENCE','CREATE PROCEDURE','CREATE TRIGGER');
    IF v_privileges<5 THEN
        RAISE_APPLICATION_ERROR(-20095,'Missing privileges. Require CREATE SESSION, TABLE, SEQUENCE, PROCEDURE and TRIGGER.');
    END IF;

    SELECT COUNT(*) INTO v_existing FROM user_objects WHERE object_name IN ('AUDIT_DECISION_PARTS','AUDIT_DEVICES','AUDIT_INSPECTIONS','AUDIT_LOG','AUDIT_PARTS','AUDIT_REPAIR_JOBS','AUDIT_REPAIR_PARTS','AUDIT_WARRANTY_CLAIMS','CUSTOMERS','DECISION_PARTS','DEVICES','GUARD_DECISION_PARTS','GUARD_DEVICES','GUARD_INSPECTIONS','GUARD_PARTS','GUARD_REPAIR_JOBS','GUARD_REPAIR_PARTS','GUARD_WARRANTY_CLAIMS','INSPECTIONS','IX_AUDIT_EVENT','IX_AUDIT_RECORD','IX_CLAIM_JOB','IX_EVENT_STAFF','PARTS','PROTECT_AUDIT_LOG','PROTECT_PROVENANCE_EVENTS','PROVENANCE_CTX','PROVENANCE_EVENTS','REPAIR_API','REPAIR_JOBS','REPAIR_PARTS','STAFF','WARRANTY_CLAIMS');
    IF v_existing>0 THEN
        RAISE_APPLICATION_ERROR(-20096,'Project objects already exist. Do not reinstall; use an empty dedicated schema for a fresh installation.');
    END IF;
END;
/

@@01_create_tables.sql
@@02_audit_triggers.sql
@@03_repair_procedures.sql


/*
==============================================================================
    03. COMPILATION ERROR CHECK
==============================================================================

    USER_ERRORS is a built-in Oracle data dictionary view containing
    compilation errors and warnings for stored objects owned by the
    currently connected user.

    This block checks whether any such entries exist before loading
    sample data. If actual ERROR entries are found, it raises a custom error and
    stops the installation.
*/

PROMPT
PROMPT ================================================================
PROMPT    CHECKING FOR COMPILATION ERRORS
PROMPT ================================================================
PROMPT

DECLARE
    v_errors NUMBER;

BEGIN
    SELECT
        COUNT(*)
    INTO
        v_errors
    FROM
        user_errors
    WHERE attribute='ERROR' AND name IN ('PROVENANCE_CTX','REPAIR_API','GUARD_DEVICES','AUDIT_DEVICES','GUARD_REPAIR_JOBS','AUDIT_REPAIR_JOBS','GUARD_INSPECTIONS','AUDIT_INSPECTIONS','GUARD_PARTS','AUDIT_PARTS','GUARD_REPAIR_PARTS','AUDIT_REPAIR_PARTS','GUARD_WARRANTY_CLAIMS','AUDIT_WARRANTY_CLAIMS','GUARD_DECISION_PARTS','AUDIT_DECISION_PARTS','PROTECT_PROVENANCE_EVENTS','PROTECT_AUDIT_LOG');

    IF v_errors > 0 THEN
        RAISE_APPLICATION_ERROR(
            -20090,
            'Compilation errors found. Query USER_ERRORS before proceeding.'
        );
    END IF;
END;
/


/*
==============================================================================
    04. SAMPLE DATA INSTALLATION
==============================================================================

    Loads the sample records into the project tables after the
    database structure and logic have been installed successfully.
*/

PROMPT
PROMPT ================================================================
PROMPT    LOADING SAMPLE DATA
PROMPT ================================================================
PROMPT

/*
==============================================================================
    REQUIRED OBJECT INVENTORY CHECK
==============================================================================
*/

DECLARE
    v_bad NUMBER;
BEGIN
    WITH expected_objects AS (
    SELECT 'CUSTOMERS' AS object_name, 'TABLE' AS object_type FROM dual
    UNION ALL
    SELECT 'STAFF', 'TABLE' FROM dual
    UNION ALL
    SELECT 'DEVICES', 'TABLE' FROM dual
    UNION ALL
    SELECT 'REPAIR_JOBS', 'TABLE' FROM dual
    UNION ALL
    SELECT 'INSPECTIONS', 'TABLE' FROM dual
    UNION ALL
    SELECT 'PARTS', 'TABLE' FROM dual
    UNION ALL
    SELECT 'REPAIR_PARTS', 'TABLE' FROM dual
    UNION ALL
    SELECT 'PROVENANCE_EVENTS', 'TABLE' FROM dual
    UNION ALL
    SELECT 'WARRANTY_CLAIMS', 'TABLE' FROM dual
    UNION ALL
    SELECT 'DECISION_PARTS', 'TABLE' FROM dual
    UNION ALL
    SELECT 'AUDIT_LOG', 'TABLE' FROM dual
    UNION ALL
    SELECT 'IX_AUDIT_EVENT', 'INDEX' FROM dual
    UNION ALL
    SELECT 'IX_AUDIT_RECORD', 'INDEX' FROM dual
    UNION ALL
    SELECT 'IX_CLAIM_JOB', 'INDEX' FROM dual
    UNION ALL
    SELECT 'IX_EVENT_STAFF', 'INDEX' FROM dual
    UNION ALL
    SELECT 'GUARD_DEVICES', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'AUDIT_DEVICES', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'GUARD_REPAIR_JOBS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'AUDIT_REPAIR_JOBS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'GUARD_INSPECTIONS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'AUDIT_INSPECTIONS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'GUARD_PARTS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'AUDIT_PARTS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'GUARD_REPAIR_PARTS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'AUDIT_REPAIR_PARTS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'GUARD_WARRANTY_CLAIMS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'AUDIT_WARRANTY_CLAIMS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'GUARD_DECISION_PARTS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'AUDIT_DECISION_PARTS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'PROTECT_PROVENANCE_EVENTS', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'PROTECT_AUDIT_LOG', 'TRIGGER' FROM dual
    UNION ALL
    SELECT 'PROVENANCE_CTX', 'PACKAGE' FROM dual
    UNION ALL
    SELECT 'PROVENANCE_CTX', 'PACKAGE BODY' FROM dual
    UNION ALL
    SELECT 'REPAIR_API', 'PACKAGE' FROM dual
    UNION ALL
    SELECT 'REPAIR_API', 'PACKAGE BODY' FROM dual
)
SELECT COUNT(*) INTO v_bad FROM (
SELECT e.object_name,e.object_type,NVL(o.status,'MISSING') AS actual_status
FROM expected_objects e LEFT JOIN user_objects o
 ON o.object_name=e.object_name AND o.object_type=e.object_type
WHERE o.object_name IS NULL OR o.status<>'VALID'
    );
    IF v_bad>0 THEN
        RAISE_APPLICATION_ERROR(-20097,'Required objects are missing or invalid. Stop before loading sample data.');
    END IF;
END;
/

@@04_sample_data.sql

/*
==============================================================================
    INITIAL SAMPLE DATA VERIFICATION
==============================================================================

Check the synthetic baseline after 04_sample_data.sql has committed.
    DDL and the sample script have already committed at this point.
*/

DECLARE
    v_count NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_count FROM CUSTOMERS;
    IF v_count<>3 THEN
        RAISE_APPLICATION_ERROR(-20098,'Unexpected initial row count in CUSTOMERS.');
    END IF;

    SELECT COUNT(*) INTO v_count FROM STAFF;
    IF v_count<>3 THEN
        RAISE_APPLICATION_ERROR(-20098,'Unexpected initial row count in STAFF.');
    END IF;

    SELECT COUNT(*) INTO v_count FROM DEVICES;
    IF v_count<>3 THEN
        RAISE_APPLICATION_ERROR(-20098,'Unexpected initial row count in DEVICES.');
    END IF;

    SELECT COUNT(*) INTO v_count FROM REPAIR_JOBS;
    IF v_count<>3 THEN
        RAISE_APPLICATION_ERROR(-20098,'Unexpected initial row count in REPAIR_JOBS.');
    END IF;

    SELECT COUNT(*) INTO v_count FROM PARTS;
    IF v_count<>3 THEN
        RAISE_APPLICATION_ERROR(-20098,'Unexpected initial row count in PARTS.');
    END IF;

    SELECT COUNT(*) INTO v_count FROM REPAIR_PARTS;
    IF v_count<>2 THEN
        RAISE_APPLICATION_ERROR(-20098,'Unexpected initial row count in REPAIR_PARTS.');
    END IF;

    SELECT COUNT(*) INTO v_count FROM INSPECTIONS;
    IF v_count<>3 THEN
        RAISE_APPLICATION_ERROR(-20098,'Unexpected initial row count in INSPECTIONS.');
    END IF;

    SELECT COUNT(*) INTO v_count FROM WARRANTY_CLAIMS;
    IF v_count<>3 THEN
        RAISE_APPLICATION_ERROR(-20098,'Unexpected initial row count in WARRANTY_CLAIMS.');
    END IF;

    SELECT COUNT(*) INTO v_count FROM DECISION_PARTS;
    IF v_count<>2 THEN
        RAISE_APPLICATION_ERROR(-20098,'Unexpected initial row count in DECISION_PARTS.');
    END IF;

    SELECT COUNT(*) INTO v_count FROM PROVENANCE_EVENTS;
    IF v_count<>12 THEN
        RAISE_APPLICATION_ERROR(-20098,'Unexpected initial row count in PROVENANCE_EVENTS.');
    END IF;

    SELECT COUNT(*) INTO v_count FROM AUDIT_LOG;
    IF v_count<>24 THEN
        RAISE_APPLICATION_ERROR(-20098,'Unexpected initial row count in AUDIT_LOG.');
    END IF;

    DBMS_OUTPUT.PUT_LINE('Initial sample row counts match the expected baseline.');
END;
/




/*
==============================================================================
    05. INSTALLATION COMPLETION
==============================================================================

    Displays a completion message and reminds the user to capture
    the initial database results before executing the demonstration
    script.

    The 05_demo_workflow.sql file must be executed separately.
*/

PROMPT
PROMPT ================================================================
PROMPT    INSTALLATION COMPLETED SUCCESSFULLY
PROMPT ================================================================
PROMPT
PROMPT Setup finished.
PROMPT Capture the initial results before running 05_demo_workflow.sql.
PROMPT
