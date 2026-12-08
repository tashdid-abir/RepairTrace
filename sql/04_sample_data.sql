/*
==============================================================================
                        INITIAL SAMPLE DATA INSTALLATION
==============================================================================

Purpose:
    This file populates the repair and warranty management database
    with fictional customers, staff members, devices, repair jobs,
    repair parts, and inspection records.

    It establishes the initial warranty decisions and repair estimates
    while generating the associated provenance and audit records.

    All people, devices, and dates are synthetic.
    All monetary amounts are in BDT (Bangladeshi Taka).

How to run:
    This file is automatically executed by install.sql:

        @@04_sample_data.sql

    Therefore, manual execution is not normally required.

    If executing manually:
        1. Open the VS Code terminal in the directory containing this file.
        2. Connect to Oracle using SQL*Plus:

            sqlplus repair_project@localhost:1521/XEPDB1

        3. Execute the following command:

            @04_sample_data.sql

Requirements:
    - SQL*Plus must be installed.
    - 01_create_tables.sql must have been executed successfully.
    - 02_audit_triggers.sql must have been executed successfully.
    - 03_repair_procedures.sql must have been executed successfully.
    - The initial sample records must not already exist.

Note:
    Run this script only once.
    Repeated execution may cause primary key constraint violations.


==============================================================================
                            SAMPLE DATA SUMMARY
==============================================================================

+-------------------------+----------+----------------------------------------+
| Entity                  | Quantity | Purpose                                |
+-------------------------+----------+----------------------------------------+
| Customers               | 3        | Establish device ownership             |
| Staff                   | 3        | Establish responsible actors           |
| Catalog Parts           | 3        | Establish available repair components  |
| Devices                 | 3        | Register customer devices              |
| Repair Jobs             | 3        | Store repair requests                  |
| Repair Part Assignments | 2        | Assign replacement components          |
| Inspections             | 3        | Establish warranty evidence            |
| Warranty Decisions      | 3        | Establish initial warranty outcomes    |
+-------------------------+----------+----------------------------------------+

    The warranty decision count is an expected result.
    Provenance events, audit records, and historical source snapshots
    are generated automatically through the procedures and triggers.

==============================================================================
*/


/*
==============================================================================
    01. EXECUTION CONFIGURATION
==============================================================================

    WHENEVER SQLERROR:
        Stops execution and rolls back uncommitted changes if an
        unhandled SQL error occurs.

    SET DEFINE OFF:
        Disables substitution variables using the ampersand (&).

    SET SERVEROUTPUT ON:
        Enables messages generated using DBMS_OUTPUT.PUT_LINE().
*/

WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT FAILURE ROLLBACK

SET DEFINE OFF
SET SQLBLANKLINES ON
SET SERVEROUTPUT ON


/*
==============================================================================
    02. INSERT SAMPLE CUSTOMERS
==============================================================================

    Creates three fictional customers who will own the registered
    devices in the repair management system.

    +-------------+-------------------+------------------+
    | Customer ID | Customer Name     | Reference        |
    +-------------+-------------------+------------------+
    | 101         | Amina Rahman      | DEMO-101         |
    | 102         | Rafi Hasan        | DEMO-102         |
    | 103         | Mita Das          | DEMO-103         |
    +-------------+-------------------+------------------+
*/

PROMPT
PROMPT ================================================================
PROMPT    INSERTING SAMPLE CUSTOMERS
PROMPT ================================================================
PROMPT

INSERT INTO customers
VALUES (101, 'Amina Rahman', 'DEMO-101');

INSERT INTO customers
VALUES (102, 'Rafi Hasan', 'DEMO-102');

INSERT INTO customers
VALUES (103, 'Mita Das', 'DEMO-103');


