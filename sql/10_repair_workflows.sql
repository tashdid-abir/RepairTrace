/*
==============================================================================
    REPAIR WORKFLOW INSTALLATION
==============================================================================

    Purpose:
    Add saved estimates, estimate parts, repair queues, staff roles,
    and shared authorization/workflow packages. Import existing
    decision evidence without inventing supervisor attribution.

    How to run in CMD / SQL*Plus:
    @10_repair_workflows.sql

    Requirements:
    Run as REPAIR_PROJECT in XEPDB1 after the core installation.
    The sibling audit-trigger script is included automatically before
    the evidence import. DDL commits automatically; the import commits
    its changes. Business operations leave the final commit to callers.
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
    INSTALLATION PREFLIGHT
==============================================================================

    Verify the owner, database container, and creation privileges
    before installing objects.
*/

DECLARE
  v_count NUMBER;
BEGIN
	IF USER <> 'REPAIR_PROJECT' OR SYS_CONTEXT('USERENV','CON_NAME') <> 'XEPDB1' THEN
		RAISE_APPLICATION_ERROR(-20310,'Run as REPAIR_PROJECT in XEPDB1.');
	END IF;
	SELECT COUNT(*) INTO v_count FROM session_privs
	WHERE privilege IN ('CREATE TABLE','CREATE SEQUENCE','CREATE PROCEDURE','CREATE TRIGGER');
	IF v_count <> 4 THEN
		RAISE_APPLICATION_ERROR(-20310,'The owner needs TABLE, SEQUENCE, PROCEDURE and TRIGGER creation privileges.');
	END IF;
END;
/

/*
==============================================================================
    01. NEW TABLES — EXISTING BUSINESS TABLES ARE NOT RECREATED
==============================================================================

    Create missing extension tables only. Saved estimates and parts
    preserve preparation-time quantities, prices, and labor costs.
*/

DECLARE
  v_count NUMBER;
BEGIN
	SELECT COUNT(*) INTO v_count FROM user_tables WHERE table_name='REPAIR_ESTIMATES';
	IF v_count=0 THEN
		EXECUTE IMMEDIATE q'~CREATE TABLE repair_estimates (
            estimate_id NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
            job_id NUMBER NOT NULL REFERENCES repair_jobs(job_id),
            prepared_by NUMBER REFERENCES staff(staff_id),
            event_id NUMBER NOT NULL REFERENCES provenance_events(event_id),
            prepared_at TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP NOT NULL,
            labor_cost NUMBER(12,2) NOT NULL,
            parts_cost NUMBER(12,2) NOT NULL,
            estimate_total NUMBER(12,2) NOT NULL,
            notes VARCHAR2(500) NOT NULL,
            source_claim_id NUMBER UNIQUE REFERENCES warranty_claims(claim_id),
            CONSTRAINT ck_estimate_costs CHECK
                (labor_cost>=0 AND parts_cost>=0 AND estimate_total=labor_cost+parts_cost),
            CONSTRAINT ck_estimate_origin CHECK
                ((source_claim_id IS NULL AND prepared_by IS NOT NULL) OR
                 (source_claim_id IS NOT NULL AND prepared_by IS NULL))
        )~';
	END IF;
	SELECT COUNT(*) INTO v_count FROM user_tables WHERE table_name='ESTIMATE_PARTS';
	IF v_count=0 THEN
		EXECUTE IMMEDIATE q'~CREATE TABLE estimate_parts (
            estimate_id NUMBER NOT NULL REFERENCES repair_estimates(estimate_id),
            part_id NUMBER NOT NULL,
            part_name_used VARCHAR2(100) NOT NULL,
            quantity_used NUMBER NOT NULL,
            unit_price_used NUMBER(12,2) NOT NULL,
            PRIMARY KEY(estimate_id,part_id),
            CONSTRAINT ck_estimate_part_values CHECK
                (quantity_used BETWEEN 1 AND 999999 AND quantity_used=TRUNC(quantity_used)
                 AND unit_price_used>=0)
        )~';
	END IF;
	SELECT COUNT(*) INTO v_count FROM user_tables WHERE table_name='REPAIR_WORKFLOW';
	IF v_count=0 THEN
		EXECUTE IMMEDIATE q'~CREATE TABLE repair_workflow (
            job_id NUMBER PRIMARY KEY REFERENCES repair_jobs(job_id),
            stage VARCHAR2(30) DEFAULT 'AWAITING_ESTIMATE' NOT NULL,
            estimate_id NUMBER REFERENCES repair_estimates(estimate_id),
            registered_by NUMBER REFERENCES staff(staff_id),
            registration_event_id NUMBER REFERENCES provenance_events(event_id),
            CONSTRAINT ck_workflow_stage CHECK
                (stage IN ('AWAITING_ESTIMATE','AWAITING_INSPECTION','EVALUATED')),
            CONSTRAINT ck_workflow_estimate CHECK
                (stage<>'AWAITING_INSPECTION' OR estimate_id IS NOT NULL)
        )~';
	END IF;
