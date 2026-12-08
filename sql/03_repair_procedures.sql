/*
==============================================================================
    REPAIR AND WARRANTY PROCEDURE INSTALLATION
==============================================================================

    Purpose:
    Create eight public repair operations and three private helper procedures.

    How to run in CMD / SQL*Plus:
    @03_repair_procedures.sql

    Requirements:
    Execute 01_create_tables.sql and 02_audit_triggers.sql first.
    Public business calls use an event and savepoint. Calls do not COMMIT.
    Audit rows share the business transaction and are rolled back with it.
*/


/*
==============================================================================
    EXECUTION CONFIGURATION
==============================================================================
*/

WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT FAILURE ROLLBACK

SET DEFINE OFF
SET SERVEROUTPUT ON
SET SQLBLANKLINES ON


/*
==============================================================================
    01. PACKAGE SPECIFICATION
==============================================================================

    REPAIR_API exposes the following operations. Parameters use explicit IN
    mode.
    Helper procedures declared only in the body are private.
*/

CREATE OR REPLACE PACKAGE repair_api
AS

 PROCEDURE register_device(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_device    IN NUMBER,
   p_customer  IN NUMBER,
   p_serial    IN VARCHAR2,
   p_model     IN VARCHAR2,
   p_purchase  IN DATE,
   p_expiry    IN DATE
 );

 PROCEDURE open_job(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER,
   p_device    IN NUMBER,
   p_intake    IN DATE,
   p_fault     IN VARCHAR2,
   p_labor     IN NUMBER
 );

 PROCEDURE inspect_job(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER,
   p_damage    IN CHAR,
   p_findings  IN VARCHAR2
 );

 PROCEDURE evaluate_claim(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER
 );

 PROCEDURE set_repair_part(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER,
   p_part      IN NUMBER,
   p_quantity  IN NUMBER
 );

 PROCEDURE remove_repair_part(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER,
   p_part      IN NUMBER
 );

 PROCEDURE set_labor(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER,
   p_labor     IN NUMBER
 );

 PROCEDURE update_part_price(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_part      IN NUMBER,
   p_price     IN NUMBER
 );

END repair_api;
/


/*
==============================================================================
    02. PACKAGE BODY
==============================================================================

    Package members are indented one space. Local declarations are two
    spaces deeper. Executable nesting uses tabs.
*/

