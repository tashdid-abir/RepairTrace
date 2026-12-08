/*
==============================================================================
                       DATA PROVENANCE AND AUDIT QUERIES
==============================================================================

Purpose:
    This file demonstrates the data provenance and auditing capabilities
    of the database project. It explains why warranty decisions were made,
    where their source information originated, and how decisions and
    repair estimates evolved over time.

    It also displays staff activity, catalog price changes, cascading
    database modifications, and the history of deleted records.

    This is a read-only script. It does not insert, update, or delete
    any records or modify the database structure.

How to run:
    1. Open the project folder in VS Code.
    2. Open the terminal in the directory containing this file.
    3. Connect to the Oracle database using SQL*Plus:

        sqlplus repair_project@localhost:1521/XEPDB1

    4. Execute the file using @ followed by its filename.

Requirements:
    - SQL*Plus must be installed.
    - install.sql must have been executed successfully.
    - 05_demo_workflow.sql must have been executed successfully.

Note:
    Each query can also be executed independently.


==============================================================================
                            QUERY SUMMARY
==============================================================================

+-------+--------------------------------------------------+---------------------------+
| Query | Purpose                                          | Category                  |
+-------+--------------------------------------------------+---------------------------+
| Q1    | Explain why a warranty decision was made.        | Why Provenance            |
| Q2    | Identify original inspection and device data.    | Where Provenance          |
| Q3    | Reconstruct historical repair estimates.         | Where and How Provenance  |
| Q4    | Display the evolution of warranty decisions.     | How Provenance            |
| Q5    | Trace related changes from a single operation.   | How Provenance            |
| Q6    | Track staff activities within a time range.      | Actor Auditing            |
| Q7    | Track historical catalog price changes.          | Attribute History         |
| Q8    | Retrieve the history of deleted records.         | Record Lifecycle Auditing |
+-------+--------------------------------------------------+---------------------------+

==============================================================================
*/


/*
==============================================================================
    01. OUTPUT CONFIGURATION
==============================================================================

    SET LINESIZE:
        Sets the output line width.

    SET PAGESIZE:
        Sets the number of lines per output page.

    SET LONG:
        Controls the maximum amount of large data values displayed,
        including CLOB values containing audit JSON data.

    SET LONGCHUNKSIZE:
        Configures the retrieval increment for large data values.

    SET DEFINE OFF:
        Disables substitution variables using the ampersand (&).
*/

WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT FAILURE ROLLBACK

SET DEFINE OFF
SET SERVEROUTPUT ON
SET SQLBLANKLINES ON

SET LINESIZE 240
SET PAGESIZE 100
SET LONG 20000
SET LONGCHUNKSIZE 20000
SET DEFINE OFF


/*
==============================================================================
    Q1. WHY PROVENANCE - WARRANTY DECISION JUSTIFICATION
==============================================================================

    Retrieves the latest warranty decision for repair job 1001,
    along with the justification, rule version, and historical
    input values used to make that decision.

    The latest decision is identified using the highest claim ID.

    This query explains why a particular warranty decision was made,
    rather than simply displaying whether it was approved or rejected.

    Expected result:
        Repair job        : 1001
        Warranty decision : APPROVED
        Warranty status   : Within warranty period
        Accidental damage : No
        Customer charge   : 0

    The justification contains the rule and evidence supporting
    the decision.
*/

PROMPT
PROMPT ================================================================
PROMPT    Q1 - WHY PROVENANCE
PROMPT    Explain the latest warranty decision for repair 1001
PROMPT ================================================================
PROMPT

SELECT
    c.claim_id,
    c.job_id,
    c.decision,
    c.justification,
    c.rule_version,
    c.intake_date_used,
    c.warranty_expiry_used,
    c.accidental_damage_used,
    c.customer_charge
FROM
    warranty_claims c
WHERE
    c.job_id = 1001
    AND c.claim_id = (
        SELECT
            MAX(claim_id)
        FROM
            warranty_claims
        WHERE
            job_id = 1001
    );


/*
==============================================================================
    Q2. WHERE PROVENANCE - SOURCE INSPECTION AND DEVICE
==============================================================================

    Traces every warranty decision for repair job 1001 back to its
    corresponding repair job, device, and inspection record.

    Source tables:
        WARRANTY_CLAIMS : Warranty decisions and historical inputs.
        REPAIR_JOBS     : Repair job information.
        DEVICES         : Device identification information.
        INSPECTIONS     : Inspection findings and revision history.

    This query identifies the source records and input values that
    contributed to each warranty decision.

    Expected result:
        Both warranty decision versions should trace back to their
        respective inspection revisions.

    Note:
        Snapshot columns such as purchase_date_used and
        warranty_expiry_used preserve historical input values.

        The device serial number is retrieved from the current
        device record and is not a historical snapshot.
*/

