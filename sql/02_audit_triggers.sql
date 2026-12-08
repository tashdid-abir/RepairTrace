/*
==============================================================================
    AUDIT AND PROVENANCE INSTALLATION
==============================================================================

    Purpose:
    Create the event package, seven guard/audit pairs, and two protection triggers.

    How to run in CMD / SQL*Plus:
    @02_audit_triggers.sql

    Requirements:
    Execute 01_create_tables.sql first.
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

    PROVENANCE_CTX exposes the following operations. Parameters use explicit
    IN mode.
    Helper procedures declared only in the body are private.
*/

CREATE OR REPLACE PACKAGE provenance_ctx
AS
 PROCEDURE begin_event(
   p_staff_id  IN NUMBER,
   p_reason    IN VARCHAR2
 );

 PROCEDURE end_event;

 FUNCTION current_event RETURN NUMBER;

 PROCEDURE write_audit(
   p_table     IN VARCHAR2,
   p_key       IN VARCHAR2,
   p_operation IN VARCHAR2,
   p_old       IN CLOB,
   p_new       IN CLOB
 );
END provenance_ctx;
/


/*
==============================================================================
    02. PACKAGE BODY
==============================================================================

    Package members are indented one space. Local declarations are two
    spaces deeper. Executable nesting uses tabs.
*/

CREATE OR REPLACE PACKAGE BODY provenance_ctx
AS
  g_event_id NUMBER; -- Session Variable


 /*
 ==============================================================================
     PROCEDURE : 01 - BEGIN EVENT
 ==============================================================================

     Create a business event with a staff reference and nonblank reason.
     Remember its generated ID after a successful insert. Reject nested
     events.
 */

 PROCEDURE begin_event(
   p_staff_id  IN NUMBER,
   p_reason    IN VARCHAR2
 )
 IS
   v_new_event NUMBER;
 BEGIN
 	IF g_event_id IS NOT NULL THEN
 		RAISE_APPLICATION_ERROR(-20001,'Finish the current provenance event first.');
 	END IF;

 	IF TRIM(p_reason) IS NULL THEN
 		RAISE_APPLICATION_ERROR(-20002,'A change reason is required.');
 	END IF;

 	INSERT INTO
 		provenance_events(staff_id,db_user,reason)
 	VALUES
 		(p_staff_id,SYS_CONTEXT('USERENV','SESSION_USER'),p_reason)
 	RETURNING
 		event_id
 	INTO
 		v_new_event;

 	g_event_id := v_new_event;
 END;


 /*
 ==============================================================================
     PROCEDURE : 02 - END EVENT
 ==============================================================================

     Clear the active session event ID. COMMIT and ROLLBACK remain the caller
     responsibility.
 */

 PROCEDURE end_event
 IS
 BEGIN
 	g_event_id := NULL;
 END;


 /*
 ==============================================================================
     FUNCTION : 01 - CURRENT EVENT
 ==============================================================================

     Return the remembered event ID, or reject a tracked operation with no
     active event.
 */

 FUNCTION current_event RETURN NUMBER
 IS
 BEGIN
 	IF g_event_id IS NULL THEN
 		RAISE_APPLICATION_ERROR(-20003,'Start a provenance event before changing tracked data.');
 	END IF;
 	RETURN g_event_id;
 END;


 /*
 ==============================================================================
     PROCEDURE : 03 - WRITE AUDIT
 ==============================================================================

     Store the affected table, stable row key, operation, and old/new CLOB
     JSON snapshots under the active event.
 */

 PROCEDURE write_audit(
   p_table     IN VARCHAR2,
   p_key       IN VARCHAR2,
   p_operation IN VARCHAR2,
   p_old       IN CLOB,
   p_new       IN CLOB
 )
 IS
   v_event NUMBER;
 BEGIN
 	v_event := current_event();
 	INSERT INTO
 		audit_log(event_id,table_name,row_key,operation_type,old_data,new_data)
 	VALUES
 		(v_event,p_table,p_key,p_operation,p_old,p_new);
 END;
END provenance_ctx;
/


/*
==============================================================================
    03. TABLE GUARD AND AUDIT TRIGGERS
==============================================================================

    Each tracked table has a BEFORE row guard and an AFTER row audit
    trigger.
    Guards require an active event and stable primary keys. Inspection, claim,
    and decision-part evidence is append only. Audit triggers capture successful
    row operations using :OLD and :NEW. The caller controls the transaction.
*/


