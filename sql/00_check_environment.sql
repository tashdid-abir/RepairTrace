/*
==============================================================================
    ORACLE ENVIRONMENT AND INSTALLATION PREFLIGHT
==============================================================================

    Purpose:
    Show the version, schema/container, privileges, and existing project objects.

    How to run in CMD / SQL*Plus:
    @00_check_environment.sql

    Expected before first installation:
    Oracle 19c or newer, a dedicated schema, and no project objects.
    Require CREATE SESSION, CREATE TABLE, CREATE SEQUENCE, CREATE PROCEDURE,
    CREATE TRIGGER, and sufficient tablespace quota. Identity columns need
    CREATE SEQUENCE for their internal sequences.
    Reads metadata only. If objects exist, inspect them before any installation.
*/


/*
==============================================================================
    01. OUTPUT CONFIGURATION
==============================================================================
*/

WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT FAILURE ROLLBACK

SET DEFINE OFF
SET SERVEROUTPUT ON
SET SQLBLANKLINES ON
SET LINESIZE 220
SET PAGESIZE 100

/*
==============================================================================
    02. DATABASE VERSION
==============================================================================
*/

SELECT product, version FROM product_component_version;

/*
==============================================================================
    03. CONNECTED USER AND CONTAINER
==============================================================================
*/

SELECT USER AS connected_schema,
       SYS_CONTEXT('USERENV','CON_NAME') AS container_name
FROM dual;

/*
==============================================================================
    04. EXISTING PROJECT OBJECTS
==============================================================================

    No rows is expected before first installation. Existing rows mean setup
    has already started. Do not rerun the installer blindly.
*/

SELECT object_name,object_type,status FROM user_objects
WHERE object_name IN (
    'AUDIT_DECISION_PARTS',
    'AUDIT_DEVICES',
    'AUDIT_INSPECTIONS',
    'AUDIT_LOG',
    'AUDIT_PARTS',
    'AUDIT_REPAIR_JOBS',
    'AUDIT_REPAIR_PARTS',
    'AUDIT_WARRANTY_CLAIMS',
    'CUSTOMERS',
    'DECISION_PARTS',
    'DEVICES',
    'GUARD_DECISION_PARTS',
    'GUARD_DEVICES',
    'GUARD_INSPECTIONS',
    'GUARD_PARTS',
    'GUARD_REPAIR_JOBS',
    'GUARD_REPAIR_PARTS',
    'GUARD_WARRANTY_CLAIMS',
    'INSPECTIONS',
    'IX_AUDIT_EVENT',
    'IX_AUDIT_RECORD',
    'IX_CLAIM_JOB',
    'IX_EVENT_STAFF',
    'PARTS',
    'PROTECT_AUDIT_LOG',
    'PROTECT_PROVENANCE_EVENTS',
    'PROVENANCE_CTX',
    'PROVENANCE_EVENTS',
    'REPAIR_API',
    'REPAIR_JOBS',
    'REPAIR_PARTS',
    'STAFF',
    'WARRANTY_CLAIMS'
)
ORDER BY object_type,object_name;

/*
==============================================================================
    05. AVAILABLE CREATION PRIVILEGES
==============================================================================
*/

SELECT privilege FROM session_privs
WHERE privilege IN ('CREATE SESSION','CREATE TABLE','CREATE SEQUENCE','CREATE PROCEDURE','CREATE TRIGGER')
ORDER BY privilege;

PROMPT Review the version, schema, existing objects, and creation privileges.
