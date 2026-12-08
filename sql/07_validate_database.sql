/*
==============================================================================
    DATABASE VERIFICATION AND CONSISTENCY CHECK
==============================================================================

Purpose:
    Verify required objects, compilation, enabled triggers, schema safeguards,
    source evidence, estimate arithmetic, and the final demonstration results.

How to run:
    Run @07_validate_database.sql after install.sql and 05_demo_workflow.sql, once each.
    Each check displays violating records. No rows is expected for every check.
    The final read-only PL/SQL block raises an error if any check has violations.
    A completion banner is printed only after those checks pass.
    Compilation warnings are displayed separately and do not count as errors.
    This script performs no business-data changes.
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
    CHECK 01. REQUIRED OBJECTS PRESENT AND VALID
==============================================================================
*/

PROMPT Check 01 - Required objects present and valid
PROMPT Expected result: no rows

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
SELECT e.object_name,e.object_type,NVL(o.status,'MISSING') AS actual_status
FROM expected_objects e LEFT JOIN user_objects o
 ON o.object_name=e.object_name AND o.object_type=e.object_type
WHERE o.object_name IS NULL OR o.status<>'VALID';

/*
==============================================================================
    CHECK 02. ACTUAL COMPILATION ERRORS
==============================================================================
*/

PROMPT Check 02 - Actual compilation errors
PROMPT Expected result: no rows

SELECT name,type,line,position,text FROM user_errors
WHERE attribute='ERROR' AND name IN ('AUDIT_DECISION_PARTS','AUDIT_DEVICES','AUDIT_INSPECTIONS','AUDIT_LOG','AUDIT_PARTS','AUDIT_REPAIR_JOBS','AUDIT_REPAIR_PARTS','AUDIT_WARRANTY_CLAIMS','CUSTOMERS','DECISION_PARTS','DEVICES','GUARD_DECISION_PARTS','GUARD_DEVICES','GUARD_INSPECTIONS','GUARD_PARTS','GUARD_REPAIR_JOBS','GUARD_REPAIR_PARTS','GUARD_WARRANTY_CLAIMS','INSPECTIONS','IX_AUDIT_EVENT','IX_AUDIT_RECORD','IX_CLAIM_JOB','IX_EVENT_STAFF','PARTS','PROTECT_AUDIT_LOG','PROTECT_PROVENANCE_EVENTS','PROVENANCE_CTX','PROVENANCE_EVENTS','REPAIR_API','REPAIR_JOBS','REPAIR_PARTS','STAFF','WARRANTY_CLAIMS');

/*
==============================================================================
    CHECK 03. ALL PROJECT TRIGGERS ENABLED
==============================================================================
*/

PROMPT Check 03 - All project triggers enabled
PROMPT Expected result: no rows

SELECT
    trigger_name,
    status
FROM
    user_triggers
WHERE
    table_name IN (
        'DEVICES',
        'REPAIR_JOBS',
        'INSPECTIONS',
        'PARTS',
        'REPAIR_PARTS',
        'WARRANTY_CLAIMS',
        'DECISION_PARTS',
        'AUDIT_LOG',
        'PROVENANCE_EVENTS'
    )
    AND status <> 'ENABLED';

/*
==============================================================================
    CHECK 04. CURRENT PARTS TOTALS
==============================================================================
*/

PROMPT Check 04 - Current parts totals
PROMPT Expected result: no rows

SELECT
    j.job_id,
    j.parts_cost,
    NVL(SUM(r.quantity * r.unit_price), 0) AS calculated_parts
FROM
    repair_jobs j
LEFT JOIN
    repair_parts r
    ON r.job_id = j.job_id
GROUP BY
    j.job_id,
    j.parts_cost
HAVING
    j.parts_cost <> NVL(SUM(r.quantity * r.unit_price), 0);

/*
==============================================================================
    CHECK 05. LATEST DECISION AND CURRENT ESTIMATE
==============================================================================
*/

PROMPT Check 05 - Latest decision and current estimate
PROMPT Expected result: no rows

SELECT
    j.job_id,
    j.customer_charge,
    c.customer_charge AS decision_charge