CREATE OR REPLACE PACKAGE BODY repair_api
AS


 /*
 ==============================================================================
     PROCEDURE : 01 - LOCK JOB
 ==============================================================================

     Private helper. Lock a repair job while a supported operation changes
     its inputs or estimate.
 */

 PROCEDURE lock_job(
   p_job       IN NUMBER
 )
 IS
   v_id NUMBER;
 BEGIN
 	SELECT
 		job_id
 	INTO
 		v_id
 	FROM
 		repair_jobs
 	WHERE
 		job_id=p_job
 	FOR UPDATE;
 END;

 -- Caller holds the job lock. The device lock stabilizes warranty inputs.


 /*
 ==============================================================================
     PROCEDURE : 02 - EVALUATE INTERNAL
 ==============================================================================

     Private helper. Read the latest inspection, apply WARRANTY_V1, preserve
     decision inputs and part snapshots, and update the current estimate.
     Caller holds the job lock and an active event.
 */

 PROCEDURE evaluate_internal(
   p_job       IN NUMBER
 )
 IS
   v_job repair_jobs%ROWTYPE;
   v_device devices%ROWTYPE;
   v_inspection inspections%ROWTYPE;
   v_parts NUMBER;
   v_charge NUMBER;
   v_claim NUMBER;
   v_decision VARCHAR2(10);
   v_why VARCHAR2(500);
 BEGIN
 	SELECT
 		*
 	INTO
 		v_job
 	FROM
 		repair_jobs
 	WHERE
 		job_id=p_job;
 	SELECT
 		*
 	INTO
 		v_device
 	FROM
 		devices
 	WHERE
 		device_id=v_job.device_id
 	FOR UPDATE;
 	BEGIN
 		SELECT
 			*
 		INTO
 			v_inspection
 		FROM
 			inspections
 		WHERE
 			job_id=p_job
 		ORDER BY
 			revision_no DESC
 		FETCH FIRST
 			1 ROW ONLY;

 	EXCEPTION
 		WHEN NO_DATA_FOUND THEN
 			RAISE_APPLICATION_ERROR(-20010,'Inspect the device before evaluating a claim.');
 	END;

 	SELECT
 		NVL(SUM(quantity*unit_price),0)
 	INTO
 		v_parts
 	FROM
 		repair_parts
 	WHERE
 		job_id=p_job;

 	IF TRUNC(v_job.intake_date) NOT BETWEEN TRUNC(v_device.purchase_date)
 		AND TRUNC(v_device.warranty_expiry) THEN
 		v_decision := 'REJECTED';
 		v_why := 'Intake date is outside the inclusive warranty period.';

 	ELSIF v_inspection.accidental_damage='Y' THEN
 		v_decision := 'REJECTED';
 		v_why := 'Inspection reports accidental damage, excluded by WARRANTY_V1.';

 	ELSE
 		v_decision := 'APPROVED';
 		v_why := 'Intake date is within warranty and inspection reports no accidental damage.';
 	END IF;

 	IF v_decision='APPROVED' THEN
 		v_charge := 0;

 	ELSE
 		v_charge := v_job.labor_cost+v_parts;
 	END IF;

 	INSERT INTO
 		warranty_claims(job_id,inspection_id,event_id,decision,justification,
 		intake_date_used,purchase_date_used,warranty_expiry_used,accidental_damage_used,
 		labor_cost_used,parts_cost_used,customer_charge)
 	VALUES
 		(p_job,v_inspection.inspection_id,provenance_ctx.current_event(),
 		v_decision,v_why,v_job.intake_date,v_device.purchase_date,v_device.warranty_expiry,
 		v_inspection.accidental_damage,v_job.labor_cost,v_parts,v_charge)
 	RETURNING
 		claim_id
 	INTO
 		v_claim;

 	INSERT INTO
 		decision_parts(claim_id,repair_part_id,part_id,part_name_used,
 		quantity_used,unit_price_used)
 	SELECT
 		v_claim,r.repair_part_id,r.part_id,p.part_name,r.quantity,r.unit_price
 	FROM
 		repair_parts r JOIN parts p ON p.part_id=r.part_id
 	WHERE
 		r.job_id=p_job;

 	UPDATE
 		repair_jobs
 	SET
 		parts_cost=v_parts,customer_charge=v_charge
 	WHERE
 		job_id=p_job;
 END;


 /*
 ==============================================================================
     PROCEDURE : 03 - REFRESH JOB
 ==============================================================================

     Private helper. Reevaluate an inspected repair. Otherwise refresh parts
     cost and keep the customer charge NULL.
 */

 PROCEDURE refresh_job(
   p_job       IN NUMBER
 )
 IS
   v_count NUMBER;
   v_parts NUMBER;
 BEGIN
 	SELECT
 		COUNT(*)
 	INTO
 		v_count
 	FROM
 		inspections
 	WHERE
 		job_id=p_job;

 	IF v_count>0 THEN
 		evaluate_internal(p_job);

 	ELSE
 		SELECT
 			NVL(SUM(quantity*unit_price),0)
 		INTO
 			v_parts
 		FROM
 			repair_parts
 		WHERE
 			job_id=p_job;
 		UPDATE
 			repair_jobs
 		SET
 			parts_cost=v_parts,customer_charge=NULL
 		WHERE
 			job_id=p_job;
 	END IF;
 END;


 /*
 ==============================================================================
     PROCEDURE : 04 - REGISTER DEVICE
 ==============================================================================

     Public operation. Validate dates and register a device owned by an
     existing customer.
 */

 PROCEDURE register_device(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_device    IN NUMBER,
   p_customer  IN NUMBER,
   p_serial    IN VARCHAR2,
   p_model     IN VARCHAR2,
   p_purchase  IN DATE,
   p_expiry    IN DATE
 )
 IS
   v_started BOOLEAN := FALSE;

 BEGIN
 	SAVEPOINT repair_action;
 	provenance_ctx.begin_event(p_staff,p_reason);
 	v_started := TRUE;

 	IF p_purchase IS NULL OR p_expiry IS NULL OR TRUNC(p_expiry)<TRUNC(p_purchase) THEN
 		RAISE_APPLICATION_ERROR(-20011,'Supply a valid purchase date and warranty expiry.');
 	END IF;

 	INSERT INTO
 		devices(device_id,customer_id,serial_number,device_model,purchase_date,warranty_expiry)
 	VALUES
 		(p_device,p_customer,p_serial,p_model,TRUNC(p_purchase),TRUNC(p_expiry));

 	provenance_ctx.end_event;

 EXCEPTION
 	WHEN OTHERS THEN
 		ROLLBACK TO repair_action;
 		IF v_started THEN
 			provenance_ctx.end_event;
 		END IF;

 		RAISE;
 END register_device;


 /*
 ==============================================================================
     PROCEDURE : 05 - OPEN JOB
 ==============================================================================

     Public operation. Validate intake date and labor cost, then open a
     repair for a registered device.
 */

 PROCEDURE open_job(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER,
   p_device    IN NUMBER,
   p_intake    IN DATE,
   p_fault     IN VARCHAR2,
   p_labor     IN NUMBER
 )
 IS
   v_started BOOLEAN := FALSE;
   v_purchase DATE;
 BEGIN
 	SAVEPOINT repair_action;
 	provenance_ctx.begin_event(p_staff,p_reason);
 	v_started := TRUE;

 	SELECT
 		purchase_date
 	INTO
 		v_purchase
 	FROM
 		devices
 	WHERE
 		device_id=p_device
 	FOR UPDATE;

 	IF p_intake IS NULL OR TRUNC(p_intake)<TRUNC(v_purchase) THEN
 		RAISE_APPLICATION_ERROR(-20012,'Intake must be on or after the purchase date.');
 	END IF;

 	IF p_labor IS NULL OR p_labor<0 THEN
 		RAISE_APPLICATION_ERROR(-20013,'Labor must be nonnegative.');
 	END IF;

 	INSERT INTO
 		repair_jobs(job_id,device_id,intake_date,fault_description,labor_cost)
 	VALUES
 		(p_job,p_device,TRUNC(p_intake),p_fault,p_labor);

 	provenance_ctx.end_event;

 EXCEPTION
 	WHEN OTHERS THEN
 		ROLLBACK TO repair_action;
 		IF v_started THEN
 			provenance_ctx.end_event;
 		END IF;

 		RAISE;
 END open_job;


 /*
 ==============================================================================
     PROCEDURE : 06 - INSPECT JOB
 ==============================================================================

     Public operation. Append an inspection revision and evaluate the
     warranty under the same event.
 */

 PROCEDURE inspect_job(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER,
   p_damage    IN CHAR,
   p_findings  IN VARCHAR2
 )
 IS
   v_started BOOLEAN := FALSE;
   v_revision NUMBER;
 BEGIN
 	SAVEPOINT repair_action;
 	provenance_ctx.begin_event(p_staff,p_reason);
 	v_started := TRUE;

 	lock_job(p_job);

 	IF p_damage IS NULL OR p_damage NOT IN ('Y','N') THEN
 		RAISE_APPLICATION_ERROR(-20014,'Accidental damage must be Y or N.');
 	END IF;

 	SELECT
 		NVL(MAX(revision_no),0)+1
 	INTO
 		v_revision
 	FROM
 		inspections
 	WHERE
 		job_id=p_job;
 	INSERT INTO
 		inspections(job_id,revision_no,accidental_damage,findings,inspected_by)
 	VALUES
 		(p_job,v_revision,p_damage,p_findings,p_staff);

 	evaluate_internal(p_job);

 	provenance_ctx.end_event;

 EXCEPTION
 	WHEN OTHERS THEN
 		ROLLBACK TO repair_action;
 		IF v_started THEN
 			provenance_ctx.end_event;
 		END IF;

 		RAISE;
 END inspect_job;


 /*
 ==============================================================================
     PROCEDURE : 07 - EVALUATE CLAIM
 ==============================================================================

     Public operation. Start an event, lock the repair, and request a fresh
     evaluation.
 */

 PROCEDURE evaluate_claim(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER
 )
 IS
   v_started BOOLEAN := FALSE;

 BEGIN
 	SAVEPOINT repair_action;
 	provenance_ctx.begin_event(p_staff,p_reason);
 	v_started := TRUE;

 	lock_job(p_job);

 	evaluate_internal(p_job);

 	provenance_ctx.end_event;

 EXCEPTION
 	WHEN OTHERS THEN
 		ROLLBACK TO repair_action;
 		IF v_started THEN
 			provenance_ctx.end_event;
 		END IF;

 		RAISE;
 END evaluate_claim;


 /*
 ==============================================================================
     PROCEDURE : 08 - SET REPAIR PART
 ==============================================================================

     Public operation. Assign a part or revise its quantity from 1 to 999999.
     Existing assignments retain their unit price. Refresh the estimate.
 */

 PROCEDURE set_repair_part(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER,
   p_part      IN NUMBER,
   p_quantity  IN NUMBER
 )
 IS
   v_started BOOLEAN := FALSE;
   v_price NUMBER;
 BEGIN
 	SAVEPOINT repair_action;
 	provenance_ctx.begin_event(p_staff,p_reason);
 	v_started := TRUE;

 	lock_job(p_job);

 	IF p_quantity IS NULL OR p_quantity<=0 OR p_quantity>999999 OR p_quantity<>TRUNC(p_quantity) THEN
 		RAISE_APPLICATION_ERROR(-20015,'Quantity must be a whole number from 1 to 999999.');
 	END IF;

 	SELECT
 		catalog_price
 	INTO
 		v_price
 	FROM
 		parts
 	WHERE
 		part_id=p_part
 	FOR UPDATE;
 	-- An existing assignment keeps its agreed unit price when quantity changes.
 	UPDATE
 		repair_parts
 	SET
 		quantity=p_quantity
 	WHERE
 		job_id=p_job AND part_id=p_part;
 	IF SQL%ROWCOUNT=0 THEN
 		INSERT INTO
 			repair_parts(job_id,part_id,quantity,unit_price)
 		VALUES
 			(p_job,p_part,p_quantity,v_price);
 	END IF;

 	refresh_job(p_job);

 	provenance_ctx.end_event;

 EXCEPTION
 	WHEN OTHERS THEN
 		ROLLBACK TO repair_action;
 		IF v_started THEN
 			provenance_ctx.end_event;
 		END IF;

 		RAISE;
 END set_repair_part;


 /*
 ==============================================================================
     PROCEDURE : 09 - REMOVE REPAIR PART
 ==============================================================================

     Public operation. Remove an assignment and refresh the estimate. Earlier
     source snapshots remain available.
 */

 PROCEDURE remove_repair_part(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER,
   p_part      IN NUMBER
 )
 IS
   v_started BOOLEAN := FALSE;

 BEGIN
 	SAVEPOINT repair_action;
 	provenance_ctx.begin_event(p_staff,p_reason);
 	v_started := TRUE;

 	lock_job(p_job);

 	DELETE FROM
 		repair_parts
 	WHERE
 		job_id=p_job AND part_id=p_part;
 	IF SQL%ROWCOUNT=0 THEN
 		RAISE_APPLICATION_ERROR(-20016,'This part is not assigned to the repair.');
 	END IF;

 	refresh_job(p_job);

 	provenance_ctx.end_event;

 EXCEPTION
 	WHEN OTHERS THEN
 		ROLLBACK TO repair_action;
 		IF v_started THEN
 			provenance_ctx.end_event;
 		END IF;

 		RAISE;
 END remove_repair_part;


 /*
 ==============================================================================
     PROCEDURE : 10 - SET LABOR
 ==============================================================================

     Public operation. Set nonnegative labor cost and refresh the estimate
     and decision history.
 */

 PROCEDURE set_labor(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_job       IN NUMBER,
   p_labor     IN NUMBER
 )
 IS
   v_started BOOLEAN := FALSE;

 BEGIN
 	SAVEPOINT repair_action;
 	provenance_ctx.begin_event(p_staff,p_reason);
 	v_started := TRUE;

 	lock_job(p_job);

 	IF p_labor IS NULL OR p_labor<0 THEN
 		RAISE_APPLICATION_ERROR(-20017,'Labor must be nonnegative.');
 	END IF;

 	UPDATE
 		repair_jobs
 	SET
 		labor_cost=p_labor
 	WHERE
 		job_id=p_job;

 	refresh_job(p_job);

 	provenance_ctx.end_event;

 EXCEPTION
 	WHEN OTHERS THEN
 		ROLLBACK TO repair_action;
 		IF v_started THEN
 			provenance_ctx.end_event;
 		END IF;

 		RAISE;
 END set_labor;


 /*
 ==============================================================================
     PROCEDURE : 11 - UPDATE PART PRICE
 ==============================================================================

     Public operation. Update a nonnegative catalog price. Existing repair
     assignments and historical decisions retain recorded prices.
 */

 PROCEDURE update_part_price(
   p_staff     IN NUMBER,
   p_reason    IN VARCHAR2,
   p_part      IN NUMBER,
   p_price     IN NUMBER
 )
 IS
   v_started BOOLEAN := FALSE;

 BEGIN
 	SAVEPOINT repair_action;
 	provenance_ctx.begin_event(p_staff,p_reason);
 	v_started := TRUE;

 	IF p_price IS NULL OR p_price<0 THEN
 		RAISE_APPLICATION_ERROR(-20018,'Catalog price must be nonnegative.');
 	END IF;

 	UPDATE
 		parts
 	SET
 		catalog_price=p_price
 	WHERE
 		part_id=p_part;
 	IF SQL%ROWCOUNT=0 THEN
 		RAISE_APPLICATION_ERROR(-20019,'Unknown part.');
 	END IF;
 	-- Existing repair assignments and historical estimates retain their prices.

 	provenance_ctx.end_event;

 EXCEPTION
 	WHEN OTHERS THEN
 		ROLLBACK TO repair_action;
 		IF v_started THEN
 			provenance_ctx.end_event;
 		END IF;

 		RAISE;
 END update_part_price;