PROMPT
PROMPT ================================================================
PROMPT    Q2 - WHERE PROVENANCE
PROMPT    Trace each decision to its source inspection and device
PROMPT ================================================================
PROMPT

SELECT
    c.claim_id,
    c.job_id,
    j.device_id,
    d.serial_number,
    c.inspection_id,
    i.revision_no,
    i.findings,
    i.inspected_by,
    c.accidental_damage_used,
    c.purchase_date_used,
    c.warranty_expiry_used
FROM
    warranty_claims c
JOIN
    repair_jobs j
    ON j.job_id = c.job_id
JOIN
    devices d
    ON d.device_id = j.device_id
JOIN
    inspections i
    ON i.inspection_id = c.inspection_id
WHERE
    c.job_id = 1001
ORDER BY
    c.claim_id;


/*
==============================================================================
    Q3. WHERE AND HOW PROVENANCE - HISTORICAL REPAIR ESTIMATES
==============================================================================

    Reconstructs the historical repair estimates for repair job 1002
    using the preserved labor costs, part quantities, and unit prices
    recorded when each warranty decision was made.

    Source tables:
        WARRANTY_CLAIMS : Historical decision and financial information.
        DECISION_PARTS  : Preserved part quantities and prices.

    Calculation:
        Line Cost       = Quantity Used * Unit Price Used
        Parts Cost      = SUM(Line Cost)
        Repair Estimate = Labor Cost + Parts Cost

    Customer charge:
        APPROVED : 0
        REJECTED : Labor Cost + Parts Cost

    LEFT JOIN ensures that warranty claims without assigned parts
    are also included in the results.

    Expected result:
        Historical estimates should display the original quantities
        and prices, including the charging port that was later
        removed from the repair job.

    Note:
        Labor cost and total parts cost may appear multiple times
        for the same claim because each part occupies a separate row.

        Sum the individual line costs once per claim and add the
        labor cost only once when reconstructing the estimate.
*/

PROMPT
PROMPT ================================================================
PROMPT    Q3 - WHERE AND HOW PROVENANCE
PROMPT    Source inputs and arithmetic for historical estimates
PROMPT ================================================================
PROMPT

SELECT
    c.claim_id,
    c.job_id,
    c.decision,
    c.labor_cost_used,
    c.parts_cost_used,
    d.repair_part_id,
    d.part_id,
    d.part_name_used,
    d.quantity_used,
    d.unit_price_used,
    d.quantity_used * d.unit_price_used AS line_cost,
    c.customer_charge
FROM
    warranty_claims c
LEFT JOIN
    decision_parts d
    ON d.claim_id = c.claim_id
WHERE
    c.job_id = 1002
ORDER BY
    c.claim_id,
    d.repair_part_id;


/*
==============================================================================
    Q4. HOW PROVENANCE - WARRANTY DECISION AND ESTIMATE HISTORY
==============================================================================

    Displays the ordered history of warranty decisions for repair
    job 1001, including inspection revisions, customer charges,
    evaluation timestamps, responsible staff members, and reasons
    for the associated operations.

    Source tables:
        WARRANTY_CLAIMS   : Decision and estimate history.
        INSPECTIONS       : Inspection evidence and revisions.
        PROVENANCE_EVENTS : Actor, timestamp, and operation reason.
        STAFF             : Staff identification information.

    This query demonstrates how a warranty decision evolved over
    time while preserving its previous versions.

    Expected decision history:

    +-----------------------+--------------+-----------------+
    | Evaluation Stage      | Decision     | Customer Charge |
    +-----------------------+--------------+-----------------+
    | Initial Evaluation    | REJECTED     | 4200            |
    | Subsequent Evaluation | APPROVED     | 0               |
    +-----------------------+--------------+-----------------+

    The responsible staff members and recorded reasons should
    also appear alongside the decision history.
*/

PROMPT
PROMPT ================================================================
PROMPT    Q4 - HOW PROVENANCE
PROMPT    Ordered decision and estimate history for repair 1001
PROMPT ================================================================
PROMPT

