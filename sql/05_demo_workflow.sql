/*
==============================================================================
                        DATABASE DEMONSTRATION SCRIPT
==============================================================================

Purpose:
    This file demonstrates the functionality of the repair and warranty
    management database through realistic business operations.

    It demonstrates inspection correction, warranty reevaluation,
    repair estimate recalculation, catalog price changes, historical
    evidence preservation, and complete record lifecycle auditing.

    Unlike the read-only inspection and provenance scripts, this file
    modifies the database and permanently saves its changes using COMMIT.

How to run:
    1. Open the project folder in VS Code.
    2. Open the terminal in the directory containing this file.
    3. Connect to the Oracle database using SQL*Plus:

        sqlplus repair_project@localhost:1521/XEPDB1

    4. Execute the following command:

        @05_demo_workflow.sql

Requirements:
    - SQL*Plus must be installed.
    - install.sql must have been executed successfully.
    - The initial sample data must exist.
    - Capture the initial database results before running this script.
    - There must be no other uncommitted work in the current session.

Note:
    Run this script only once against the initial sample data.
    Repeated execution may generate additional inspection revisions,
    warranty decisions, and audit records.

    Previously committed demonstrations cannot be undone by a rollback
    caused by an error in a later demonstration.


==============================================================================
                          DEMONSTRATION SUMMARY
==============================================================================

+------+-----------------------------------------+----------------------------------+
| Demo | Business Operation                      | Main Functionality               |
+------+-----------------------------------------+----------------------------------+
| A    | Correct inspection evidence             | Decision history preservation    |
| B    | Revise repair part quantity             | Cascading estimate recalculation |
| C    | Change catalog price                    | Historical price preservation    |
| D    | Assign and remove a repair part         | Historical source preservation   |
| E    | Insert, update, and delete a record     | Complete record lifecycle audit  |
+------+-----------------------------------------+----------------------------------+

==============================================================================
*/


/*
==============================================================================
    01. EXECUTION AND OUTPUT CONFIGURATION
==============================================================================

    WHENEVER SQLERROR:
        Stops execution and rolls back uncommitted changes if an
        unhandled SQL error occurs.

    SET SERVEROUTPUT ON:
        Enables messages generated using DBMS_OUTPUT.PUT_LINE().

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

SET SERVEROUTPUT ON
SET LINESIZE 220
SET PAGESIZE 100
SET LONG 20000
SET LONGCHUNKSIZE 20000
SET DEFINE OFF
SET SQLBLANKLINES ON


/*
==============================================================================
    DEMO A. INSPECTION CORRECTION AND WARRANTY REEVALUATION
==============================================================================

    Purpose:
        Demonstrates how correcting inspection evidence creates a new
        inspection revision and a new warranty decision without
        overwriting the previous records.

    Repair job:
        Job ID   : 1001
        Staff ID : 3 (Supervisor)

    Scenario:
        The original inspection indicated accidental damage, resulting
        in a rejected warranty claim.

        A supervisor reviews the device and confirms that the fault
        was caused by an internal manufacturing issue rather than
        accidental damage.

        The corrected inspection causes the warranty claim to be
        reevaluated while preserving the original evidence and decision.

    Expected transformation:

    +----------------------+------------------+------------------+
    | Property             | Before           | After            |
    +----------------------+------------------+------------------+
    | Inspection Revision  | 1                | 2                |
    | Accidental Damage    | Y                | N                |
    | Warranty Decision    | REJECTED         | APPROVED         |
    | Labor Cost           | 1700             | 1700             |
    | Parts Cost           | 2500             | 2500             |
    | Customer Charge      | 4200             | 0                |
    +----------------------+------------------+------------------+

    Provenance demonstrated:
        Why, Where, and How Provenance.
*/

PROMPT
PROMPT ================================================================
PROMPT    DEMO A - INSPECTION CORRECTION
PROMPT ================================================================
PROMPT


/*
    Step 1:
        Display the original inspection records and warranty decisions
        before performing the supervisor correction.
*/

PROMPT
PROMPT ===============================================================
PROMPT    BEFORE INSPECTION CORRECTION
PROMPT ===============================================================
PROMPT

SELECT
    inspection_id,
    job_id,
    revision_no,
    accidental_damage,
    findings
FROM
    inspections
WHERE
    job_id = 1001
ORDER BY
    revision_no;


SELECT
    claim_id,
    decision,
    justification,
    customer_charge
FROM
    warranty_claims
WHERE
    job_id = 1001
ORDER BY
    claim_id;