/*
==============================================================================
    TABLE. DEVICES
==============================================================================
*/


/*
==============================================================================
    TRIGGER 01. GUARD DEVICES
==============================================================================
*/

CREATE OR REPLACE TRIGGER guard_devices
BEFORE INSERT OR UPDATE OR DELETE ON devices
FOR EACH ROW

-- Variables
DECLARE
  v_event NUMBER;
BEGIN

	-- Validate Active Event
	v_event := provenance_ctx.current_event();

	-- Primary Key Protection
	IF UPDATING AND (:NEW.device_id <> :OLD.device_id) THEN
		RAISE_APPLICATION_ERROR(-20005,'Primary keys cannot be changed.');
	END IF;
END;
/


/*
==============================================================================
    TRIGGER 02. AUDIT DEVICES
==============================================================================
*/

CREATE OR REPLACE TRIGGER audit_devices
AFTER INSERT OR UPDATE OR DELETE ON devices
FOR EACH ROW

-- Variables
DECLARE
  v_old CLOB;
  v_new CLOB;
  v_key VARCHAR2(100);
  v_operation VARCHAR2(6);
BEGIN

	-- New Row Data
	IF INSERTING OR UPDATING THEN
		SELECT
			JSON_OBJECT(
			'device_id' VALUE :NEW.device_id,
			'customer_id' VALUE :NEW.customer_id,
			'serial_number' VALUE :NEW.serial_number,
			'device_model' VALUE :NEW.device_model,
			'purchase_date' VALUE TO_CHAR(:NEW.purchase_date,'YYYY-MM-DD HH24:MI:SS'),
			'warranty_expiry' VALUE TO_CHAR(:NEW.warranty_expiry,'YYYY-MM-DD HH24:MI:SS')
			RETURNING CLOB)
		INTO
			v_new
		FROM
			dual;
		v_key := TO_CHAR(:NEW.device_id);
	END IF;

	-- Previous Row Data
	IF UPDATING OR DELETING THEN
		SELECT
			JSON_OBJECT(
			'device_id' VALUE :OLD.device_id,
			'customer_id' VALUE :OLD.customer_id,
			'serial_number' VALUE :OLD.serial_number,
			'device_model' VALUE :OLD.device_model,
			'purchase_date' VALUE TO_CHAR(:OLD.purchase_date,'YYYY-MM-DD HH24:MI:SS'),
			'warranty_expiry' VALUE TO_CHAR(:OLD.warranty_expiry,'YYYY-MM-DD HH24:MI:SS')
			RETURNING CLOB)
		INTO
			v_old
		FROM
			dual;
		v_key := TO_CHAR(:OLD.device_id);
	END IF;

	-- Operation Type
	IF INSERTING THEN
		v_operation := 'INSERT';

	ELSIF UPDATING THEN
		v_operation := 'UPDATE';

	ELSE
		v_operation := 'DELETE';
	END IF;

	-- Write Audit Record
	provenance_ctx.write_audit('DEVICES',v_key,v_operation,v_old,v_new);
END;
/


/*
==============================================================================
    TABLE. REPAIR_JOBS
==============================================================================
*/


/*
==============================================================================
    TRIGGER 03. GUARD REPAIR JOBS
==============================================================================
*/

CREATE OR REPLACE TRIGGER guard_repair_jobs
BEFORE INSERT OR UPDATE OR DELETE ON repair_jobs
FOR EACH ROW

-- Variables
DECLARE
  v_event NUMBER;
BEGIN

	-- Validate Active Event
	v_event := provenance_ctx.current_event();

	-- Primary Key Protection
	IF UPDATING AND (:NEW.job_id <> :OLD.job_id) THEN
		RAISE_APPLICATION_ERROR(-20005,'Primary keys cannot be changed.');
	END IF;
END;
/


/*
==============================================================================
    TRIGGER 04. AUDIT REPAIR JOBS
==============================================================================
*/

CREATE OR REPLACE TRIGGER audit_repair_jobs
AFTER INSERT OR UPDATE OR DELETE ON repair_jobs
FOR EACH ROW

-- Variables
DECLARE
  v_old CLOB;
  v_new CLOB;
  v_key VARCHAR2(100);
  v_operation VARCHAR2(6);
