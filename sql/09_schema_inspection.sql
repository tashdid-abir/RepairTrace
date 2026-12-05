/*
==============================================================================
                         DATABASE SCHEMA INSPECTION
==============================================================================

Purpose:
    This file displays the structure of the project database for
    understanding and documentation purposes. It shows the table names,
    columns, data types, primary keys, foreign keys, and the source code
    of audit and protection triggers.

    This is a read-only script, meaning it does not insert, update,
    or delete any data or modify the database structure.

How to run:
    1. Open the VS Code terminal in the directory containing this file.
    2. Connect to Oracle using SQL*Plus.
    3. Execute the file using @ followed by its filename.

    Run this script after install.sql has been executed successfully.

==============================================================================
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
    02. PROJECT TABLE COLUMNS AND DATA TYPES
==============================================================================

    USER_TAB_COLUMNS is a built-in Oracle data dictionary view that
    contains information about table columns owned by the currently
    connected user.
*/

PROMPT
PROMPT ================================================================
PROMPT    PROJECT TABLE COLUMNS AND DATA TYPES
PROMPT ================================================================
PROMPT

SELECT
    table_name,
    column_id,
    column_name,
    data_type,
    data_length,
    data_precision,
    data_scale,
    nullable
FROM
    user_tab_columns
WHERE
    table_name IN (
        'CUSTOMERS',
        'STAFF',
        'DEVICES',
        'REPAIR_JOBS',
        'INSPECTIONS',
        'PARTS',
        'REPAIR_PARTS',
        'WARRANTY_CLAIMS',
        'DECISION_PARTS',
        'PROVENANCE_EVENTS',
        'AUDIT_LOG'
    )
ORDER BY
    table_name,
    column_id;


/*
==============================================================================
    03. PRIMARY KEYS AND FOREIGN KEYS
==============================================================================

    USER_CONSTRAINTS:
        Contains information about database constraints.

    USER_CONS_COLUMNS:
        Contains information about columns associated with constraints.

    Constraint types:
        P = Primary Key
        R = Foreign Key (Referential Integrity Constraint)
*/

PROMPT
PROMPT ================================================================
PROMPT    PRIMARY KEYS AND FOREIGN KEYS
PROMPT ================================================================
PROMPT

SELECT
    c.table_name,
    c.constraint_name,
    c.constraint_type,
    col.column_name,
    parent.table_name AS references_table,
    col.position
FROM
    user_constraints c
JOIN
    user_cons_columns col
    ON col.constraint_name = c.constraint_name
LEFT JOIN
    user_constraints parent
    ON parent.constraint_name = c.r_constraint_name
WHERE
    c.constraint_type IN ('P', 'R')
    AND c.table_name IN (
        'CUSTOMERS',
        'STAFF',
        'DEVICES',
        'REPAIR_JOBS',
        'INSPECTIONS',
        'PARTS',
        'REPAIR_PARTS',
        'WARRANTY_CLAIMS',
        'DECISION_PARTS',
        'PROVENANCE_EVENTS',
        'AUDIT_LOG'
    )
ORDER BY
    c.table_name,
    c.constraint_name,
    col.position;


/*
==============================================================================
    04. AUDIT TRIGGERS AND THEIR SOURCE CODE
==============================================================================

    USER_SOURCE is a built-in Oracle data dictionary view that stores
    the source code of stored procedures, functions, packages,
    triggers, and other stored program units.

    This query retrieves triggers matching the following name patterns:
        AUDIT_%
        GUARD_%
        PROTECT_%
*/

PROMPT
PROMPT ================================================================
PROMPT    AUDIT TRIGGERS AND THEIR SOURCE CODE
PROMPT ================================================================
PROMPT

SELECT
    name,
    line,
    text
FROM
    user_source
WHERE
    type = 'TRIGGER'
    AND (
           name LIKE 'AUDIT_%'
        OR name LIKE 'GUARD_%'
        OR name LIKE 'PROTECT_%'
    )
ORDER BY
    name,
    line;