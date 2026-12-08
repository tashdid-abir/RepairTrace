/*
==============================================================================
                         DATABASE EDGE-CASE TESTING
==============================================================================

Purpose:
    This file performs automated edge-case testing to verify that the
    database correctly handles boundary conditions, invalid inputs,
    warranty decisions, historical evidence protection, audit logging,
    and transaction rollback.

    Each test prints a PASS message if the expected result is obtained.
    Otherwise, an error is raised and the testing process stops.

    All temporary database changes are rolled back at the end of
    testing to preserve the original project data.

How to run:
    1. Open the project folder in VS Code.
    2. Open the terminal in the directory containing this file.
    3. Connect to the Oracle database using SQL*Plus:

        sqlplus repair_project@localhost:1521/XEPDB1

    4. Execute the file using @ followed by its filename.

Requirements:
    - SQL*Plus must be installed.
    - install.sql must have been executed successfully.
    - The required sample data must exist.
    - The temporary IDs used by these tests must be available.
    - There must be no other uncommitted work in the current session.

Note:
    This script does not execute a COMMIT.
    Identity sequences can have gaps after rollback; no generated ID is assumed.
    The temporary test data is rolled back after testing.

==============================================================================
*/


/*
==============================================================================
    01. EXECUTION CONFIGURATION
==============================================================================
*/

WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT FAILURE ROLLBACK

SET SERVEROUTPUT ON
SET DEFINE OFF
SET SQLBLANKLINES ON

PROMPT
PROMPT ================================================================
PROMPT    DATABASE EDGE-CASE TESTING
PROMPT ================================================================
PROMPT


DECLARE

    /*
    ==========================================================================
        02. VARIABLE DECLARATIONS
    ==========================================================================

        v_before   : Number of audit records before testing.
        v_after    : Number of records after an operation.
        v_charge   : Customer's repair charge.
        v_decision : Warranty claim decision.
    */

    v_before    NUMBER;
    v_events_before NUMBER;
    v_claim_id NUMBER;
    v_after     NUMBER;
    v_charge    NUMBER;
    v_decision  VARCHAR2(10);


    /*
    ==========================================================================
        03. ASSERTION HELPER PROCEDURE
    ==========================================================================

        This local procedure verifies whether a test condition is true.

        If the condition is true, it displays a PASS message.
        If the condition is false or NULL, it raises a custom error
        and stops the testing process.
    */

    PROCEDURE assert_true(
        p_ok       IN BOOLEAN,
        p_message  IN VARCHAR2
    )
    IS
    BEGIN
        IF p_ok IS NULL OR NOT p_ok THEN
            RAISE_APPLICATION_ERROR(-20100, p_message);
        END IF;

        DBMS_OUTPUT.PUT_LINE('PASS: ' || p_message);
    END;