FROM
    repair_jobs j
JOIN
    warranty_claims c
    ON c.job_id = j.job_id
WHERE
    c.claim_id = (
        SELECT
            MAX(x.claim_id)
        FROM
            warranty_claims x
        WHERE
            x.job_id = j.job_id
    )
    AND (
           j.customer_charge IS NULL
        OR j.customer_charge <> c.customer_charge
        OR j.labor_cost <> c.labor_cost_used
        OR j.parts_cost <> c.parts_cost_used
    );

/*
==============================================================================
    CHECK 06. HISTORICAL PART-INPUT TOTALS
==============================================================================
*/

PROMPT Check 06 - Historical part-input totals
PROMPT Expected result: no rows

SELECT
    c.claim_id,
    c.parts_cost_used,
    NVL(SUM(d.quantity_used * d.unit_price_used), 0) AS source_total
FROM
    warranty_claims c
LEFT JOIN
    decision_parts d
    ON d.claim_id = c.claim_id
GROUP BY
    c.claim_id,
    c.parts_cost_used
HAVING
    c.parts_cost_used <>
        NVL(SUM(d.quantity_used * d.unit_price_used), 0);

/*
==============================================================================
    CHECK 07. WARRANTY RULES AND CHARGE FORMULA
==============================================================================
*/

PROMPT Check 07 - Warranty rules and charge formula
PROMPT Expected result: no rows

SELECT
    claim_id
FROM
    warranty_claims
WHERE
    decision <> CASE
        WHEN
            TRUNC(intake_date_used)
                BETWEEN TRUNC(purchase_date_used)
                    AND TRUNC(warranty_expiry_used)
            AND accidental_damage_used = 'N'
        THEN
            'APPROVED'
        ELSE
            'REJECTED'
    END
    OR customer_charge <> CASE
        WHEN decision = 'APPROVED'
        THEN
            0
        ELSE
            labor_cost_used + parts_cost_used
    END;

/*
==============================================================================
    CHECK 08. INSPECTION EVIDENCE BELONGS TO ITS REPAIR
==============================================================================
*/

PROMPT Check 08 - Inspection evidence belongs to its repair
PROMPT Expected result: no rows

SELECT
    c.claim_id
FROM
    warranty_claims c
JOIN
    inspections i
    ON i.inspection_id = c.inspection_id
WHERE
       c.job_id <> i.job_id
    OR c.accidental_damage_used <> i.accidental_damage;

/*
==============================================================================
    CHECK 09. QUANTITY COLUMNS PRESERVE FRACTIONAL INPUT FOR CONSTRAINT CHECKING
==============================================================================
*/

PROMPT Check 09 - Quantity columns preserve fractional input for constraint checking
PROMPT Expected result: no rows

WITH required_columns AS (
    SELECT 'REPAIR_PARTS' AS table_name,'QUANTITY' AS column_name FROM dual
    UNION ALL
    SELECT 'DECISION_PARTS','QUANTITY_USED' FROM dual
)
SELECT r.table_name,r.column_name,c.data_type,c.data_precision,c.data_scale
FROM required_columns r LEFT JOIN user_tab_columns c
 ON c.table_name=r.table_name AND c.column_name=r.column_name
WHERE c.column_name IS NULL OR c.data_type<>'NUMBER'
 OR c.data_precision IS NOT NULL OR c.data_scale IS NOT NULL;

/*
==============================================================================
    CHECK 10. INSPECTED REPAIRS HAVE A DECISION BASED ON THEIR LATEST INSPECTION
==============================================================================
*/

PROMPT Check 10 - Inspected repairs have a decision based on their latest inspection
PROMPT Expected result: no rows

SELECT j.job_id FROM repair_jobs j
WHERE EXISTS (SELECT 1 FROM inspections i WHERE i.job_id=j.job_id)
 AND NOT EXISTS (
    SELECT 1 FROM warranty_claims c JOIN inspections i ON i.inspection_id=c.inspection_id
    WHERE c.job_id=j.job_id
      AND c.claim_id=(SELECT MAX(x.claim_id) FROM warranty_claims x WHERE x.job_id=j.job_id)
      AND i.revision_no=(SELECT MAX(x.revision_no) FROM inspections x WHERE x.job_id=j.job_id)
 );