END;
/

/*
==============================================================================
    02. DEMONSTRATION STAFF — RETAIN THE ORIGINAL IDS AND NAMES
==============================================================================

    Set supported roles and add missing staff while retaining
    existing staff IDs and names.
*/

MERGE INTO staff s USING (
    SELECT 1 staff_id,'Sadia Ahmed' staff_name,'FRONT_DESK' staff_role FROM dual
    UNION ALL SELECT 2,'Tanvir Islam','INSPECTOR' FROM dual
    UNION ALL SELECT 3,'Farhana Ali','SUPERVISOR' FROM dual
    UNION ALL SELECT 4,'Nafisa Rahman','FRONT_DESK' FROM dual
    UNION ALL SELECT 5,'Rayan Ahmed','FRONT_DESK' FROM dual
    UNION ALL SELECT 6,'Mahmud Hasan','MANAGER' FROM dual
) n ON (n.staff_id=s.staff_id)
WHEN MATCHED THEN UPDATE SET s.staff_role=n.staff_role
WHEN NOT MATCHED THEN INSERT(staff_id,staff_name,staff_role)
VALUES(n.staff_id,n.staff_name,n.staff_role);

/*
==============================================================================
    TRIGGER INSTALLATION
==============================================================================

    Install guards and audit triggers before the evidence import.
*/

@@10_workflow_audit_triggers.sql

/*
==============================================================================
    03. IMPORT EXISTING DECISION INPUTS WITHOUT INVENTING A SUPERVISOR
==============================================================================

    Import missing decision-time costs and part snapshots. Keep
    source claim references and leave unknown preparation staff NULL.
    Commit the import together with its audit evidence.
*/

DECLARE
  v_missing NUMBER;
  v_estimate NUMBER;
BEGIN
	SELECT COUNT(*) INTO v_missing FROM warranty_claims c
	WHERE NOT EXISTS (SELECT 1 FROM repair_estimates e WHERE e.source_claim_id=c.claim_id);
	SELECT v_missing+COUNT(*) INTO v_missing FROM repair_jobs j
	WHERE NOT EXISTS (SELECT 1 FROM repair_workflow w WHERE w.job_id=j.job_id);
	IF v_missing>0 THEN
		provenance_ctx.begin_event(1,'Import existing decision evidence into the workflow');
		FOR c IN (SELECT * FROM warranty_claims c WHERE NOT EXISTS
			(SELECT 1 FROM repair_estimates e WHERE e.source_claim_id=c.claim_id)) LOOP
			INSERT INTO repair_estimates(job_id,prepared_by,event_id,prepared_at,
				labor_cost,parts_cost,estimate_total,notes,source_claim_id)
			VALUES(c.job_id,NULL,provenance_ctx.current_event(),c.evaluated_at,
				c.labor_cost_used,c.parts_cost_used,c.labor_cost_used+c.parts_cost_used,
				'Historical decision inputs; no supervisor preparation was recorded.',c.claim_id)
			RETURNING estimate_id INTO v_estimate;
			INSERT INTO estimate_parts(estimate_id,part_id,part_name_used,quantity_used,unit_price_used)
			SELECT v_estimate,part_id,part_name_used,quantity_used,unit_price_used
			FROM decision_parts WHERE claim_id=c.claim_id;
		END LOOP;
		INSERT INTO repair_workflow(job_id,stage,estimate_id)
		SELECT j.job_id,
			CASE WHEN EXISTS(SELECT 1 FROM warranty_claims c WHERE c.job_id=j.job_id)
				THEN 'EVALUATED' ELSE 'AWAITING_ESTIMATE' END,
			(SELECT MAX(e.estimate_id) KEEP(DENSE_RANK LAST ORDER BY e.source_claim_id)
			 FROM repair_estimates e WHERE e.job_id=j.job_id AND e.source_claim_id IS NOT NULL)
		FROM repair_jobs j WHERE NOT EXISTS(SELECT 1 FROM repair_workflow w WHERE w.job_id=j.job_id);
		provenance_ctx.end_event;
	END IF;
	COMMIT;