BEGIN

    /*
    ==========================================================================
        04. INITIAL TRANSACTION STATE
    ==========================================================================

        Creates a savepoint before performing any test operations.
        Also stores the initial number of audit records for comparison
        after the rollback.
    */

    SAVEPOINT edge_case_start;

    SELECT COUNT(*)
    INTO v_before
    FROM audit_log;

    SELECT COUNT(*) INTO v_events_before FROM provenance_events;


    /*
    ==========================================================================
        TEST 01. WARRANTY EXPIRATION DAY
    ==========================================================================

        Registers a temporary device and creates a repair job on the
        exact warranty expiration date.

        Expected result:
            Warranty decision : APPROVED
            Customer charge   : 0

        The expiration date itself is included in warranty coverage.
        A later inspection date does not change intake eligibility.
    */

    repair_api.register_device(
        1,
        'Boundary example',
        9901,
        101,
        'BOUNDARY-9901',
        'Boundary device',
        DATE '2026-01-01',
        DATE '2026-11-20'
    );

    repair_api.open_job(
        1,
        'On expiry day',
        9901,
        9901,
        DATE '2026-11-20',
        'Example fault',
        100
    );

    repair_api.inspect_job(
        2,
        'Boundary inspection',
        9901,
        'N',
        'No accidental damage.'
    );

    SELECT
        decision,
        customer_charge
    INTO
        v_decision,
        v_charge
    FROM
        warranty_claims
    WHERE
        job_id = 9901
    ORDER BY
        claim_id DESC
    FETCH FIRST 1 ROW ONLY;

    assert_true(
        v_decision = 'APPROVED' AND v_charge = 0,
        'Expiry day is covered'
    );


    /*
    ==========================================================================
        TEST 02. DAY AFTER WARRANTY EXPIRATION
    ==========================================================================

        Creates a repair job one day after the warranty expiration date
        and performs an inspection.

        Expected result:
            Warranty decision : REJECTED
            Customer charge   : 100
    */

    repair_api.open_job(
        1,
        'After expiry day',
        9902,
        9901,
        DATE '2026-11-21',
        'Example fault',
        100
    );

    repair_api.inspect_job(
        2,
        'Expired inspection',
        9902,
        'N',
        'No accidental damage.'
    );

    SELECT
        decision,
        customer_charge
    INTO
        v_decision,
        v_charge
    FROM
        warranty_claims
    WHERE
        job_id = 9902
    ORDER BY
        claim_id DESC
    FETCH FIRST 1 ROW ONLY;

    assert_true(
        v_decision = 'REJECTED' AND v_charge = 100,
        'Day after expiry is rejected'
    );


    /*
    ==========================================================================
        TEST 03. MISSING INSPECTION EVIDENCE
    ==========================================================================

        Creates a repair job without performing an inspection.
        Attempts to evaluate its warranty claim directly.

        Expected result:
            Warranty evaluation is rejected.
            Expected error code: -20010
    */

    repair_api.open_job(
        1,
        'Missing evidence case',
        9903,
        9901,
        DATE '2026-11-20',
        'Example fault',
        100
    );

    BEGIN
        repair_api.evaluate_claim(
            2,
            'Missing inspection check',
            9903
        );

        RAISE_APPLICATION_ERROR(
            -20101,
            'Missing inspection was accepted'
        );

    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -20010 THEN
                RAISE;
            END IF;

            DBMS_OUTPUT.PUT_LINE(
                'PASS: Missing inspection rejected'
            );
    END;


    /*
    ==========================================================================
        TEST 04. INVALID PART QUANTITY
    ==========================================================================

        Attempts to assign a repair part with a quantity of zero.

        Expected result:
            Zero quantity is rejected.
            Expected error code: -20015
    */

    BEGIN
        repair_api.set_repair_part(
            2,
            'Invalid quantity check',
            9901,
            301,
            0
        );

        RAISE_APPLICATION_ERROR(
            -20102,
            'Invalid quantity was accepted'
        );

    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -20015 THEN
                RAISE;
            END IF;

            DBMS_OUTPUT.PUT_LINE(
                'PASS: Zero quantity rejected'
            );
    END;


    /*
    ==========================================================================
        TEST 05. NEGATIVE LABOR CHARGE
    ==========================================================================

        Attempts to assign a negative labor charge to a repair job.

        Expected result:
            Negative labor charge is rejected.
            Expected error code: -20017
    */

    BEGIN
        repair_api.set_labor(
            2,
            'Invalid labor check',
            9901,
            -1
        );

        RAISE_APPLICATION_ERROR(
            -20103,
            'Negative labor was accepted'
        );

    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -20017 THEN
                RAISE;
            END IF;

            DBMS_OUTPUT.PUT_LINE(
                'PASS: Negative labor rejected'
            );
    END;


    /*
    ==========================================================================
        TEST 06. UNKNOWN STAFF MEMBER
    ==========================================================================

        Attempts to modify a repair job using a nonexistent staff ID.

        Expected result:
            Unknown staff member is rejected.
            Expected error code: -2291

        ORA-02291 indicates a foreign key constraint violation caused
        by a missing referenced parent record.
    */

    BEGIN
        repair_api.set_labor(
            999999,
            'Unknown actor check',
            9901,
            100
        );

        RAISE_APPLICATION_ERROR(
            -20104,
            'Unknown staff was accepted'
        );

    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -2291 THEN
                RAISE;
            END IF;

            DBMS_OUTPUT.PUT_LINE(
                'PASS: Unknown staff rejected'
            );
    END;


    /*
    ==========================================================================
        TEST 07. HISTORICAL EVIDENCE PROTECTION
    ==========================================================================

        Attempts to overwrite existing inspection findings.

        This verifies that historical inspection records are protected
        against unauthorized modification, preserving the integrity
        of evidence used in warranty decisions.

        Expected result:
            Historical evidence modification is rejected.
            Expected error code: -20004
    */

    provenance_ctx.begin_event(
        1,
        'Attempt historical evidence update'
    );

    BEGIN
        UPDATE
            inspections
        SET
            findings = 'Overwrite attempt'
        WHERE
            job_id = 9901;

        RAISE_APPLICATION_ERROR(
            -20105,
            'Historical evidence update was accepted'
        );

    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -20004 THEN
                RAISE;
            END IF;

            DBMS_OUTPUT.PUT_LINE(
                'PASS: Historical evidence cannot be overwritten'
            );
    END;

    provenance_ctx.end_event;


    /*
    ==========================================================================
        TEST 08. MULTIROW AUDIT LOGGING
    ==========================================================================

        Inserts two temporary parts and updates both records using
        a single UPDATE statement.

        This verifies that the audit triggers record every affected
        row individually, rather than recording only one entry for
        the entire SQL statement.

        Expected result:
            Number of UPDATE audit records: 2
    */

    provenance_ctx.begin_event(
        1,
        'Multirow audit check'
    );

    INSERT INTO parts
    VALUES (9901, 'Multirow A', 10);

    INSERT INTO parts
    VALUES (9902, 'Multirow B', 20);

    UPDATE
        parts
    SET
        catalog_price = catalog_price + 1
    WHERE
        part_id IN (9901, 9902);

    provenance_ctx.end_event;

    SELECT COUNT(*)
    INTO v_after
    FROM audit_log
    WHERE
        table_name = 'PARTS'
        AND row_key IN ('9901', '9902')
        AND operation_type = 'UPDATE';

    assert_true(
        v_after = 2,
        'Multirow update creates two audit records'
    );


    /*
==============================================================================
    TEST 09. FRACTIONAL QUANTITY REJECTED BY API
==============================================================================

Expected Oracle error: -20015. All successful setup is rolled back at the end.
*/

    BEGIN
        repair_api.set_repair_part(2,'Fractional input check',9901,301,1.5);
        RAISE_APPLICATION_ERROR(-20209,'Expected error was not raised: Fractional quantity rejected by API');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE<>-20015 THEN
                RAISE;
            END IF;
            DBMS_OUTPUT.PUT_LINE('PASS: Fractional quantity rejected by API');
    END;