SELECT
    c.claim_id,
    c.evaluated_at,
    i.revision_no,
    i.accidental_damage,
    c.decision,
    c.customer_charge,
    e.staff_id,
    s.staff_name,
    e.reason
FROM
    warranty_claims c
JOIN
    inspections i
    ON i.inspection_id = c.inspection_id
JOIN
    provenance_events e
    ON e.event_id = c.event_id
JOIN
    staff s
    ON s.staff_id = e.staff_id
WHERE
    c.job_id = 1001
ORDER BY
    c.claim_id;


/*
==============================================================================
    Q5. HOW PROVENANCE - CASCADING DATABASE CHANGES
==============================================================================

    Retrieves every recorded database modification associated with
    the latest warranty decision event for repair job 1001.

    A single business operation may produce multiple related database
    changes. These changes are grouped together using a shared
    provenance event ID.

    Audit information:
        audit_id       : Unique audit record identifier.
        event_id       : Identifier of the associated business event.
        table_name     : Name of the affected table.
        row_key        : Identifier of the affected record.
        operation_type : INSERT, UPDATE, or DELETE.
        old_data       : Record state before the operation.
        new_data       : Record state after the operation.

    Expected result:
        The following database modifications should share
        the same provenance event ID:

            1. Inspection record insertion.
            2. Warranty decision insertion.
            3. Decision part snapshot insertions.
            4. Repair job estimate update.

    This demonstrates how a single business operation produces
    multiple related database changes.
*/

PROMPT
PROMPT ================================================================
PROMPT    Q5 - HOW PROVENANCE
PROMPT    Cascading changes in the latest repair-1001 decision event
PROMPT ================================================================
PROMPT

SELECT
    a.audit_id,
    a.event_id,
    a.table_name,
    a.row_key,
    a.operation_type,
    a.old_data,
    a.new_data
FROM
    audit_log a
WHERE
    a.event_id = (
        SELECT
            event_id
        FROM
            warranty_claims
        WHERE
            job_id = 1001
        ORDER BY
            claim_id DESC
        FETCH FIRST 1 ROW ONLY
    )
ORDER BY
    a.audit_id;


/*
==============================================================================
    Q6. ACTOR AUDITING - STAFF ACTIVITY HISTORY
==============================================================================

    Retrieves recorded database modifications associated with
    staff member 3 within a specified date and time range.

    Source tables:
        PROVENANCE_EVENTS : Who performed an operation, when, and why.
        AUDIT_LOG         : Which records were affected and how.

    TO_TIMESTAMP_TZ converts a string into an Oracle timestamp
    containing time zone information.

    The +06:00 offset represents Bangladesh Standard Time.

    Half-open date range:
        event_time >= start_time
        event_time <  end_time

    The starting time is included, while the ending time is excluded.

    Current date range:
        Start : 2020-01-01 00:00:00 +06:00
        End   : 2100-01-01 00:00:00 +06:00

    Replace these broad dates with a range containing the actual
    execution time when more specific results are required.

    Expected result:
        Supervisor correction and part-removal activities should
        appear in the staff activity history.

    Note:
        Actor history supports auditing and accountability.
        It is not, by itself, source data lineage.
*/

PROMPT
PROMPT ================================================================
PROMPT    Q6 - ACTOR AUDITING
PROMPT    Staff activity history for staff member 3
PROMPT ================================================================
PROMPT

SELECT
    e.event_id,
    e.event_time,
    e.staff_id,
    e.db_user,
    e.reason,
    a.table_name,
    a.row_key,
    a.operation_type
FROM
    provenance_events e
JOIN
    audit_log a
    ON a.event_id = e.event_id
WHERE
    e.staff_id = 3
    AND e.event_time >= TO_TIMESTAMP_TZ(
        '2020-01-01 00:00:00 +06:00',
        'YYYY-MM-DD HH24:MI:SS TZH:TZM'
    )
    AND e.event_time < TO_TIMESTAMP_TZ(
        '2100-01-01 00:00:00 +06:00',
        'YYYY-MM-DD HH24:MI:SS TZH:TZM'
    )
ORDER BY
    e.event_id,
    a.audit_id;