/*
==============================================================================
    CHECK 11. NAMED INTEGRITY CONSTRAINTS PRESENT, ENABLED, AND VALIDATED
==============================================================================
*/

PROMPT Check 11 - Named integrity constraints present, enabled, and validated
PROMPT Expected result: no rows

WITH required_constraints AS (
SELECT 'CK_DEVICE_DATES' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_JOB_COSTS' AS constraint_name FROM dual
UNION ALL
SELECT 'UQ_INSPECTION_REVISION' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_INSPECTION_DAMAGE' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_INSPECTION_REVISION' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_PART_PRICE' AS constraint_name FROM dual
UNION ALL
SELECT 'UQ_JOB_PART' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_REPAIR_PART_QTY' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_REPAIR_PART_PRICE' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_CLAIM_DECISION' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_CLAIM_DAMAGE' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_CLAIM_COSTS' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_DECISION_PART_VALUES' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_AUDIT_OPERATION' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_AUDIT_OLD_JSON' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_AUDIT_NEW_JSON' AS constraint_name FROM dual
)
SELECT e.constraint_name,c.status,c.validated
FROM required_constraints e LEFT JOIN user_constraints c
 ON c.constraint_name=e.constraint_name
WHERE c.constraint_name IS NULL OR c.status<>'ENABLED' OR c.validated<>'VALIDATED';

/*
==============================================================================
    CHECK 12. EVERY PROJECT TABLE HAS AN ENABLED PRIMARY KEY
==============================================================================
*/

PROMPT Check 12 - Every project table has an enabled primary key
PROMPT Expected result: no rows

SELECT t.table_name FROM user_tables t
WHERE t.table_name IN ('CUSTOMERS','STAFF','DEVICES','REPAIR_JOBS','INSPECTIONS','PARTS','REPAIR_PARTS','PROVENANCE_EVENTS','WARRANTY_CLAIMS','DECISION_PARTS','AUDIT_LOG') AND NOT EXISTS (
 SELECT 1 FROM user_constraints c
 WHERE c.table_name=t.table_name AND c.constraint_type='P' AND c.status='ENABLED'
);

/*
==============================================================================
    CHECK 13. FINAL DEMONSTRATION FINANCIAL RESULTS
==============================================================================
*/

PROMPT Check 13 - Final demonstration financial results
PROMPT Expected result: no rows

WITH expected_jobs AS (
 SELECT 1001 AS job_id,1700 AS labor_cost,2500 AS parts_cost,0 AS customer_charge FROM dual
 UNION ALL SELECT 1002,800,2400,3200 FROM dual
 UNION ALL SELECT 1003,500,0,0 FROM dual
)
SELECT e.job_id,j.labor_cost,j.parts_cost,j.customer_charge
FROM expected_jobs e LEFT JOIN repair_jobs j ON j.job_id=e.job_id
WHERE j.job_id IS NULL OR j.labor_cost<>e.labor_cost OR j.parts_cost<>e.parts_cost
 OR j.customer_charge IS NULL OR j.customer_charge<>e.customer_charge;

/*
==============================================================================
    FINAL REPAIR TOTALS
==============================================================================
*/

SELECT
    job_id,
    labor_cost,
    parts_cost,
    customer_charge
FROM
    repair_jobs
ORDER BY
    job_id;

/*
==============================================================================
    COMPILATION WARNINGS FOR REVIEW
==============================================================================
*/