/*
==============================================================================
    TEST 10. OVERSIZED QUANTITY REJECTED BY API
==============================================================================

Expected Oracle error: -20015. All successful setup is rolled back at the end.
*/

    BEGIN
        repair_api.set_repair_part(2,'Quantity range check',9901,301,1000000);
        RAISE_APPLICATION_ERROR(-20210,'Expected error was not raised: Oversized quantity rejected by API');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE<>-20015 THEN
                RAISE;
            END IF;
            DBMS_OUTPUT.PUT_LINE('PASS: Oversized quantity rejected by API');
    END;

/*
==============================================================================
    TEST 11. DIRECT FRACTIONAL ASSIGNMENT REJECTED BY SCHEMA
==============================================================================

Expected Oracle error: -2290. All successful setup is rolled back at the end.
*/

    provenance_ctx.begin_event(1,'Direct fractional assignment rejected by schema');

    BEGIN
        INSERT INTO repair_parts(job_id,part_id,quantity,unit_price)
        VALUES(9901,301,1.5,2500);
        RAISE_APPLICATION_ERROR(-20211,'Expected error was not raised: Direct fractional assignment rejected by schema');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE<>-2290 THEN
                RAISE;
            END IF;
            DBMS_OUTPUT.PUT_LINE('PASS: Direct fractional assignment rejected by schema');
    END;

    provenance_ctx.end_event;

/*
==============================================================================
    TEST 12. DIRECT FRACTIONAL SNAPSHOT REJECTED BY SCHEMA
==============================================================================

Expected Oracle error: -2290. All successful setup is rolled back at the end.
*/

    SELECT claim_id INTO v_claim_id FROM warranty_claims
    WHERE job_id=9901 ORDER BY claim_id DESC FETCH FIRST 1 ROW ONLY;

    provenance_ctx.begin_event(1,'Direct fractional snapshot rejected by schema');

    BEGIN
        INSERT INTO decision_parts(claim_id,repair_part_id,part_id,part_name_used,quantity_used,unit_price_used)
        VALUES(v_claim_id,999999,301,'Fractional snapshot',1.5,2500);
        RAISE_APPLICATION_ERROR(-20212,'Expected error was not raised: Direct fractional snapshot rejected by schema');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE<>-2290 THEN
                RAISE;
            END IF;
            DBMS_OUTPUT.PUT_LINE('PASS: Direct fractional snapshot rejected by schema');
    END;

    provenance_ctx.end_event;