/*
    Step 2:
        Perform a corrected inspection using the supervisor's findings.

        The inspect_job procedure is expected to create a new
        inspection revision and automatically reevaluate the
        warranty decision.
*/

PROMPT
PROMPT Performing supervisor inspection correction...
PROMPT

BEGIN
    repair_api.inspect_job(
        3,
        'Supervisor review confirms manufacturing fault',
        1001,
        'N',
        'Magnified examination confirms internal failure. No evidence of impact damage.'
    );
END;
/

COMMIT;


/*
    Step 3:
        Display the inspection history, warranty decision history,
        and updated financial information.

        Expected result:
            - The original inspection remains available.
            - The original rejected warranty claim remains available.
            - A new approved warranty claim is created.
            - The current customer charge becomes zero.
*/

PROMPT
PROMPT ===============================================================
PROMPT    AFTER INSPECTION CORRECTION
PROMPT ===============================================================
PROMPT

SELECT
    inspection_id,
    job_id,
    revision_no,
    accidental_damage,
    findings
FROM
    inspections
WHERE
    job_id = 1001
ORDER BY
    revision_no;


SELECT
    claim_id,
    event_id,
    decision,
    justification,
    customer_charge
FROM
    warranty_claims
WHERE
    job_id = 1001
ORDER BY
    claim_id;


SELECT
    job_id,
    labor_cost,
    parts_cost,
    customer_charge
FROM
    repair_jobs
WHERE
    job_id = 1001;


/*
==============================================================================
    DEMO B. REPAIR PART QUANTITY REVISION
==============================================================================

    Purpose:
        Demonstrates how changing the quantity of an assigned repair
        part automatically recalculates the repair estimate and
        generates a new warranty decision.

    Repair information:
        Job ID     : 1002
        Part ID    : 302 (Battery)
        Staff ID   : 2
        Unit Price : 1200

    Scenario:
        The repair originally required one battery.
        Further diagnosis determines that two batteries are needed.

    Expected transformation:

    +----------------------+------------------+------------------+
    | Property             | Before           | After            |
    +----------------------+------------------+------------------+
    | Battery Quantity     | 1                | 2                |
    | Unit Price           | 1200             | 1200             |
    | Labor Cost           | 800              | 800              |
    | Parts Cost           | 1200             | 2400             |
    | Customer Charge      | 2000             | 3200             |
    +----------------------+------------------+------------------+

    Calculation:
        Parts Cost      = 2 * 1200
                        = 2400

        Repair Estimate = Labor Cost + Parts Cost
                        = 800 + 2400
                        = 3200

        Customer Charge = 3200 (Warranty rejected)

    Provenance demonstrated:
        How Provenance and cascading change tracking.
*/

PROMPT
PROMPT ================================================================
PROMPT    DEMO B - REPAIR PART QUANTITY REVISION
PROMPT ================================================================
PROMPT


/*
    Step 1:
        Increase the assigned battery quantity from one to two.

        The set_repair_part procedure is expected to update the
        assigned quantity, recalculate the repair costs, and
        preserve a new warranty decision.
*/

PROMPT Updating battery quantity to two units...
PROMPT

BEGIN
    repair_api.set_repair_part(
        2,
        'Battery repair now needs two units',
        1002,
        302,
        2
    );
END;
/

COMMIT;


/*
    Step 2:
        Display the updated repair parts and financial information.

        Expected result:
            Battery quantity : 2
            Parts cost       : 2400
            Labor cost       : 800
            Customer charge  : 3200
*/

PROMPT
PROMPT ===============================================================
PROMPT    UPDATED REPAIR PARTS AND ESTIMATE
PROMPT ===============================================================
PROMPT

SELECT
    job_id,
    part_id,
    quantity,
    unit_price
FROM
    repair_parts
WHERE
    job_id = 1002;


SELECT
    job_id,
    labor_cost,
    parts_cost,
    customer_charge
FROM
    repair_jobs
WHERE
    job_id = 1002;