/*
==============================================================================
    Q7. ATTRIBUTE HISTORY - CATALOG PRICE EVOLUTION
==============================================================================

    Retrieves the historical catalog price changes for part 302.

    The audit log stores the previous and modified states of records
    as JSON data. Instead of displaying the entire JSON document,
    this query extracts only the catalog_price attribute.

    JSON_VALUE:
        A built-in Oracle SQL function that extracts an individual
        scalar value from JSON data.

    JSON path:
        $.catalog_price

        $              : Root of the JSON document.
        .catalog_price : Attribute to extract.

    RETURNING NUMBER ensures that the extracted price is returned
    as a numeric value rather than a text value.

    Expected price history:

    +--------------+---------------+---------------+
    | Operation    | Old Price     | New Price     |
    +--------------+---------------+---------------+
    | INSERT       | NULL          | 1200          |
    | UPDATE       | 1200          | 1500          |
    +--------------+---------------+---------------+

    This demonstrates that previous attribute values remain
    available even after the current catalog price has changed.
*/

PROMPT
PROMPT ================================================================
PROMPT    Q7 - ATTRIBUTE HISTORY
PROMPT    Catalog price evolution for part 302
PROMPT ================================================================
PROMPT

SELECT
    a.audit_id,
    e.event_time,
    e.staff_id,
    e.reason,
    a.operation_type,
    JSON_VALUE(
        a.old_data,
        '$.catalog_price' RETURNING NUMBER
    ) AS old_price,
    JSON_VALUE(
        a.new_data,
        '$.catalog_price' RETURNING NUMBER
    ) AS new_price
FROM
    audit_log a
JOIN
    provenance_events e
    ON e.event_id = a.event_id
WHERE
    a.table_name = 'PARTS'
    AND a.row_key = '302'
ORDER BY
    a.audit_id;


/*
==============================================================================
    Q8. RECORD LIFECYCLE AUDITING - DELETED RECORD HISTORY
==============================================================================

    Retrieves the recorded lifecycle of catalog part 399, including
    its creation, modification, and deletion.

    Even after a record is deleted from its original business table,
    its historical states remain accessible through the audit log.

    This query displays:
        - When the record was created, modified, and deleted.
        - Which staff member performed each operation.
        - The recorded reason behind each operation.
        - The previous and modified states of the record.

    Expected record lifecycle:

    +--------------+-------------------+-------------------+
    | Operation    | Old Data          | New Data          |
    +--------------+-------------------+-------------------+
    | INSERT       | NULL              | Original record   |
    | UPDATE       | Previous record   | Modified record   |
    | DELETE       | Last record state | NULL              |
    +--------------+-------------------+-------------------+

    The complete recorded history should remain available even
    though part 399 no longer exists in the current PARTS table.

    This demonstrates historical traceability and preservation
    of deleted record information.
*/

PROMPT
PROMPT ================================================================
PROMPT    Q8 - RECORD LIFECYCLE AUDITING
PROMPT    Deleted record history for part 399
PROMPT ================================================================
PROMPT

SELECT
    a.audit_id,
    e.event_time,
    e.staff_id,
    e.reason,
    a.operation_type,
    a.old_data,
    a.new_data
FROM
    audit_log a
JOIN
    provenance_events e
    ON e.event_id = a.event_id
WHERE
    a.table_name = 'PARTS'
    AND a.row_key = '399'
ORDER BY
    a.audit_id;


/*
==============================================================================
    02. PROVENANCE QUERY COMPLETION
==============================================================================

    The preceding eight queries demonstrate the following capabilities:

        1. Explanation of warranty decisions.
        2. Identification of source records and historical inputs.
        3. Reconstruction of historical repair estimates.
        4. Tracking the evolution of warranty decisions.
        5. Tracing cascading database modifications.
        6. Tracking staff activities and accountability.
        7. Preservation of historical attribute values.
        8. Retrieval of deleted record history.

    Review the query results and compare them with the expected
    results documented in each section.

    This script only retrieves and displays information. It does
    not automatically validate the results or modify the database.
*/

PROMPT
PROMPT ================================================================
PROMPT    DATA PROVENANCE AND AUDIT QUERIES COMPLETED
PROMPT ================================================================
PROMPT
PROMPT Total queries: 8
PROMPT
PROMPT Q1    - Why Provenance
PROMPT Q2    - Where Provenance
PROMPT Q3    - Where and How Provenance
PROMPT Q4-Q5 - How Provenance
PROMPT Q6    - Actor Auditing
PROMPT Q7    - Attribute History
PROMPT Q8    - Record Lifecycle Auditing
PROMPT
PROMPT Review the displayed results for documentation and screenshots.
PROMPT