EXCEPTION
	WHEN OTHERS THEN
		ROLLBACK;
		provenance_ctx.end_event;
		RAISE;
END;
/

/*
==============================================================================
    04. AUTHORIZATION — SESSION_USER IS THE RESTRICTED ORACLE ACCOUNT
==============================================================================

    Install shared actor and repair-stage permission checks.
*/

/*
==============================================================================
    PACKAGE SPECIFICATION : REPAIR_ACCESS
==============================================================================

    Authorize staff/session identity and repair-stage access.
*/

CREATE OR REPLACE PACKAGE repair_access AUTHID DEFINER
AS

 PROCEDURE require_actor(
   p_actor  IN  NUMBER,
   p_role   IN  VARCHAR2
 );

 PROCEDURE require_job(
   p_actor  IN  NUMBER,
   p_role   IN  VARCHAR2,
   p_job    IN  NUMBER
 );
END repair_access;
/


/*
==============================================================================
    PACKAGE BODY : REPAIR_ACCESS
==============================================================================

    Authorize staff/session identity and repair-stage access.
*/

CREATE OR REPLACE PACKAGE BODY repair_access
AS


 /*
 ==============================================================================
     PROCEDURE : 01 - REQUIRE ACTOR
 ==============================================================================

     Validate the staff role against the restricted Oracle session
     account, including the supported Manager session.
 */

 PROCEDURE require_actor(
   p_actor  IN  NUMBER,
   p_role   IN  VARCHAR2
 )
 IS
   v_role staff.staff_role%TYPE;
 BEGIN
	SELECT staff_role INTO v_role FROM staff WHERE staff_id=p_actor;
	IF NOT (v_role='MANAGER' AND SYS_CONTEXT('USERENV','SESSION_USER')='RT_MANAGER')
	   AND (v_role<>p_role OR SYS_CONTEXT('USERENV','SESSION_USER')<>'RT_'||p_role) THEN
		RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this operation.');
	END IF;
 EXCEPTION
	WHEN NO_DATA_FOUND THEN
		RAISE_APPLICATION_ERROR(-20301,'Unknown acting staff member.');
 END;


 /*
 ==============================================================================
     PROCEDURE : 02 - REQUIRE JOB
 ==============================================================================

     Check actor permission and repair-stage access. Report
     unknown or inaccessible repairs.
 */

 PROCEDURE require_job(
   p_actor  IN  NUMBER,
   p_role   IN  VARCHAR2,
   p_job    IN  NUMBER
 )
 IS
   v_stage repair_workflow.stage%TYPE;
   v_registered NUMBER;
 BEGIN
	require_actor(p_actor,p_role);
	SELECT stage,registered_by INTO v_stage,v_registered FROM repair_workflow WHERE job_id=p_job;
	IF p_role='FRONT_DESK' AND (NVL(v_registered,-1)<>p_actor OR v_stage<>'AWAITING_ESTIMATE') THEN
		RAISE_APPLICATION_ERROR(-20301,'This repair is outside front-desk access.');

	ELSIF p_role='SUPERVISOR' AND v_stage='EVALUATED' THEN
		RAISE_APPLICATION_ERROR(-20301,'Evaluated history is available through Customer records.');

	ELSIF p_role='INSPECTOR' AND v_stage='AWAITING_ESTIMATE' THEN
		RAISE_APPLICATION_ERROR(-20301,'The supervisor must prepare this repair first.');
	END IF;
 EXCEPTION
	WHEN NO_DATA_FOUND THEN
		RAISE_APPLICATION_ERROR(-20303,'Repair not found.');
 END;