/*
==============================================================================
    03. INSERT SAMPLE STAFF MEMBERS
==============================================================================

    Creates three fictional staff members with different roles.

    +----------+-------------------+-------------------+
    | Staff ID | Staff Name        | Role              |
    +----------+-------------------+-------------------+
    | 1        | Sadia Ahmed       | SERVICE_ADVISOR   |
    | 2        | Tanvir Islam      | TECHNICIAN        |
    | 3        | Farhana Ali       | SUPERVISOR        |
    +----------+-------------------+-------------------+

    Intended responsibilities:

        SERVICE_ADVISOR:
            Registers devices, opens repair jobs, and manages
            the repair parts catalog.

        TECHNICIAN:
            Performs inspections and assigns repair parts.

        SUPERVISOR:
            Reviews inspection evidence and supervises repairs.

    Staff IDs are used to identify the responsible actors in
    provenance events and audit records.
*/

PROMPT
PROMPT ================================================================
PROMPT    INSERTING SAMPLE STAFF MEMBERS
PROMPT ================================================================
PROMPT

INSERT INTO staff
VALUES (1, 'Sadia Ahmed', 'SERVICE_ADVISOR');

INSERT INTO staff
VALUES (2, 'Tanvir Islam', 'TECHNICIAN');

INSERT INTO staff
VALUES (3, 'Farhana Ali', 'SUPERVISOR');


/*
==============================================================================
    04. INITIALIZE THE REPAIR PARTS CATALOG
==============================================================================

    Creates the initial catalog of replacement components.

    +---------+------------------------+---------------------+
    | Part ID | Part Name              | Catalog Price (BDT) |
    +---------+------------------------+---------------------+
    | 301     | Display assembly       | 2500                |
    | 302     | Replacement battery    | 1200                |
    | 303     | Charging port          | 700                 |
    +---------+------------------------+---------------------+

    All three insertions are performed within a single provenance
    event so that their audit records share the same event ID.

    provenance_ctx.begin_event:
        Establishes the responsible staff member, operation reason,
        and active provenance event context.

    provenance_ctx.end_event:
        Clears the active provenance context.

    Exception handling:
        If an error occurs, the provenance context is cleared
        and the exception is rethrown.
*/

PROMPT
PROMPT ================================================================
PROMPT    INITIALIZING THE REPAIR PARTS CATALOG
PROMPT ================================================================
PROMPT

BEGIN
    provenance_ctx.begin_event(
        1,
        'Load the initial parts catalog'
    );

    INSERT INTO parts
    VALUES (301, 'Display assembly', 2500);

    INSERT INTO parts
    VALUES (302, 'Replacement battery', 1200);

    INSERT INTO parts
    VALUES (303, 'Charging port', 700);

    provenance_ctx.end_event;

EXCEPTION
    WHEN OTHERS THEN
        provenance_ctx.end_event;
        RAISE;
END;
/


/*
==============================================================================
    05. INITIALIZE DEVICES, REPAIR JOBS, AND INSPECTIONS
==============================================================================

    Uses the REPAIR_API package to register devices, open repair jobs,
    assign repair parts, and perform initial inspections.

    Using the business procedures instead of direct INSERT statements
    allows the database to apply its validation rules, provenance
    mechanisms, auditing logic, and warranty calculations.
*/

PROMPT
PROMPT ================================================================
PROMPT    INITIALIZING DEVICES AND REPAIR JOBS
PROMPT ================================================================
PROMPT

