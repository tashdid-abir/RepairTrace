/* Workflow extension: table guards and full before/after JSON. */
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON

/* TABLE. CUSTOMERS — GUARD / AUDIT */
CREATE OR REPLACE TRIGGER guard_customers
BEFORE INSERT OR UPDATE OR DELETE ON customers
FOR EACH ROW
DECLARE
  v_event NUMBER;
BEGIN
	v_event := provenance_ctx.current_event();
	IF UPDATING AND (NVL(:NEW.customer_id,-1)<>NVL(:OLD.customer_id,-1)) THEN
		RAISE_APPLICATION_ERROR(-20005,'Primary keys cannot change.');
	END IF;
END;
/
CREATE OR REPLACE TRIGGER audit_customers
AFTER INSERT OR UPDATE OR DELETE ON customers
FOR EACH ROW
DECLARE
  v_old CLOB;
  v_new CLOB;
  v_key VARCHAR2(100);
  v_operation VARCHAR2(6);
BEGIN
	IF INSERTING OR UPDATING THEN
		SELECT JSON_OBJECT(
			'customer_id' VALUE :NEW.customer_id,
			'customer_name' VALUE :NEW.customer_name,
			'phone' VALUE :NEW.phone
			RETURNING CLOB
		) INTO v_new FROM dual;
		v_key := TO_CHAR(:NEW.customer_id);
	END IF;

	IF UPDATING OR DELETING THEN
		SELECT JSON_OBJECT(
			'customer_id' VALUE :OLD.customer_id,
			'customer_name' VALUE :OLD.customer_name,
			'phone' VALUE :OLD.phone
			RETURNING CLOB
		) INTO v_old FROM dual;
		v_key := TO_CHAR(:OLD.customer_id);
	END IF;

	IF INSERTING THEN
		v_operation := 'INSERT';

	ELSIF UPDATING THEN
		v_operation := 'UPDATE';

	ELSE
		v_operation := 'DELETE';
	END IF;
	provenance_ctx.write_audit('CUSTOMERS',v_key,v_operation,v_old,v_new);
END;
/

/* TABLE. REPAIR_WORKFLOW — GUARD / AUDIT */
CREATE OR REPLACE TRIGGER guard_repair_workflow
BEFORE INSERT OR UPDATE OR DELETE ON repair_workflow
FOR EACH ROW
DECLARE
  v_event NUMBER;
BEGIN
	v_event := provenance_ctx.current_event();
	IF UPDATING AND (NVL(:NEW.job_id,-1)<>NVL(:OLD.job_id,-1)) THEN
		RAISE_APPLICATION_ERROR(-20005,'Primary keys cannot change.');
	END IF;
END;
/
CREATE OR REPLACE TRIGGER audit_repair_workflow
AFTER INSERT OR UPDATE OR DELETE ON repair_workflow
FOR EACH ROW
DECLARE
  v_old CLOB;
  v_new CLOB;
  v_key VARCHAR2(100);
  v_operation VARCHAR2(6);
BEGIN
	IF INSERTING OR UPDATING THEN
		SELECT JSON_OBJECT(
			'job_id' VALUE :NEW.job_id,
			'stage' VALUE :NEW.stage,
			'estimate_id' VALUE :NEW.estimate_id,
			'registered_by' VALUE :NEW.registered_by,
			'registration_event_id' VALUE :NEW.registration_event_id
			RETURNING CLOB
		) INTO v_new FROM dual;
		v_key := TO_CHAR(:NEW.job_id);
	END IF;

	IF UPDATING OR DELETING THEN
		SELECT JSON_OBJECT(
			'job_id' VALUE :OLD.job_id,
			'stage' VALUE :OLD.stage,
			'estimate_id' VALUE :OLD.estimate_id,
			'registered_by' VALUE :OLD.registered_by,
			'registration_event_id' VALUE :OLD.registration_event_id
			RETURNING CLOB
		) INTO v_old FROM dual;
		v_key := TO_CHAR(:OLD.job_id);
	END IF;

	IF INSERTING THEN
		v_operation := 'INSERT';

	ELSIF UPDATING THEN
		v_operation := 'UPDATE';

	ELSE
		v_operation := 'DELETE';
	END IF;
	provenance_ctx.write_audit('REPAIR_WORKFLOW',v_key,v_operation,v_old,v_new);
END;
/

/* TABLE. REPAIR_ESTIMATES — GUARD / AUDIT */
CREATE OR REPLACE TRIGGER guard_repair_estimates
BEFORE INSERT OR UPDATE OR DELETE ON repair_estimates
FOR EACH ROW
DECLARE
  v_event NUMBER;
BEGIN
	v_event := provenance_ctx.current_event();
	IF UPDATING OR DELETING THEN
		RAISE_APPLICATION_ERROR(-20006,'Saved estimate evidence is append only.');
	END IF;
END;
/
CREATE OR REPLACE TRIGGER audit_repair_estimates
AFTER INSERT OR UPDATE OR DELETE ON repair_estimates
FOR EACH ROW
DECLARE
  v_old CLOB;
  v_new CLOB;
  v_key VARCHAR2(100);
  v_operation VARCHAR2(6);