BEGIN

	-- New Row Data
	IF INSERTING OR UPDATING THEN
		SELECT
			JSON_OBJECT(
			'job_id' VALUE :NEW.job_id,
			'device_id' VALUE :NEW.device_id,
			'intake_date' VALUE TO_CHAR(:NEW.intake_date,'YYYY-MM-DD HH24:MI:SS'),
			'fault_description' VALUE :NEW.fault_description,
			'labor_cost' VALUE :NEW.labor_cost,
			'parts_cost' VALUE :NEW.parts_cost,
			'customer_charge' VALUE :NEW.customer_charge
			RETURNING CLOB)
		INTO
			v_new
		FROM
			dual;
		v_key := TO_CHAR(:NEW.job_id);
	END IF;

	-- Previous Row Data
	IF UPDATING OR DELETING THEN
		SELECT
			JSON_OBJECT(
			'job_id' VALUE :OLD.job_id,
			'device_id' VALUE :OLD.device_id,
			'intake_date' VALUE TO_CHAR(:OLD.intake_date,'YYYY-MM-DD HH24:MI:SS'),
			'fault_description' VALUE :OLD.fault_description,
			'labor_cost' VALUE :OLD.labor_cost,
			'parts_cost' VALUE :OLD.parts_cost,
			'customer_charge' VALUE :OLD.customer_charge
			RETURNING CLOB)
		INTO
			v_old
		FROM
			dual;
		v_key := TO_CHAR(:OLD.job_id);
	END IF;

	-- Operation Type
	IF INSERTING THEN
		v_operation := 'INSERT';

	ELSIF UPDATING THEN
		v_operation := 'UPDATE';

	ELSE
		v_operation := 'DELETE';
	END IF;

	-- Write Audit Record
	provenance_ctx.write_audit('REPAIR_JOBS',v_key,v_operation,v_old,v_new);
END;
/


/*
==============================================================================
    TABLE. INSPECTIONS
==============================================================================
*/


/*
==============================================================================
    TRIGGER 05. GUARD INSPECTIONS
==============================================================================
*/

CREATE OR REPLACE TRIGGER guard_inspections
BEFORE INSERT OR UPDATE OR DELETE ON inspections
FOR EACH ROW

-- Variables
DECLARE
  v_event NUMBER;
BEGIN

	-- Validate Active Event
	v_event := provenance_ctx.current_event();

	-- Historical Record Protection
	IF UPDATING OR DELETING THEN
		RAISE_APPLICATION_ERROR(-20004,'Historical evidence is append only. Add a new revision.');
	END IF;

	-- Primary Key Protection
	IF UPDATING AND (:NEW.inspection_id <> :OLD.inspection_id) THEN
		RAISE_APPLICATION_ERROR(-20005,'Primary keys cannot be changed.');
	END IF;
END;
/


/*
==============================================================================
    TRIGGER 06. AUDIT INSPECTIONS
==============================================================================
*/

CREATE OR REPLACE TRIGGER audit_inspections
AFTER INSERT OR UPDATE OR DELETE ON inspections
FOR EACH ROW

-- Variables
DECLARE
  v_old CLOB;
  v_new CLOB;
  v_key VARCHAR2(100);
  v_operation VARCHAR2(6);
BEGIN

	-- New Row Data
	IF INSERTING OR UPDATING THEN
		SELECT
			JSON_OBJECT(
			'inspection_id' VALUE :NEW.inspection_id,
			'job_id' VALUE :NEW.job_id,
			'revision_no' VALUE :NEW.revision_no,
			'accidental_damage' VALUE :NEW.accidental_damage,
			'findings' VALUE :NEW.findings,
			'inspected_by' VALUE :NEW.inspected_by,
			'inspected_at' VALUE TO_CHAR(:NEW.inspected_at,'YYYY-MM-DD HH24:MI:SS.FF TZH:TZM')
			RETURNING CLOB)
		INTO
			v_new
		FROM
			dual;
		v_key := TO_CHAR(:NEW.inspection_id);
	END IF;

	-- Previous Row Data
	IF UPDATING OR DELETING THEN
		SELECT
			JSON_OBJECT(
			'inspection_id' VALUE :OLD.inspection_id,
			'job_id' VALUE :OLD.job_id,
			'revision_no' VALUE :OLD.revision_no,
			'accidental_damage' VALUE :OLD.accidental_damage,
			'findings' VALUE :OLD.findings,
			'inspected_by' VALUE :OLD.inspected_by,
			'inspected_at' VALUE TO_CHAR(:OLD.inspected_at,'YYYY-MM-DD HH24:MI:SS.FF TZH:TZM')
			RETURNING CLOB)
		INTO
			v_old
		FROM
			dual;
		v_key := TO_CHAR(:OLD.inspection_id);
	END IF;

	-- Operation Type
	IF INSERTING THEN
		v_operation := 'INSERT';

	ELSIF UPDATING THEN
		v_operation := 'UPDATE';

	ELSE
		v_operation := 'DELETE';
	END IF;

	-- Write Audit Record
	provenance_ctx.write_audit('INSPECTIONS',v_key,v_operation,v_old,v_new);