SELECT name,type,line,text FROM user_errors
WHERE attribute='WARNING' AND name IN ('AUDIT_DECISION_PARTS','AUDIT_DEVICES','AUDIT_INSPECTIONS','AUDIT_LOG','AUDIT_PARTS','AUDIT_REPAIR_JOBS','AUDIT_REPAIR_PARTS','AUDIT_WARRANTY_CLAIMS','CUSTOMERS','DECISION_PARTS','DEVICES','GUARD_DECISION_PARTS','GUARD_DEVICES','GUARD_INSPECTIONS','GUARD_PARTS','GUARD_REPAIR_JOBS','GUARD_REPAIR_PARTS','GUARD_WARRANTY_CLAIMS','INSPECTIONS','IX_AUDIT_EVENT','IX_AUDIT_RECORD','IX_CLAIM_JOB','IX_EVENT_STAFF','PARTS','PROTECT_AUDIT_LOG','PROTECT_PROVENANCE_EVENTS','PROVENANCE_CTX','PROVENANCE_EVENTS','REPAIR_API','REPAIR_JOBS','REPAIR_PARTS','STAFF','WARRANTY_CLAIMS') ORDER BY name,sequence;

/*
==============================================================================
    CHECK 14. FOREIGN-KEY RELATIONSHIPS
==============================================================================
    Confirm all twelve declared child-to-parent relationships still exist
    and are enabled and validated.
*/
PROMPT Check 14 - Foreign-key relationships
PROMPT Expected result: no rows

WITH required_foreign_keys AS (
SELECT 'DEVICES' AS table_name,'CUSTOMER_ID' AS column_name,'CUSTOMERS' AS parent_table,'CUSTOMER_ID' AS parent_column FROM dual
UNION ALL
SELECT 'REPAIR_JOBS','DEVICE_ID','DEVICES','DEVICE_ID' FROM dual
UNION ALL
SELECT 'INSPECTIONS','JOB_ID','REPAIR_JOBS','JOB_ID' FROM dual
UNION ALL
SELECT 'INSPECTIONS','INSPECTED_BY','STAFF','STAFF_ID' FROM dual
UNION ALL
SELECT 'REPAIR_PARTS','JOB_ID','REPAIR_JOBS','JOB_ID' FROM dual
UNION ALL
SELECT 'REPAIR_PARTS','PART_ID','PARTS','PART_ID' FROM dual
UNION ALL
SELECT 'PROVENANCE_EVENTS','STAFF_ID','STAFF','STAFF_ID' FROM dual
UNION ALL
SELECT 'WARRANTY_CLAIMS','JOB_ID','REPAIR_JOBS','JOB_ID' FROM dual
UNION ALL
SELECT 'WARRANTY_CLAIMS','INSPECTION_ID','INSPECTIONS','INSPECTION_ID' FROM dual
UNION ALL
SELECT 'WARRANTY_CLAIMS','EVENT_ID','PROVENANCE_EVENTS','EVENT_ID' FROM dual
UNION ALL
SELECT 'DECISION_PARTS','CLAIM_ID','WARRANTY_CLAIMS','CLAIM_ID' FROM dual
UNION ALL
SELECT 'AUDIT_LOG','EVENT_ID','PROVENANCE_EVENTS','EVENT_ID' FROM dual
)
SELECT e.table_name,e.column_name,e.parent_table,e.parent_column
FROM required_foreign_keys e
WHERE NOT EXISTS (
 SELECT 1 FROM user_constraints c
 JOIN user_cons_columns cc ON cc.constraint_name=c.constraint_name
 JOIN user_constraints p ON p.constraint_name=c.r_constraint_name
 JOIN user_cons_columns pc ON pc.constraint_name=p.constraint_name AND pc.position=cc.position
 WHERE c.constraint_type='R' AND c.status='ENABLED' AND c.validated='VALIDATED'
 AND c.table_name=e.table_name AND cc.column_name=e.column_name
 AND p.table_name=e.parent_table AND pc.column_name=e.parent_column
);

/*
==============================================================================
    AUTOMATIC READ-ONLY ASSERTIONS
==============================================================================

Repeat the displayed checks as row-count assertions. Any violation raises
    an Oracle error so a success message cannot hide failed checks.
*/

DECLARE
    PROCEDURE check_no_rows(
        p_label IN VARCHAR2,
        p_query IN VARCHAR2
    )
    IS
        v_rows NUMBER;
    BEGIN
        EXECUTE IMMEDIATE p_query INTO v_rows;
        IF v_rows>0 THEN
            RAISE_APPLICATION_ERROR(-20092,p_label || ': ' || v_rows || ' violation(s).');
        END IF;
        DBMS_OUTPUT.PUT_LINE('PASS: ' || p_label);
    END;