BEGIN
	IF INSERTING OR UPDATING THEN
		SELECT JSON_OBJECT(
			'estimate_id' VALUE :NEW.estimate_id,
			'job_id' VALUE :NEW.job_id,
			'prepared_by' VALUE :NEW.prepared_by,
			'event_id' VALUE :NEW.event_id,
			'prepared_at' VALUE TO_CHAR(:NEW.prepared_at,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM'),
			'labor_cost' VALUE :NEW.labor_cost,
			'parts_cost' VALUE :NEW.parts_cost,
			'estimate_total' VALUE :NEW.estimate_total,
			'notes' VALUE :NEW.notes,
			'source_claim_id' VALUE :NEW.source_claim_id
			RETURNING CLOB
		) INTO v_new FROM dual;
		v_key := TO_CHAR(:NEW.estimate_id);
	END IF;

	IF UPDATING OR DELETING THEN
		SELECT JSON_OBJECT(
			'estimate_id' VALUE :OLD.estimate_id,
			'job_id' VALUE :OLD.job_id,
			'prepared_by' VALUE :OLD.prepared_by,
			'event_id' VALUE :OLD.event_id,
			'prepared_at' VALUE TO_CHAR(:OLD.prepared_at,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM'),
			'labor_cost' VALUE :OLD.labor_cost,
			'parts_cost' VALUE :OLD.parts_cost,
			'estimate_total' VALUE :OLD.estimate_total,
			'notes' VALUE :OLD.notes,
			'source_claim_id' VALUE :OLD.source_claim_id
			RETURNING CLOB
		) INTO v_old FROM dual;
		v_key := TO_CHAR(:OLD.estimate_id);
	END IF;

	IF INSERTING THEN
		v_operation := 'INSERT';

	ELSIF UPDATING THEN
		v_operation := 'UPDATE';

	ELSE
		v_operation := 'DELETE';
	END IF;
	provenance_ctx.write_audit('REPAIR_ESTIMATES',v_key,v_operation,v_old,v_new);
END;
/

/* TABLE. ESTIMATE_PARTS — GUARD / AUDIT */
CREATE OR REPLACE TRIGGER guard_estimate_parts
BEFORE INSERT OR UPDATE OR DELETE ON estimate_parts
FOR EACH ROW
DECLARE
  v_event NUMBER;
BEGIN
	v_event := provenance_ctx.current_event();
	IF UPDATING OR DELETING THEN
		RAISE_APPLICATION_ERROR(-20006,'Saved estimate evidence is append only.');
	END IF;
END;
/
CREATE OR REPLACE TRIGGER audit_estimate_parts
AFTER INSERT OR UPDATE OR DELETE ON estimate_parts
FOR EACH ROW
DECLARE
  v_old CLOB;
  v_new CLOB;
  v_key VARCHAR2(100);
  v_operation VARCHAR2(6);
BEGIN
	IF INSERTING OR UPDATING THEN
		SELECT JSON_OBJECT(
			'estimate_id' VALUE :NEW.estimate_id,
			'part_id' VALUE :NEW.part_id,
			'part_name_used' VALUE :NEW.part_name_used,
			'quantity_used' VALUE :NEW.quantity_used,
			'unit_price_used' VALUE :NEW.unit_price_used
			RETURNING CLOB
		) INTO v_new FROM dual;
		v_key := TO_CHAR(:NEW.estimate_id)||':'||TO_CHAR(:NEW.part_id);
	END IF;

	IF UPDATING OR DELETING THEN
		SELECT JSON_OBJECT(
			'estimate_id' VALUE :OLD.estimate_id,
			'part_id' VALUE :OLD.part_id,
			'part_name_used' VALUE :OLD.part_name_used,
			'quantity_used' VALUE :OLD.quantity_used,
			'unit_price_used' VALUE :OLD.unit_price_used
			RETURNING CLOB
		) INTO v_old FROM dual;
		v_key := TO_CHAR(:OLD.estimate_id)||':'||TO_CHAR(:OLD.part_id);
	END IF;

	IF INSERTING THEN
		v_operation := 'INSERT';

	ELSIF UPDATING THEN
		v_operation := 'UPDATE';

	ELSE
		v_operation := 'DELETE';
	END IF;
	provenance_ctx.write_audit('ESTIMATE_PARTS',v_key,v_operation,v_old,v_new);
END;
/

DECLARE
  v_errors NUMBER;
BEGIN
	SELECT COUNT(*) INTO v_errors FROM user_errors WHERE attribute='ERROR'
    AND name IN ('GUARD_CUSTOMERS','AUDIT_CUSTOMERS','GUARD_REPAIR_WORKFLOW',
    'AUDIT_REPAIR_WORKFLOW','GUARD_REPAIR_ESTIMATES','AUDIT_REPAIR_ESTIMATES',
    'GUARD_ESTIMATE_PARTS','AUDIT_ESTIMATE_PARTS');
	IF v_errors>0 THEN
		RAISE_APPLICATION_ERROR(-20310,'Workflow trigger compilation failed. Inspect USER_ERRORS.');
	END IF;
END;
/