END;
/


/*
==============================================================================
    TABLE. PARTS
==============================================================================
*/


/*
==============================================================================
    TRIGGER 07. GUARD PARTS
==============================================================================
*/

CREATE OR REPLACE TRIGGER guard_parts
BEFORE INSERT OR UPDATE OR DELETE ON parts
FOR EACH ROW

-- Variables
DECLARE
  v_event NUMBER;
BEGIN

	-- Validate Active Event
	v_event := provenance_ctx.current_event();

	-- Primary Key Protection
	IF UPDATING AND (:NEW.part_id <> :OLD.part_id) THEN
		RAISE_APPLICATION_ERROR(-20005,'Primary keys cannot be changed.');
	END IF;
END;
/


/*
==============================================================================
    TRIGGER 08. AUDIT PARTS
==============================================================================
*/

CREATE OR REPLACE TRIGGER audit_parts
AFTER INSERT OR UPDATE OR DELETE ON parts
FOR EACH ROW

-- Variables
DECLARE
  v_old CLOB;
  v_new CLOB;
  v_key VARCHAR2(100);
  v_operation VARCHAR2(6);
BEGIN

	-- New Row Data
	IF INSERTING OR UPDATING THEN
		SELECT
			JSON_OBJECT(
			'part_id' VALUE :NEW.part_id,
			'part_name' VALUE :NEW.part_name,
			'catalog_price' VALUE :NEW.catalog_price
			RETURNING CLOB)
		INTO
			v_new
		FROM
			dual;
		v_key := TO_CHAR(:NEW.part_id);
	END IF;

	-- Previous Row Data
	IF UPDATING OR DELETING THEN
		SELECT
			JSON_OBJECT(
			'part_id' VALUE :OLD.part_id,
			'part_name' VALUE :OLD.part_name,
			'catalog_price' VALUE :OLD.catalog_price
			RETURNING CLOB)
		INTO
			v_old
		FROM
			dual;
		v_key := TO_CHAR(:OLD.part_id);
	END IF;

	-- Operation Type
	IF INSERTING THEN
		v_operation := 'INSERT';

	ELSIF UPDATING THEN
		v_operation := 'UPDATE';

	ELSE
		v_operation := 'DELETE';
	END IF;

	-- Write Audit Record
	provenance_ctx.write_audit('PARTS',v_key,v_operation,v_old,v_new);
END;
/


/*
==============================================================================
    TABLE. REPAIR_PARTS
==============================================================================
*/


/*
==============================================================================
    TRIGGER 09. GUARD REPAIR PARTS
==============================================================================
*/

CREATE OR REPLACE TRIGGER guard_repair_parts
BEFORE INSERT OR UPDATE OR DELETE ON repair_parts
FOR EACH ROW

-- Variables
DECLARE
  v_event NUMBER;
BEGIN

	-- Validate Active Event
	v_event := provenance_ctx.current_event();

	-- Primary Key Protection
	IF UPDATING AND (:NEW.repair_part_id <> :OLD.repair_part_id) THEN
		RAISE_APPLICATION_ERROR(-20005,'Primary keys cannot be changed.');
	END IF;
END;
/


/*
==============================================================================
    TRIGGER 10. AUDIT REPAIR PARTS
==============================================================================
*/

CREATE OR REPLACE TRIGGER audit_repair_parts
AFTER INSERT OR UPDATE OR DELETE ON repair_parts
FOR EACH ROW

-- Variables
DECLARE
  v_old CLOB;
  v_new CLOB;
  v_key VARCHAR2(100);
  v_operation VARCHAR2(6);