BEGIN
    check_no_rows(
        'Required objects present and valid',
        q'~WITH expected_objects AS (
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
SELECT COUNT(*) FROM (
SELECT e.object_name,e.object_type,NVL(o.status,'MISSING') AS actual_status
FROM expected_objects e LEFT JOIN user_objects o
 ON o.object_name=e.object_name AND o.object_type=e.object_type
WHERE o.object_name IS NULL OR o.status<>'VALID'
)~'
    );

    check_no_rows(
        'Actual compilation errors',
        q'~SELECT COUNT(*) FROM (
SELECT name,type,line,position,text FROM user_errors
WHERE attribute='ERROR' AND name IN ('AUDIT_DECISION_PARTS','AUDIT_DEVICES','AUDIT_INSPECTIONS','AUDIT_LOG','AUDIT_PARTS','AUDIT_REPAIR_JOBS','AUDIT_REPAIR_PARTS','AUDIT_WARRANTY_CLAIMS','CUSTOMERS','DECISION_PARTS','DEVICES','GUARD_DECISION_PARTS','GUARD_DEVICES','GUARD_INSPECTIONS','GUARD_PARTS','GUARD_REPAIR_JOBS','GUARD_REPAIR_PARTS','GUARD_WARRANTY_CLAIMS','INSPECTIONS','IX_AUDIT_EVENT','IX_AUDIT_RECORD','IX_CLAIM_JOB','IX_EVENT_STAFF','PARTS','PROTECT_AUDIT_LOG','PROTECT_PROVENANCE_EVENTS','PROVENANCE_CTX','PROVENANCE_EVENTS','REPAIR_API','REPAIR_JOBS','REPAIR_PARTS','STAFF','WARRANTY_CLAIMS')
)~'
    );

    check_no_rows(
        'All project triggers enabled',
        q'~SELECT COUNT(*) FROM (
SELECT
    trigger_name,
    status
FROM
    user_triggers
WHERE
    table_name IN (
        'DEVICES',
        'REPAIR_JOBS',
        'INSPECTIONS',
        'PARTS',
        'REPAIR_PARTS',
        'WARRANTY_CLAIMS',
        'DECISION_PARTS',
        'AUDIT_LOG',
        'PROVENANCE_EVENTS'
    )
    AND status <> 'ENABLED'
)~'
    );

    check_no_rows(
        'Current parts totals',
        q'~SELECT COUNT(*) FROM (
SELECT
    j.job_id,
    j.parts_cost,
    NVL(SUM(r.quantity * r.unit_price), 0) AS calculated_parts
FROM
    repair_jobs j
LEFT JOIN
    repair_parts r
    ON r.job_id = j.job_id
GROUP BY
    j.job_id,
    j.parts_cost
HAVING
    j.parts_cost <> NVL(SUM(r.quantity * r.unit_price), 0)
)~'
    );

    check_no_rows(
        'Latest decision and current estimate',
        q'~SELECT COUNT(*) FROM (
SELECT
    j.job_id,
    j.customer_charge,
    c.customer_charge AS decision_charge
FROM
    repair_jobs j
JOIN
    warranty_claims c
    ON c.job_id = j.job_id
WHERE
    c.claim_id = (
        SELECT
            MAX(x.claim_id)
        FROM
            warranty_claims x
        WHERE
            x.job_id = j.job_id
    )
    AND (
           j.customer_charge IS NULL
        OR j.customer_charge <> c.customer_charge
        OR j.labor_cost <> c.labor_cost_used
        OR j.parts_cost <> c.parts_cost_used
    )
)~'
    );

    check_no_rows(
        'Historical part-input totals',
        q'~SELECT COUNT(*) FROM (
SELECT
    c.claim_id,
    c.parts_cost_used,
    NVL(SUM(d.quantity_used * d.unit_price_used), 0) AS source_total
FROM
    warranty_claims c
LEFT JOIN
    decision_parts d
    ON d.claim_id = c.claim_id
GROUP BY
    c.claim_id,
    c.parts_cost_used
HAVING
    c.parts_cost_used <>
        NVL(SUM(d.quantity_used * d.unit_price_used), 0)
)~'
    );

    check_no_rows(
        'Warranty rules and charge formula',
        q'~SELECT COUNT(*) FROM (
SELECT
    claim_id
FROM
    warranty_claims
WHERE
    decision <> CASE
        WHEN
            TRUNC(intake_date_used)
                BETWEEN TRUNC(purchase_date_used)
                    AND TRUNC(warranty_expiry_used)
            AND accidental_damage_used = 'N'
        THEN
            'APPROVED'
        ELSE
            'REJECTED'
    END
    OR customer_charge <> CASE
        WHEN decision = 'APPROVED'
        THEN
            0
        ELSE
            labor_cost_used + parts_cost_used
    END
)~'
    );

    check_no_rows(
        'Inspection evidence belongs to its repair',
        q'~SELECT COUNT(*) FROM (
SELECT
    c.claim_id
FROM
    warranty_claims c
JOIN
    inspections i
    ON i.inspection_id = c.inspection_id
WHERE
       c.job_id <> i.job_id
    OR c.accidental_damage_used <> i.accidental_damage
)~'
    );

    check_no_rows(
        'Quantity columns preserve fractional input for constraint checking',
        q'~WITH required_columns AS (
    SELECT 'REPAIR_PARTS' AS table_name,'QUANTITY' AS column_name FROM dual
    UNION ALL
    SELECT 'DECISION_PARTS','QUANTITY_USED' FROM dual
)
SELECT COUNT(*) FROM (
SELECT r.table_name,r.column_name,c.data_type,c.data_precision,c.data_scale
FROM required_columns r LEFT JOIN user_tab_columns c
 ON c.table_name=r.table_name AND c.column_name=r.column_name
WHERE c.column_name IS NULL OR c.data_type<>'NUMBER'
 OR c.data_precision IS NOT NULL OR c.data_scale IS NOT NULL
)~'
    );

    check_no_rows(
        'Inspected repairs have a decision based on their latest inspection',
        q'~SELECT COUNT(*) FROM (
SELECT j.job_id FROM repair_jobs j
WHERE EXISTS (SELECT 1 FROM inspections i WHERE i.job_id=j.job_id)
 AND NOT EXISTS (
    SELECT 1 FROM warranty_claims c JOIN inspections i ON i.inspection_id=c.inspection_id
    WHERE c.job_id=j.job_id
      AND c.claim_id=(SELECT MAX(x.claim_id) FROM warranty_claims x WHERE x.job_id=j.job_id)
      AND i.revision_no=(SELECT MAX(x.revision_no) FROM inspections x WHERE x.job_id=j.job_id)
 )
)~'
    );

    check_no_rows(
        'Named integrity constraints present, enabled, and validated',
        q'~WITH required_constraints AS (
SELECT 'CK_DEVICE_DATES' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_JOB_COSTS' AS constraint_name FROM dual
UNION ALL
SELECT 'UQ_INSPECTION_REVISION' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_INSPECTION_DAMAGE' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_INSPECTION_REVISION' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_PART_PRICE' AS constraint_name FROM dual
UNION ALL
SELECT 'UQ_JOB_PART' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_REPAIR_PART_QTY' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_REPAIR_PART_PRICE' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_CLAIM_DECISION' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_CLAIM_DAMAGE' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_CLAIM_COSTS' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_DECISION_PART_VALUES' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_AUDIT_OPERATION' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_AUDIT_OLD_JSON' AS constraint_name FROM dual
UNION ALL
SELECT 'CK_AUDIT_NEW_JSON' AS constraint_name FROM dual
)
SELECT COUNT(*) FROM (
SELECT e.constraint_name,c.status,c.validated
FROM required_constraints e LEFT JOIN user_constraints c
 ON c.constraint_name=e.constraint_name
WHERE c.constraint_name IS NULL OR c.status<>'ENABLED' OR c.validated<>'VALIDATED'
)~'
    );

    check_no_rows(
        'Every project table has an enabled primary key',
        q'~SELECT COUNT(*) FROM (
SELECT t.table_name FROM user_tables t
WHERE t.table_name IN ('CUSTOMERS','STAFF','DEVICES','REPAIR_JOBS','INSPECTIONS','PARTS','REPAIR_PARTS','PROVENANCE_EVENTS','WARRANTY_CLAIMS','DECISION_PARTS','AUDIT_LOG') AND NOT EXISTS (
 SELECT 1 FROM user_constraints c
 WHERE c.table_name=t.table_name AND c.constraint_type='P' AND c.status='ENABLED'
)
)~'
    );

    check_no_rows(
        'Final demonstration financial results',
        q'~WITH expected_jobs AS (
 SELECT 1001 AS job_id,1700 AS labor_cost,2500 AS parts_cost,0 AS customer_charge FROM dual
 UNION ALL SELECT 1002,800,2400,3200 FROM dual
 UNION ALL SELECT 1003,500,0,0 FROM dual
)
SELECT COUNT(*) FROM (
SELECT e.job_id,j.labor_cost,j.parts_cost,j.customer_charge
FROM expected_jobs e LEFT JOIN repair_jobs j ON j.job_id=e.job_id
WHERE j.job_id IS NULL OR j.labor_cost<>e.labor_cost OR j.parts_cost<>e.parts_cost
 OR j.customer_charge IS NULL OR j.customer_charge<>e.customer_charge
)~'
    );

    check_no_rows(
        'Foreign-key relationships',
        q'~WITH required_foreign_keys AS (
SELECT 'DEVICES' AS table_name,'CUSTOMER_ID' AS column_name,'CUSTOMERS' AS parent_table,'CUSTOMER_ID' AS parent_column FROM dual
UNION ALL
SELECT 'REPAIR_JOBS','DEVICE_ID','DEVICES','DEVICE_ID' FROM dual
UNION ALL
SELECT 'INSPECTIONS','JOB_ID','REPAIR_JOBS','JOB_ID' FROM dual
UNION ALL
SELECT 'INSPECTIONS','INSPECTED_BY','STAFF','STAFF_ID' FROM dual
UNION ALL
SELECT 'REPAIR_PARTS','JOB_ID','REPAIR_JOBS','JOB_ID' FROM dual
UNION ALL
SELECT 'REPAIR_PARTS','PART_ID','PARTS','PART_ID' FROM dual
UNION ALL
SELECT 'PROVENANCE_EVENTS','STAFF_ID','STAFF','STAFF_ID' FROM dual
UNION ALL
SELECT 'WARRANTY_CLAIMS','JOB_ID','REPAIR_JOBS','JOB_ID' FROM dual
UNION ALL
SELECT 'WARRANTY_CLAIMS','INSPECTION_ID','INSPECTIONS','INSPECTION_ID' FROM dual
UNION ALL
SELECT 'WARRANTY_CLAIMS','EVENT_ID','PROVENANCE_EVENTS','EVENT_ID' FROM dual
UNION ALL
SELECT 'DECISION_PARTS','CLAIM_ID','WARRANTY_CLAIMS','CLAIM_ID' FROM dual
UNION ALL
SELECT 'AUDIT_LOG','EVENT_ID','PROVENANCE_EVENTS','EVENT_ID' FROM dual
)
SELECT COUNT(*) FROM (
SELECT e.table_name,e.column_name,e.parent_table,e.parent_column
FROM required_foreign_keys e
WHERE NOT EXISTS (
 SELECT 1 FROM user_constraints c
 JOIN user_cons_columns cc ON cc.constraint_name=c.constraint_name
 JOIN user_constraints p ON p.constraint_name=c.r_constraint_name
 JOIN user_cons_columns pc ON pc.constraint_name=p.constraint_name AND pc.position=cc.position
 WHERE c.constraint_type='R' AND c.status='ENABLED' AND c.validated='VALIDATED'
 AND c.table_name=e.table_name AND cc.column_name=e.column_name
 AND p.table_name=e.parent_table AND pc.column_name=e.parent_column
)
)~'
    );
END;
/

PROMPT All 14 verification checks passed.