END repair_access;
/

/*
==============================================================================
    05. ATOMIC WORKFLOW OPERATIONS — CALLER COMMITS OR ROLLS BACK
==============================================================================

    Define savepoint-protected workflows. Failures roll back their
    changes and clear the active event before being re-raised.
*/

/*
==============================================================================
    PACKAGE SPECIFICATION : REPAIR_WORKFLOW_API
==============================================================================

    Expose audited workflows. The caller controls the final
    COMMIT or ROLLBACK for each business transaction.
*/

CREATE OR REPLACE PACKAGE repair_workflow_api AUTHID DEFINER
AS

 PROCEDURE check_in(
   p_actor     IN  NUMBER,
   p_reason    IN  VARCHAR2,
   p_customer  IN  NUMBER,
   p_name      IN  VARCHAR2,
   p_phone     IN  VARCHAR2,
   p_device    IN  NUMBER,
   p_serial    IN  VARCHAR2,
   p_model     IN  VARCHAR2,
   p_purchase  IN  DATE,
   p_expiry    IN  DATE,
   p_intake    IN  DATE,
   p_fault     IN  VARCHAR2,
   p_job       OUT NUMBER
 );

 PROCEDURE prepare_estimate(
   p_actor   IN  NUMBER,
   p_job     IN  NUMBER,
   p_labor   IN  NUMBER,
   p_parts   IN  CLOB,
   p_reason  IN  VARCHAR2
 );

 PROCEDURE inspect(
   p_actor     IN  NUMBER,
   p_job       IN  NUMBER,
   p_damage    IN  CHAR,
   p_findings  IN  VARCHAR2,
   p_reason    IN  VARCHAR2
 );

 PROCEDURE update_price(
   p_actor   IN  NUMBER,
   p_role    IN  VARCHAR2,
   p_part    IN  NUMBER,
   p_price   IN  NUMBER,
   p_reason  IN  VARCHAR2
 );
END repair_workflow_api;
/


/*
==============================================================================
    PACKAGE BODY : REPAIR_WORKFLOW_API
==============================================================================

    Expose audited workflows. The caller controls the final
    COMMIT or ROLLBACK for each business transaction.
*/