BEGIN

	-- New Row Data
	IF INSERTING OR UPDATING THEN
		SELECT
			JSON_OBJECT(
			'repair_part_id' VALUE :NEW.repair_part_id,
			'job_id' VALUE :NEW.job_id,
			'part_id' VALUE :NEW.part_id,
			'quantity' VALUE :NEW.quantity,
			'unit_price' VALUE :NEW.unit_price
			RETURNING CLOB)
		INTO
			v_new
		FROM
			dual;
		v_key := TO_CHAR(:NEW.repair_part_id);
	END IF;

	-- Previous Row Data
	IF UPDATING OR DELETING THEN
		SELECT
			JSON_OBJECT(
			'repair_part_id' VALUE :OLD.repair_part_id,
			'job_id' VALUE :OLD.job_id,
			'part_id' VALUE :OLD.part_id,
			'quantity' VALUE :OLD.quantity,
			'unit_price' VALUE :OLD.unit_price
			RETURNING CLOB)
		INTO
			v_old
		FROM
			dual;
		v_key := TO_CHAR(:OLD.repair_part_id);
	END IF;

	-- Operation Type
	IF INSERTING THEN
		v_operation := 'INSERT';

	ELSIF UPDATING THEN
		v_operation := 'UPDATE';

	ELSE
		v_operation := 'DELETE';
	END IF;

	-- Write Audit Record
	provenance_ctx.write_audit('REPAIR_PARTS',v_key,v_operation,v_old,v_new);
END;
/


/*
==============================================================================
    TABLE. WARRANTY_CLAIMS
==============================================================================
*/


/*
==============================================================================
    TRIGGER 11. GUARD WARRANTY CLAIMS
==============================================================================
*/

CREATE OR REPLACE TRIGGER guard_warranty_claims
BEFORE INSERT OR UPDATE OR DELETE ON warranty_claims
FOR EACH ROW

-- Variables
DECLARE
  v_event NUMBER;
BEGIN

	-- Validate Active Event
	v_event := provenance_ctx.current_event();

	-- Historical Record Protection
	IF UPDATING OR DELETING THEN
		RAISE_APPLICATION_ERROR(-20004,'Historical evidence is append only. Add a new revision.');
	END IF;

	-- Primary Key Protection
	IF UPDATING AND (:NEW.claim_id <> :OLD.claim_id) THEN
		RAISE_APPLICATION_ERROR(-20005,'Primary keys cannot be changed.');
	END IF;
END;
/


/*
==============================================================================
    TRIGGER 12. AUDIT WARRANTY CLAIMS
==============================================================================
*/

CREATE OR REPLACE TRIGGER audit_warranty_claims
AFTER INSERT OR UPDATE OR DELETE ON warranty_claims
FOR EACH ROW

-- Variables
DECLARE
  v_old CLOB;
  v_new CLOB;
  v_key VARCHAR2(100);
  v_operation VARCHAR2(6);