/*
==============================================================================
    DEMO C. CATALOG PRICE HISTORY AND ASSIGNED PRICE PRESERVATION
==============================================================================

    Purpose:
        Demonstrates that updating the current catalog price of a
        part does not modify previously agreed repair prices or
        historical warranty decision inputs.

    Part information:
        Part ID       : 302 (Battery)
        Staff ID      : 1
        Original Price: 1200
        Updated Price : 1500

    Scenario:
        The supplier increases the battery price from 1200 to 1500.

        Existing repair jobs must retain their previously assigned
        unit price rather than automatically adopting the new
        catalog price.

    Price storage:

        PARTS.catalog_price:
            Stores the current catalog price.

        REPAIR_PARTS.unit_price:
            Stores the previously agreed repair price.

        DECISION_PARTS.unit_price_used:
            Stores the historical price used in a warranty decision.

    Expected transformation:

    +-----------------------------+---------------+---------------+
    | Property                    | Before        | After         |
    +-----------------------------+---------------+---------------+
    | Current Catalog Price       | 1200          | 1500          |
    | Existing Agreed Unit Price  | 1200          | 1200          |
    | Existing Parts Cost         | 2400          | 2400          |
    | Existing Customer Charge    | 3200          | 3200          |
    +-----------------------------+---------------+---------------+

    Provenance demonstrated:
        Historical attribute tracking and source value preservation.
*/

PROMPT
PROMPT ================================================================
PROMPT    DEMO C - CATALOG PRICE HISTORY
PROMPT ================================================================
PROMPT


/*
    Step 1:
        Update the battery's current catalog price to 1500.

        The original catalog price should remain available through
        the audit log.
*/

PROMPT Updating battery catalog price from 1200 to 1500...
PROMPT

BEGIN
    repair_api.update_part_price(
        1,
        'Supplier increased battery price',
        302,
        1500
    );
END;
/

COMMIT;


/*
    Step 2:
        Compare the current catalog price with the previously
        assigned repair prices.

        Expected result:
            Current catalog price : 1500
            Agreed repair price   : 1200
*/

PROMPT
PROMPT ===============================================================
PROMPT    CURRENT CATALOG PRICE VERSUS AGREED REPAIR PRICE
PROMPT ===============================================================
PROMPT

SELECT
    p.part_id,
    p.catalog_price,
    r.job_id,
    r.unit_price AS agreed_repair_price
FROM
    parts p
JOIN
    repair_parts r
    ON r.part_id = p.part_id
WHERE
    p.part_id = 302;


/*
==============================================================================
    DEMO D. REPAIR PART ASSIGNMENT AND REMOVAL
==============================================================================

    Purpose:
        Demonstrates how assigning and subsequently removing a
        repair part changes the current repair estimate while
        preserving the source information used in earlier
        warranty decisions.

    Repair information:
        Job ID    : 1002
        Part ID   : 303 (Charging Port)
        Unit Price: 700

    Scenario:
        A charging port is initially assigned for additional diagnosis.

        After further examination, the supervisor determines that
        replacing the charging port is unnecessary and removes it
        from the current repair assignment.

    Expected transformation:

    +------------------+---------------+---------------+---------------+
    | Property         | Before Adding | After Adding  | After Removal |
    +------------------+---------------+---------------+---------------+
    | Battery Cost     | 2400          | 2400          | 2400          |
    | Port Cost        | 0             | 700           | 0             |
    | Total Parts Cost | 2400          | 3100          | 2400          |
    | Labor Cost       | 800           | 800           | 800           |
    | Customer Charge  | 3200          | 3900          | 3200          |
    +------------------+---------------+---------------+---------------+

    Provenance demonstrated:
        Where and How Provenance, historical source preservation,
        and repair estimate evolution.
*/

PROMPT
PROMPT ================================================================
PROMPT    DEMO D - REPAIR PART ASSIGNMENT AND REMOVAL
PROMPT ================================================================
PROMPT


/*
    Step 1:
        Assign one charging port to repair job 1002.

        Calculation:
            Battery Cost  = 2 * 1200
                          = 2400

            Port Cost     = 1 * 700
                          = 700

            Parts Cost    = 2400 + 700
                          = 3100

            Customer Charge = 3100 + 800
                            = 3900
*/

PROMPT
PROMPT ===============================================================
PROMPT    STEP 1 - ASSIGN CHARGING PORT
PROMPT ===============================================================
PROMPT

BEGIN
    repair_api.set_repair_part(
        2,
        'Add port for additional diagnosis',
        1002,
        303,
        1
    );
END;
/

COMMIT;


/*
    Step 2:
        Display the repair estimate after assigning the charging port.

        Expected result:
            Parts cost      : 3100
            Customer charge : 3900
*/

PROMPT
PROMPT UPDATED ESTIMATE AFTER ADDING CHARGING PORT
PROMPT

SELECT
    job_id,
    parts_cost,
    customer_charge
FROM
    repair_jobs
WHERE
    job_id = 1002;