END repair_api;
/


/*
==============================================================================
    COMPILATION VERIFICATION
==============================================================================

    Display errors and warnings. Fail for missing or invalid required
    objects,
    and for actual compilation errors. Warnings are displayed for review.
*/

SELECT name,type,attribute,line,position,text
FROM user_errors WHERE name IN ('REPAIR_API')
ORDER BY name,type,sequence;

DECLARE
    v_invalid NUMBER;
    v_errors NUMBER;
BEGIN
    WITH expected_objects AS (
    SELECT 'REPAIR_API' AS object_name, 'PACKAGE' AS object_type FROM dual
    UNION ALL
    SELECT 'REPAIR_API', 'PACKAGE BODY' FROM dual
)
SELECT COUNT(*) INTO v_invalid
FROM expected_objects e LEFT JOIN user_objects o
 ON o.object_name=e.object_name AND o.object_type=e.object_type
WHERE o.object_name IS NULL OR o.status<>'VALID';

    SELECT COUNT(*) INTO v_errors FROM user_errors
    WHERE attribute='ERROR' AND name IN ('REPAIR_API');

    IF v_invalid>0 OR v_errors>0 THEN
        RAISE_APPLICATION_ERROR(-20090,
            'Missing or invalid objects. Review USER_ERRORS before continuing.');
    END IF;
    DBMS_OUTPUT.PUT_LINE('Compilation check passed for this script.');
END;
/