BEGIN

	-- New Row Data
	IF INSERTING OR UPDATING THEN
		SELECT
			JSON_OBJECT(
			'claim_id' VALUE :NEW.claim_id,
			'job_id' VALUE :NEW.job_id,
			'inspection_id' VALUE :NEW.inspection_id,
			'event_id' VALUE :NEW.event_id,
			'decision' VALUE :NEW.decision,
			'justification' VALUE :NEW.justification,
			'rule_version' VALUE :NEW.rule_version,
			'intake_date_used' VALUE TO_CHAR(:NEW.intake_date_used,'YYYY-MM-DD HH24:MI:SS'),
			'purchase_date_used' VALUE TO_CHAR(:NEW.purchase_date_used,'YYYY-MM-DD HH24:MI:SS'),
			'warranty_expiry_used' VALUE TO_CHAR(:NEW.warranty_expiry_used,'YYYY-MM-DD HH24:MI:SS'),
			'accidental_damage_used' VALUE :NEW.accidental_damage_used,
			'labor_cost_used' VALUE :NEW.labor_cost_used,
			'parts_cost_used' VALUE :NEW.parts_cost_used,
			'customer_charge' VALUE :NEW.customer_charge,
			'evaluated_at' VALUE TO_CHAR(:NEW.evaluated_at,'YYYY-MM-DD HH24:MI:SS.FF TZH:TZM')
			RETURNING CLOB)
		INTO
			v_new
		FROM
			dual;
		v_key := TO_CHAR(:NEW.claim_id);
	END IF;

	-- Previous Row Data
	IF UPDATING OR DELETING THEN
		SELECT
			JSON_OBJECT(
			'claim_id' VALUE :OLD.claim_id,
			'job_id' VALUE :OLD.job_id,
			'inspection_id' VALUE :OLD.inspection_id,
			'event_id' VALUE :OLD.event_id,
			'decision' VALUE :OLD.decision,
			'justification' VALUE :OLD.justification,
			'rule_version' VALUE :OLD.rule_version,
			'intake_date_used' VALUE TO_CHAR(:OLD.intake_date_used,'YYYY-MM-DD HH24:MI:SS'),
			'purchase_date_used' VALUE TO_CHAR(:OLD.purchase_date_used,'YYYY-MM-DD HH24:MI:SS'),
			'warranty_expiry_used' VALUE TO_CHAR(:OLD.warranty_expiry_used,'YYYY-MM-DD HH24:MI:SS'),
			'accidental_damage_used' VALUE :OLD.accidental_damage_used,
			'labor_cost_used' VALUE :OLD.labor_cost_used,
			'parts_cost_used' VALUE :OLD.parts_cost_used,
			'customer_charge' VALUE :OLD.customer_charge,
			'evaluated_at' VALUE TO_CHAR(:OLD.evaluated_at,'YYYY-MM-DD HH24:MI:SS.FF TZH:TZM')
			RETURNING CLOB)
		INTO
			v_old
		FROM
			dual;
		v_key := TO_CHAR(:OLD.claim_id);
	END IF;

	-- Operation Type
	IF INSERTING THEN
		v_operation := 'INSERT';

	ELSIF UPDATING THEN
		v_operation := 'UPDATE';

	ELSE
		v_operation := 'DELETE';
	END IF;

	-- Write Audit Record
	provenance_ctx.write_audit('WARRANTY_CLAIMS',v_key,v_operation,v_old,v_new);
END;
/


/*
==============================================================================
    TABLE. DECISION_PARTS
==============================================================================
*/


/*
==============================================================================
    TRIGGER 13. GUARD DECISION PARTS
==============================================================================
*/

CREATE OR REPLACE TRIGGER guard_decision_parts
BEFORE INSERT OR UPDATE OR DELETE ON decision_parts
FOR EACH ROW

-- Variables
DECLARE
  v_event NUMBER;
BEGIN

	-- Validate Active Event
	v_event := provenance_ctx.current_event();

	-- Historical Record Protection
	IF UPDATING OR DELETING THEN
		RAISE_APPLICATION_ERROR(-20004,'Historical evidence is append only. Add a new revision.');
	END IF;

	-- Primary Key Protection
	IF UPDATING AND (:NEW.claim_id <> :OLD.claim_id OR :NEW.repair_part_id <> :OLD.repair_part_id) THEN
		RAISE_APPLICATION_ERROR(-20005,'Primary keys cannot be changed.');
	END IF;
END;
/


/*
==============================================================================
    TRIGGER 14. AUDIT DECISION PARTS
==============================================================================
*/

CREATE OR REPLACE TRIGGER audit_decision_parts
AFTER INSERT OR UPDATE OR DELETE ON decision_parts
FOR EACH ROW

-- Variables
DECLARE
  v_old CLOB;
  v_new CLOB;
  v_key VARCHAR2(100);
  v_operation VARCHAR2(6);
BEGIN

	-- New Row Data
	IF INSERTING OR UPDATING THEN
		SELECT
			JSON_OBJECT(
			'claim_id' VALUE :NEW.claim_id,
			'repair_part_id' VALUE :NEW.repair_part_id,
			'part_id' VALUE :NEW.part_id,
			'part_name_used' VALUE :NEW.part_name_used,
			'quantity_used' VALUE :NEW.quantity_used,
			'unit_price_used' VALUE :NEW.unit_price_used
			RETURNING CLOB)
		INTO
			v_new
		FROM
			dual;
		v_key := TO_CHAR(:NEW.claim_id) || ':' || TO_CHAR(:NEW.repair_part_id);
	END IF;

	-- Previous Row Data
	IF UPDATING OR DELETING THEN
		SELECT
			JSON_OBJECT(
			'claim_id' VALUE :OLD.claim_id,
			'repair_part_id' VALUE :OLD.repair_part_id,
			'part_id' VALUE :OLD.part_id,
			'part_name_used' VALUE :OLD.part_name_used,
			'quantity_used' VALUE :OLD.quantity_used,
			'unit_price_used' VALUE :OLD.unit_price_used
			RETURNING CLOB)
		INTO
			v_old
		FROM
			dual;
		v_key := TO_CHAR(:OLD.claim_id) || ':' || TO_CHAR(:OLD.repair_part_id);
	END IF;

	-- Operation Type
	IF INSERTING THEN
		v_operation := 'INSERT';

	ELSIF UPDATING THEN
		v_operation := 'UPDATE';

	ELSE
		v_operation := 'DELETE';
	END IF;

	-- Write Audit Record
	provenance_ctx.write_audit('DECISION_PARTS',v_key,v_operation,v_old,v_new);