/*
    Step 3:
        Remove the charging port from the current repair assignment.

        The remove_repair_part procedure is expected to recalculate
        the repair estimate and generate a new warranty decision.

        Previously preserved charging port information must remain
        available in the historical decision sources.
*/

PROMPT
PROMPT ===============================================================
PROMPT    STEP 2 - REMOVE CHARGING PORT
PROMPT ===============================================================
PROMPT

BEGIN
    repair_api.remove_repair_part(
        3,
        'Port replacement ruled unnecessary',
        1002,
        303
    );
END;
/

COMMIT;


/*
    Step 4:
        Display the repair estimate after removing the charging port.

        Calculation:
            Parts Cost      = 2400
            Customer Charge = 800 + 2400
                            = 3200

        Expected result:
            Parts cost      : 2400
            Customer charge : 3200
*/

PROMPT
PROMPT UPDATED ESTIMATE AFTER REMOVING CHARGING PORT
PROMPT

SELECT
    job_id,
    parts_cost,
    customer_charge
FROM
    repair_jobs
WHERE
    job_id = 1002;


/*
    Step 5:
        Display the preserved repair part information used in every
        historical warranty decision for repair job 1002.

        Although the charging port no longer belongs to the current
        repair assignment, its quantity and unit price should remain
        available in the historical DECISION_PARTS records.

        Expected estimate history:

        +-------------------+-------------------------+-----------------+
        | Stage             | Assigned Parts          | Customer Charge |
        +-------------------+-------------------------+-----------------+
        | Initial Estimate  | One battery             | 2000            |
        | Quantity Revision | Two batteries           | 3200            |
        | Port Assignment   | Two batteries, one port | 3900            |
        | Port Removal      | Two batteries           | 3200            |
        +-------------------+-------------------------+-----------------+

        This demonstrates that historical estimates can still be
        reconstructed even when the current repair assignment changes.
*/

PROMPT
PROMPT ===============================================================
PROMPT    HISTORICAL WARRANTY DECISION SOURCES
PROMPT ===============================================================
PROMPT

SELECT
    c.claim_id,
    d.part_id,
    d.part_name_used,
    d.quantity_used,
    d.unit_price_used
FROM
    warranty_claims c
JOIN
    decision_parts d
    ON d.claim_id = c.claim_id
WHERE
    c.job_id = 1002
ORDER BY
    c.claim_id,
    d.part_id;


/*
==============================================================================
    DEMO E. COMPLETE RECORD LIFECYCLE AUDITING
==============================================================================

    Purpose:
        Demonstrates how the database preserves the complete recorded
        lifecycle of a record, even after that record has been deleted
        from its original table.

    Temporary catalog item:
        Part ID       : 399
        Part Name     : Temporary demo component
        Initial Price : 450
        Updated Price : 500
        Staff ID      : 1

    Scenario:
        1. Insert a temporary catalog item.
        2. Update its catalog price.
        3. Delete the catalog item.
        4. Retrieve its complete audit history.

    All three operations are performed within a single provenance
    event, allowing their audit records to be grouped together.

    Expected audit history:

    +----------------+----------------+----------------+
    | Operation Type | Old Price      | New Price      |
    +----------------+----------------+----------------+
    | INSERT         | NULL           | 450            |
    | UPDATE         | 450            | 500            |
    | DELETE         | 500            | NULL           |
    +----------------+----------------+----------------+

    Expected final state:
        Current PARTS table : No record with part ID 399.
        AUDIT_LOG table     : INSERT, UPDATE, and DELETE records remain.

    Provenance demonstrated:
        Record lifecycle auditing and event-based change tracking.
*/

PROMPT
PROMPT ================================================================
PROMPT    DEMO E - COMPLETE RECORD LIFECYCLE AUDITING
PROMPT ================================================================
PROMPT


/*
    Step 1:
        Perform the complete lifecycle of the temporary catalog item.

        SAVEPOINT:
            Establishes a transaction position that can be restored
            if any operation fails.

        provenance_ctx.begin_event:
            Establishes the responsible staff member, operation reason,
            and shared provenance event context.

        provenance_ctx.end_event:
            Clears the active provenance context after the operations
            have completed.

        Exception handling:
            If an unexpected error occurs, roll back the changes to
            the savepoint, clear the provenance context, and rethrow
            the exception.
*/

PROMPT Performing INSERT, UPDATE, and DELETE operations...
PROMPT