BEGIN

    /*
    ==========================================================================
        STEP 1. REGISTER CUSTOMER DEVICES
    ==========================================================================

        Registers three devices belonging to the sample customers.

        +-----------+-------------+----------+------------+------------+
        | Device ID | Customer ID | Model    | Purchase   | Expiry     |
        +-----------+-------------+----------+------------+------------+
        | 201       | 101         | Phone A  | 2026-01-10 | 2027-01-10 |
        | 202       | 102         | Phone B  | 2024-01-01 | 2025-01-01 |
        | 203       | 103         | Tablet C | 2026-02-01 | 2027-02-01 |
        +-----------+-------------+----------+------------+------------+

        register_device arguments:
            1. Responsible staff ID
            2. Operation reason
            3. Device ID
            4. Customer ID
            5. Device serial number
            6. Device name or model
            7. Purchase date
            8. Warranty expiration date
    */

    DBMS_OUTPUT.PUT_LINE('Registering customer devices...');

    repair_api.register_device(
        1,
        'Register Amina device',
        201,
        101,
        'DEMO-SN-201',
        'Phone A',
        DATE '2026-01-10',
        DATE '2027-01-10'
    );

    repair_api.register_device(
        1,
        'Register Rafi device',
        202,
        102,
        'DEMO-SN-202',
        'Phone B',
        DATE '2024-01-01',
        DATE '2025-01-01'
    );

    repair_api.register_device(
        1,
        'Register Mita device',
        203,
        103,
        'DEMO-SN-203',
        'Tablet C',
        DATE '2026-02-01',
        DATE '2027-02-01'
    );


    /*
    ==========================================================================
        STEP 2. OPEN INITIAL REPAIR JOBS
    ==========================================================================

        Creates three repair jobs for the registered devices.

        +--------+-----------+------------------+------------------+
        | Job ID | Device ID | Reported Problem | Labor Cost (BDT) |
        +--------+-----------+------------------+------------------+
        | 1001   | 201       | Screen fails     | 1700             |
        | 1002   | 202       | Battery fails    | 800              |
        | 1003   | 203       | Charging fails   | 500              |
        +--------+-----------+------------------+------------------+

        All repair jobs have the same intake date: 2026-11-20.

        open_job arguments:
            1. Responsible staff ID
            2. Operation reason
            3. Repair job ID
            4. Device ID
            5. Repair intake date
            6. Reported problem
            7. Labor cost
    */

    DBMS_OUTPUT.PUT_LINE('Opening initial repair jobs...');

    repair_api.open_job(
        1,
        'Open screen repair',
        1001,
        201,
        DATE '2026-11-20',
        'Screen fails',
        1700
    );

    repair_api.open_job(
        1,
        'Open battery repair',
        1002,
        202,
        DATE '2026-11-20',
        'Battery fails',
        800
    );

    repair_api.open_job(
        1,
        'Open charging diagnosis',
        1003,
        203,
        DATE '2026-11-20',
        'Charging fails',
        500
    );


    /*
    ==========================================================================
        STEP 3. ASSIGN INITIAL REPAIR PARTS
    ==========================================================================

        Assigns replacement components to the repair jobs.

        +--------+---------+---------------------+-----+------------+
        | Job ID | Part ID | Part Name           | Qty | Unit Price |
        +--------+---------+---------------------+-----+------------+
        | 1001   | 301     | Display assembly    | 1   | 2500       |
        | 1002   | 302     | Replacement battery | 1   | 1200       |
        +--------+---------+---------------------+-----+------------+

        Repair job 1003 has no assigned replacement parts.

        set_repair_part arguments:
            1. Responsible staff ID
            2. Operation reason
            3. Repair job ID
            4. Part ID
            5. Quantity

        Cost calculation:
            Parts Cost      = SUM(Quantity * Unit Price)
            Repair Estimate = Labor Cost + Parts Cost
    */

    DBMS_OUTPUT.PUT_LINE('Assigning initial repair parts...');

    repair_api.set_repair_part(
        2,
        'Assign display',
        1001,
        301,
        1
    );

    repair_api.set_repair_part(
        2,
        'Assign battery',
        1002,
        302,
        1
    );


    /*
    ==========================================================================
        STEP 4. PERFORM INITIAL INSPECTIONS
    ==========================================================================

        Performs the initial inspection for each repair job and
        generates the corresponding warranty decisions.

        Warranty approval conditions:
            1. The repair intake date must fall within the warranty period.
            2. The inspection must indicate no accidental damage.

        Customer charge formula:
            APPROVED : 0
            REJECTED : Labor Cost + Parts Cost

        Initial warranty conditions:

        +--------+-----------------+-------------------+-----------+
        | Job ID | Warranty Status | Accidental Damage | Decision  |
        +--------+-----------------+-------------------+-----------+
        | 1001   | Active          | Yes               | REJECTED  |
        | 1002   | Expired         | No                | REJECTED  |
        | 1003   | Active          | No                | APPROVED  |
        +--------+-----------------+-------------------+-----------+

        inspect_job arguments:
            1. Responsible staff ID
            2. Operation reason
            3. Repair job ID
            4. Accidental damage indicator (Y or N)
            5. Inspection findings
    */

    DBMS_OUTPUT.PUT_LINE('Performing initial inspections...');


    /*
        Job 1001:
            Active warranty, but accidental damage is present.
            Expected decision: REJECTED
    */

    repair_api.inspect_job(
        2,
        'Initial inspection records impact damage',
        1001,
        'Y',
        'Initial visual inspection suggests impact damage.'
    );


    /*
        Job 1002:
            Warranty has expired, but no accidental damage is present.
            Expected decision: REJECTED
    */

    repair_api.inspect_job(
        2,
        'Inspect expired-warranty device',
        1002,
        'N',
        'Battery worn. No accidental damage found.'
    );


    /*
        Job 1003:
            Active warranty with no accidental damage.
            Expected decision: APPROVED
    */

    repair_api.inspect_job(
        2,
        'Inspect charging fault',
        1003,
        'N',
        'Manufacturing fault suspected. No accidental damage found.'
    );