/*
==============================================================================
    TEST 13. TRACKED CHANGE WITHOUT EVENT IS REJECTED
==============================================================================

Expected Oracle error: -20003. All successful setup is rolled back at the end.
*/

    BEGIN
        UPDATE parts SET catalog_price=catalog_price WHERE part_id=301;
        RAISE_APPLICATION_ERROR(-20213,'Expected error was not raised: Tracked change without event is rejected');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE<>-20003 THEN
                RAISE;
            END IF;
            DBMS_OUTPUT.PUT_LINE('PASS: Tracked change without event is rejected');
    END;

/*
==============================================================================
    TEST 14. PRIMARY KEY CHANGE IS REJECTED
==============================================================================

Expected Oracle error: -20005. All successful setup is rolled back at the end.
*/

    provenance_ctx.begin_event(1,'Primary key change is rejected');

    BEGIN
        UPDATE parts SET part_id=9911 WHERE part_id=301;
        RAISE_APPLICATION_ERROR(-20214,'Expected error was not raised: Primary key change is rejected');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE<>-20005 THEN
                RAISE;
            END IF;
            DBMS_OUTPUT.PUT_LINE('PASS: Primary key change is rejected');
    END;

    provenance_ctx.end_event;

/*
==============================================================================
    TEST 15. PROVENANCE EVENT HISTORY IS PROTECTED
==============================================================================

Expected Oracle error: -20006. All successful setup is rolled back at the end.
*/

    BEGIN
        UPDATE provenance_events SET reason='Overwrite attempt';
        RAISE_APPLICATION_ERROR(-20215,'Expected error was not raised: Provenance event history is protected');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE<>-20006 THEN
                RAISE;
            END IF;
            DBMS_OUTPUT.PUT_LINE('PASS: Provenance event history is protected');
    END;

/*
==============================================================================
    TEST 16. AUDIT LOG HISTORY IS PROTECTED
==============================================================================

Expected Oracle error: -20006. All successful setup is rolled back at the end.
*/

    BEGIN
        DELETE FROM audit_log WHERE audit_id=-1;
        RAISE_APPLICATION_ERROR(-20216,'Expected error was not raised: Audit log history is protected');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE<>-20006 THEN
                RAISE;
            END IF;
            DBMS_OUTPUT.PUT_LINE('PASS: Audit log history is protected');
    END;

/*
    ==========================================================================
        TEST 17. TRANSACTION AND AUDIT ROLLBACK
    ==========================================================================

        Rolls back all temporary database changes to the savepoint
        created at the beginning of the testing process.

        Compares the number of audit records before and after testing
        to verify that the audit records are rolled back along with
        the business operations.

        Expected result:
            Final audit count = Initial audit count
    */

    ROLLBACK TO edge_case_start;

    SELECT COUNT(*)
    INTO v_after
    FROM audit_log;

    assert_true(
        v_after = v_before,
        'Rollback removes business changes and their audit records'
    );


    /*
    ==========================================================================
        TEST 18. TEMPORARY REPAIR JOB CLEANUP
    ==========================================================================

        Checks whether the temporary repair jobs created during
        testing still exist after the rollback.

        Expected result:
            Number of remaining temporary repair jobs: 0
    */

    SELECT COUNT(*)
    INTO v_after
    FROM repair_jobs
    WHERE
        job_id IN (9901, 9902, 9903);

    assert_true(
        v_after = 0,
        'Temporary edge-case jobs were removed by rollback'
    );



    /*
    ======================================================================
        TEST 19. PROVENANCE EVENT ROLLBACK
    ======================================================================
    */
    SELECT COUNT(*) INTO v_after FROM provenance_events;
    assert_true(v_after=v_events_before,'Rollback also removes temporary provenance events');

/*
==============================================================================
    05. GLOBAL EXCEPTION HANDLING
==============================================================================

    If an unexpected error occurs during any test:

        1. Roll back the temporary database changes.
        2. Clear the active provenance context.
        3. Rethrow the exception to report the failure.

    This ensures that the script attempts to clean up even when
    a test fails unexpectedly.
*/

EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO edge_case_start;
        provenance_ctx.end_event;
        RAISE;

END;
/


/*
==============================================================================
    06. TESTING COMPLETION
==============================================================================
*/

PROMPT
PROMPT ================================================================
PROMPT    ALL EDGE-CASE TESTS PASSED SUCCESSFULLY
PROMPT ================================================================
PROMPT
PROMPT Total tests passed: 19
PROMPT Temporary test data has been rolled back.
PROMPT