BEGIN

    SAVEPOINT temporary_catalog_item;


    /*
        Establish the provenance context for all three operations.
    */

    provenance_ctx.begin_event(
        1,
        'Demonstrate lifecycle of an unused catalog entry'
    );


    /*
        Operation 1:
            Insert a temporary catalog item with a price of 450.
    */

    INSERT INTO parts
    VALUES (
        399,
        'Temporary demo component',
        450
    );


    /*
        Operation 2:
            Update the catalog price from 450 to 500.
    */

    UPDATE
        parts
    SET
        catalog_price = 500
    WHERE
        part_id = 399;


    /*
        Operation 3:
            Delete the temporary catalog item.
    */

    DELETE FROM
        parts
    WHERE
        part_id = 399;


    /*
        Clear the provenance context after successful execution.
    */

    provenance_ctx.end_event;


EXCEPTION
    WHEN OTHERS THEN

        ROLLBACK TO temporary_catalog_item;

        provenance_ctx.end_event;

        RAISE;

END;
/

COMMIT;


/*
    Step 2:
        Check whether the temporary catalog item still exists.

        Expected result:
            No rows returned.

        The catalog item has been deleted successfully.
*/

PROMPT
PROMPT ===============================================================
PROMPT    CURRENT CATALOG RECORD
PROMPT    Expected result: No rows
PROMPT ===============================================================
PROMPT

SELECT
    *
FROM
    parts
WHERE
    part_id = 399;


/*
    Step 3:
        Retrieve the complete recorded history of the deleted item.

        Audit information:
            audit_id       : Unique audit record identifier.
            operation_type : INSERT, UPDATE, or DELETE.
            old_data       : Record state before the operation.
            new_data       : Record state after the operation.

        Expected result:
            The audit history contains all three operations,
            even though the original catalog item no longer exists.
*/

PROMPT
PROMPT ===============================================================
PROMPT    PRESERVED AUDIT HISTORY OF DELETED RECORD
PROMPT ===============================================================
PROMPT

SELECT
    audit_id,
    operation_type,
    old_data,
    new_data
FROM
    audit_log
WHERE
    table_name = 'PARTS'
    AND row_key = '399'
ORDER BY
    audit_id;


/*
==============================================================================
    02. EXPECTED FINAL DATABASE STATE
==============================================================================

    After completing all five demonstrations successfully, the
    project database should contain the following financial results.

    +----------+--------------+--------------+-----------------+
    | Job ID   | Labor Cost   | Parts Cost   | Customer Charge |
    +----------+--------------+--------------+-----------------+
    | 1001     | 1700         | 2500         | 0               |
    | 1002     | 800          | 2400         | 3200            |
    | 1003     | 500          | 0            | 0               |
    +----------+--------------+--------------+-----------------+


    Additional expected results:

    +------------------------------------------+------------------+
    | Database Property                        | Expected State   |
    +------------------------------------------+------------------+
    | Latest Warranty Decision for Job 1001    | APPROVED         |
    | Previous Rejection of Job 1001           | Preserved        |
    | Battery Catalog Price                    | 1500             |
    | Previously Assigned Battery Price        | 1200             |
    | Battery Quantity for Job 1002            | 2                |
    | Current Charging Port Assignment         | Removed          |
    | Historical Charging Port Evidence        | Preserved        |
    | Temporary Catalog Part 399               | Deleted          |
    | Audit History of Part 399                | Preserved        |
    +------------------------------------------+------------------+

    These are expected results for the initial sample data.
    Use the verification script to check the actual database state.

==============================================================================
*/


/*
==============================================================================
    03. DEMONSTRATION COMPLETION
==============================================================================

    The five demonstrations illustrate the following capabilities:

        A. Inspection correction and decision history preservation.
        B. Automatic repair estimate recalculation.
        C. Catalog price history and agreed price preservation.
        D. Historical source preservation after part removal.
        E. Complete record lifecycle auditing.

    All successful demonstration transactions have been committed.

    The provenance and verification scripts can now be executed
    to inspect, explain, reconstruct, and validate the resulting
    database state.
*/

PROMPT
PROMPT ================================================================
PROMPT    DATABASE DEMONSTRATION COMPLETED
PROMPT ================================================================
PROMPT
PROMPT Total demonstrations executed: 5
PROMPT
PROMPT Demo A - Inspection correction
PROMPT Demo B - Repair part quantity revision
PROMPT Demo C - Catalog price history
PROMPT Demo D - Repair part assignment and removal
PROMPT Demo E - Complete record lifecycle auditing
PROMPT
PROMPT Demonstration transactions have been committed.
PROMPT Review the displayed results against the expected results.
PROMPT Run the provenance and verification scripts next.
PROMPT