END;
/


/*
==============================================================================
    06. COMMIT INITIAL SAMPLE DATA
==============================================================================

    Permanently saves the initial sample records and their associated
    warranty decisions, provenance events, audit records, and historical
    source snapshots.
*/

COMMIT;


/*
==============================================================================
    07. DISPLAY INITIAL DATABASE STATE
==============================================================================

    Displays the initial financial information and warranty decisions
    for the repair jobs.

    Expected initial financial results (BDT):

    +--------+------------+------------+-----------------+-----------------+
    | Job ID | Labor Cost | Parts Cost | Repair Estimate | Customer Charge |
    +--------+------------+------------+-----------------+-----------------+
    | 1001   | 1700       | 2500       | 4200            | 4200            |
    | 1002   | 800        | 1200       | 2000            | 2000            |
    | 1003   | 500        | 0          | 500             | 0               |
    +--------+------------+------------+-----------------+-----------------+


    Expected initial warranty decisions:

    +--------+-----------+------------------------------+-----------------+
    | Job ID | Decision  | Reason                       | Customer Charge |
    +--------+-----------+------------------------------+-----------------+
    | 1001   | REJECTED  | Accidental damage detected   | 4200            |
    | 1002   | REJECTED  | Warranty expired             | 2000            |
    | 1003   | APPROVED  | Eligible for warranty        | 0               |
    +--------+-----------+------------------------------+-----------------+

    These are expected results, not captured execution results.
    The actual query results should be reviewed for verification.
*/

PROMPT
PROMPT ================================================================
PROMPT    INITIAL REPAIR JOB FINANCIAL STATE
PROMPT ================================================================
PROMPT

SELECT
    job_id,
    labor_cost,
    parts_cost,
    customer_charge
FROM
    repair_jobs
ORDER BY
    job_id;


PROMPT
PROMPT ================================================================
PROMPT    INITIAL WARRANTY DECISIONS
PROMPT ================================================================
PROMPT

SELECT
    claim_id,
    job_id,
    decision,
    justification,
    customer_charge
FROM
    warranty_claims
ORDER BY
    claim_id;


/*
==============================================================================
    08. SAMPLE DATA INSTALLATION COMPLETION
==============================================================================
*/

PROMPT
PROMPT ================================================================
PROMPT    SAMPLE DATA INSTALLATION COMPLETED
PROMPT ================================================================
PROMPT
PROMPT Initial sample data has been committed.
PROMPT Review and capture the initial database results.
PROMPT