CREATE OR REPLACE PACKAGE BODY repair_workflow_api
AS


 /*
 ==============================================================================
     PROCEDURE : 01 - CHECK IN
 ==============================================================================

     Register or reuse the customer and device, open the repair,
     and queue it for an estimate in the caller transaction.
 */

 PROCEDURE check_in(
   p_actor     IN  NUMBER,
   p_reason    IN  VARCHAR2,
   p_customer  IN  NUMBER,
   p_name      IN  VARCHAR2,
   p_phone     IN  VARCHAR2,
   p_device    IN  NUMBER,
   p_serial    IN  VARCHAR2,
   p_model     IN  VARCHAR2,
   p_purchase  IN  DATE,
   p_expiry    IN  DATE,
   p_intake    IN  DATE,
   p_fault     IN  VARCHAR2,
   p_job       OUT NUMBER
 )
 IS
   v_customer NUMBER := p_customer;
   v_device NUMBER := p_device;
   v_owner NUMBER;
   v_purchase DATE;
   v_event NUMBER;
 BEGIN
	SAVEPOINT workflow_action;
	repair_access.require_actor(p_actor,'FRONT_DESK');
	IF v_customer IS NULL THEN
		LOCK TABLE customers IN EXCLUSIVE MODE NOWAIT;
		SELECT NVL(MAX(customer_id),0)+1 INTO v_customer FROM customers;
		provenance_ctx.begin_event(p_actor,p_reason);
		INSERT INTO customers(customer_id,customer_name,phone) VALUES(v_customer,p_name,p_phone);
		provenance_ctx.end_event;

	ELSE
		SELECT customer_id INTO v_owner FROM customers WHERE customer_id=v_customer;
	END IF;
	IF v_device IS NULL THEN
		LOCK TABLE devices IN EXCLUSIVE MODE NOWAIT;
		SELECT NVL(MAX(device_id),0)+1 INTO v_device FROM devices;
		repair_api.register_device(p_actor,p_reason,v_device,v_customer,p_serial,p_model,p_purchase,p_expiry);

	ELSE
		SELECT customer_id,purchase_date INTO v_owner,v_purchase FROM devices WHERE device_id=v_device;
		IF v_owner<>v_customer THEN
			RAISE_APPLICATION_ERROR(-20302,'The selected device belongs to another customer.');
		END IF;
	END IF;
	LOCK TABLE repair_jobs IN EXCLUSIVE MODE NOWAIT;
	SELECT NVL(MAX(job_id),0)+1 INTO p_job FROM repair_jobs;
	repair_api.open_job(p_actor,p_reason,p_job,v_device,p_intake,p_fault,0);
	SELECT event_id INTO v_event FROM audit_log WHERE table_name='REPAIR_JOBS'
	AND row_key=TO_CHAR(p_job) AND operation_type='INSERT' ORDER BY audit_id DESC FETCH FIRST 1 ROW ONLY;
	provenance_ctx.begin_event(p_actor,'Queue the registered repair for a supervisor');
	INSERT INTO repair_workflow(job_id,stage,registered_by,registration_event_id)
	VALUES(p_job,'AWAITING_ESTIMATE',p_actor,v_event);
	provenance_ctx.end_event;
 EXCEPTION
	WHEN OTHERS THEN
		ROLLBACK TO workflow_action;
		provenance_ctx.end_event;
		RAISE;
 END;


 /*
 ==============================================================================
     PROCEDURE : 02 - PREPARE ESTIMATE
 ==============================================================================

     Validate the repair stage, save parts and labor snapshots,
     and move the repair to awaiting inspection.
 */

 PROCEDURE prepare_estimate(
   p_actor   IN  NUMBER,
   p_job     IN  NUMBER,
   p_labor   IN  NUMBER,
   p_parts   IN  CLOB,
   p_reason  IN  VARCHAR2
 )
 IS
   v_stage VARCHAR2(30);
   v_parts JSON_ARRAY_T;
   v_line JSON_OBJECT_T;
   v_id NUMBER;
   v_estimate NUMBER;
   v_parts_cost NUMBER;
   v_labor NUMBER;
 BEGIN
	SAVEPOINT workflow_action;
	repair_access.require_actor(p_actor,'SUPERVISOR');
	SELECT stage INTO v_stage FROM repair_workflow WHERE job_id=p_job FOR UPDATE NOWAIT;
	IF v_stage<>'AWAITING_ESTIMATE' THEN
		RAISE_APPLICATION_ERROR(-20302,'This repair already has a saved estimate.');
	END IF;
	-- Legacy owner-created uninspected jobs can contain parts: replace the draft
	-- assignments only; their old row changes remain in audit history.
	FOR r IN (SELECT part_id FROM repair_parts WHERE job_id=p_job) LOOP
		repair_api.remove_repair_part(p_actor,p_reason,p_job,r.part_id);
	END LOOP;
	repair_api.set_labor(p_actor,p_reason,p_job,p_labor);
	v_parts := JSON_ARRAY_T.parse(p_parts);
	IF v_parts.get_size()>0 THEN
		FOR i IN 0..v_parts.get_size()-1 LOOP
			v_line := TREAT(v_parts.get(i) AS JSON_OBJECT_T);
			v_id := v_line.get_number('part_id');
			repair_api.set_repair_part(p_actor,p_reason,p_job,v_id,v_line.get_number('quantity'));
		END LOOP;
	END IF;
	SELECT labor_cost,parts_cost INTO v_labor,v_parts_cost FROM repair_jobs WHERE job_id=p_job;
	provenance_ctx.begin_event(p_actor,p_reason);
	INSERT INTO repair_estimates(job_id,prepared_by,event_id,labor_cost,parts_cost,estimate_total,notes)
	VALUES(p_job,p_actor,provenance_ctx.current_event(),v_labor,v_parts_cost,v_labor+v_parts_cost,p_reason)
	RETURNING estimate_id INTO v_estimate;
	INSERT INTO estimate_parts(estimate_id,part_id,part_name_used,quantity_used,unit_price_used)
	SELECT v_estimate,r.part_id,p.part_name,r.quantity,r.unit_price
	FROM repair_parts r JOIN parts p ON p.part_id=r.part_id WHERE r.job_id=p_job;
	UPDATE repair_workflow SET stage='AWAITING_INSPECTION',estimate_id=v_estimate WHERE job_id=p_job;
	provenance_ctx.end_event;
 EXCEPTION
	WHEN OTHERS THEN
		ROLLBACK TO workflow_action;
		provenance_ctx.end_event;
		RAISE;
 END;


 /*
 ==============================================================================
     PROCEDURE : 03 - INSPECT
 ==============================================================================

     Delegate inspection and warranty evaluation to the core API.
     Mark the repair evaluated and retain previous decision revisions.
 */

 PROCEDURE inspect(
   p_actor     IN  NUMBER,
   p_job       IN  NUMBER,
   p_damage    IN  CHAR,
   p_findings  IN  VARCHAR2,
   p_reason    IN  VARCHAR2
 )
 IS
   v_stage VARCHAR2(30);
 BEGIN
	SAVEPOINT workflow_action;
	repair_access.require_actor(p_actor,'INSPECTOR');
	SELECT stage INTO v_stage FROM repair_workflow WHERE job_id=p_job FOR UPDATE NOWAIT;
	IF v_stage NOT IN ('AWAITING_INSPECTION','EVALUATED') THEN
		RAISE_APPLICATION_ERROR(-20302,'Save a supervisor estimate before inspection.');
	END IF;
	repair_api.inspect_job(p_actor,p_reason,p_job,p_damage,p_findings);
	provenance_ctx.begin_event(p_actor,'Record that warranty evaluation is complete');
	UPDATE repair_workflow SET stage='EVALUATED' WHERE job_id=p_job;
	provenance_ctx.end_event;
 EXCEPTION
	WHEN OTHERS THEN
		ROLLBACK TO workflow_action;
		provenance_ctx.end_event;
		RAISE;
 END;


 /*
 ==============================================================================
     PROCEDURE : 04 - UPDATE PRICE
 ==============================================================================

     Delegate an authorized catalog price change to the audited
     workflow or core implementation.
 */

 PROCEDURE update_price(
   p_actor   IN  NUMBER,
   p_role    IN  VARCHAR2,
   p_part    IN  NUMBER,
   p_price   IN  NUMBER,
   p_reason  IN  VARCHAR2
 )
 IS
 BEGIN
	IF p_role NOT IN ('SUPERVISOR','MANAGER') THEN
		RAISE_APPLICATION_ERROR(-20301,'Catalog price updates are restricted.');
	END IF;
	repair_access.require_actor(p_actor,p_role);
	repair_api.update_part_price(p_actor,p_reason,p_part,p_price);
 END;
END repair_workflow_api;
/

/*
==============================================================================
    06. COMPILATION VERIFICATION
==============================================================================

    Stop if the authorization or workflow package failed to compile.
    Extension triggers were installed before importing evidence.
*/

DECLARE
  v_errors NUMBER;
BEGIN
	SELECT COUNT(*) INTO v_errors FROM user_errors WHERE attribute='ERROR'
	AND name IN ('REPAIR_ACCESS','REPAIR_WORKFLOW_API');
	IF v_errors>0 THEN
		RAISE_APPLICATION_ERROR(-20310,'Workflow compilation failed. Inspect USER_ERRORS.');
	END IF;
END;
/


PROMPT Workflow upgrade ready. Next run 11_staff_role_apis.sql as REPAIR_PROJECT.