END;
/


/*
==============================================================================
    04. EVENT AND AUDIT HISTORY PROTECTION
==============================================================================

    Reject UPDATE and DELETE on events and audit history during ordinary
    use.
    The schema owner retains administrative control over its objects.
*/


/*
==============================================================================
    TABLE. PROVENANCE_EVENTS
==============================================================================
*/


/*
==============================================================================
    TRIGGER 15. PROTECT PROVENANCE EVENTS
==============================================================================
*/

CREATE OR REPLACE TRIGGER protect_provenance_events
BEFORE UPDATE OR DELETE ON provenance_events
BEGIN
	RAISE_APPLICATION_ERROR(-20006,'Provenance history cannot be updated or deleted.');
END;
/


/*
==============================================================================
    TABLE. AUDIT_LOG
==============================================================================
*/


/*
==============================================================================
    TRIGGER 16. PROTECT AUDIT LOG
==============================================================================
*/

CREATE OR REPLACE TRIGGER protect_audit_log
BEFORE UPDATE OR DELETE ON audit_log
BEGIN
	RAISE_APPLICATION_ERROR(-20006,'Provenance history cannot be updated or deleted.');
END;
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
FROM user_errors WHERE name IN ('PROVENANCE_CTX','GUARD_DEVICES','AUDIT_DEVICES','GUARD_REPAIR_JOBS','AUDIT_REPAIR_JOBS','GUARD_INSPECTIONS','AUDIT_INSPECTIONS','GUARD_PARTS','AUDIT_PARTS','GUARD_REPAIR_PARTS','AUDIT_REPAIR_PARTS','GUARD_WARRANTY_CLAIMS','AUDIT_WARRANTY_CLAIMS','GUARD_DECISION_PARTS','AUDIT_DECISION_PARTS','PROTECT_PROVENANCE_EVENTS','PROTECT_AUDIT_LOG')
ORDER BY name,type,sequence;

DECLARE
    v_invalid NUMBER;
    v_errors NUMBER;
BEGIN
    WITH expected_objects AS (
    SELECT 'PROVENANCE_CTX' AS object_name, 'PACKAGE' AS object_type FROM dual
    UNION ALL
    SELECT 'PROVENANCE_CTX', 'PACKAGE BODY' FROM dual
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
)
SELECT COUNT(*) INTO v_invalid
FROM expected_objects e LEFT JOIN user_objects o
 ON o.object_name=e.object_name AND o.object_type=e.object_type
WHERE o.object_name IS NULL OR o.status<>'VALID';

    SELECT COUNT(*) INTO v_errors FROM user_errors
    WHERE attribute='ERROR' AND name IN ('PROVENANCE_CTX','GUARD_DEVICES','AUDIT_DEVICES','GUARD_REPAIR_JOBS','AUDIT_REPAIR_JOBS','GUARD_INSPECTIONS','AUDIT_INSPECTIONS','GUARD_PARTS','AUDIT_PARTS','GUARD_REPAIR_PARTS','AUDIT_REPAIR_PARTS','GUARD_WARRANTY_CLAIMS','AUDIT_WARRANTY_CLAIMS','GUARD_DECISION_PARTS','AUDIT_DECISION_PARTS','PROTECT_PROVENANCE_EVENTS','PROTECT_AUDIT_LOG');

    IF v_invalid>0 OR v_errors>0 THEN
        RAISE_APPLICATION_ERROR(-20090,
            'Missing or invalid objects. Review USER_ERRORS before continuing.');
    END IF;
    DBMS_OUTPUT.PUT_LINE('Compilation check passed for this script.');
END;
/
