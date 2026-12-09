/*
==============================================================================
    STAFF ROLE API INSTALLATION
==============================================================================

    Purpose:
    Create the shared reader and five restricted entry-point packages
    for directory, front-desk, supervisor, inspector, and Manager access.

    How to run in CMD / SQL*Plus:
    @11_staff_role_apis.sql

    Requirements:
    Run as REPAIR_PROJECT after 10_repair_workflows.sql. Packages use
    AUTHID DEFINER and check the actual Oracle session account. This
    script creates no accounts or table grants. DDL commits automatically.
    Run 12_create_runtime_accounts.sql afterward.
*/


/*
==============================================================================
    EXECUTION CONFIGURATION
==============================================================================
*/

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON


/*
==============================================================================
    PACKAGE SPECIFICATION : REPAIR_READ_API
==============================================================================

    Centralize allowed data views and their role checks.
    Read JSON filters and return results through a cursor.
*/

CREATE OR REPLACE PACKAGE repair_read_api AUTHID DEFINER
AS

 PROCEDURE read_result(
   p_actor     IN  NUMBER,
   p_role      IN  VARCHAR2,
   p_resource  IN  VARCHAR2,
   p_filters   IN  CLOB,
   p_result    OUT SYS_REFCURSOR
 );
END repair_read_api;
/


/*
==============================================================================
    PACKAGE BODY : REPAIR_READ_API
==============================================================================

    Centralize allowed data views and their role checks.
    Read JSON filters and return results through a cursor.
*/

CREATE OR REPLACE PACKAGE BODY repair_read_api
AS


 /*
 ==============================================================================
     PROCEDURE : 01 - READ RESULT
 ==============================================================================

     Return an allowlisted view through SYS_REFCURSOR with
     the applicable actor, role, and repair-access checks.
 */

 PROCEDURE read_result(
   p_actor     IN  NUMBER,
   p_role      IN  VARCHAR2,
   p_resource  IN  VARCHAR2,
   p_filters   IN  CLOB,
   p_result    OUT SYS_REFCURSOR
 )
 IS
   v_json JSON_OBJECT_T;
   v_job NUMBER;
   v_customer NUMBER;
   v_claim NUMBER;
   v_event NUMBER;
   v_staff NUMBER;
   v_search VARCHAR2(250);
   v_table VARCHAR2(30);
   v_stage VARCHAR2(30);
   v_since VARCHAR2(40);
   v_until VARCHAR2(40);
 BEGIN
	repair_access.require_actor(p_actor,p_role);
	v_json := JSON_OBJECT_T.parse(p_filters);
	v_job := v_json.get_number('job_id');
	v_customer := v_json.get_number('customer_id');
	v_claim := v_json.get_number('claim_id');
	v_event := v_json.get_number('event_id');
	v_staff := v_json.get_number('staff_id');
	v_search := '%'||LOWER(v_json.get_string('search'))||'%';
	v_table := v_json.get_string('table_name');
	v_stage := v_json.get_string('stage');
	v_since := v_json.get_string('since');
	v_until := v_json.get_string('until');
	-- View : 01 - CUSTOMERS
	IF p_resource='customers' THEN
		IF p_role NOT IN ('FRONT_DESK','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;

		OPEN p_result FOR SELECT * FROM customers WHERE LOWER(customer_name) LIKE v_search OR LOWER(phone) LIKE v_search ORDER BY customer_id FETCH FIRST 200 ROWS ONLY;

	-- View : 02 - CUSTOMER
	ELSIF p_resource='customer' THEN
		IF p_role NOT IN ('MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;

		OPEN p_result FOR SELECT * FROM customers WHERE customer_id=v_customer;

	-- View : 03 - DEVICES
	ELSIF p_resource='devices' THEN
		IF p_role NOT IN ('FRONT_DESK','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;

		OPEN p_result FOR SELECT * FROM devices WHERE customer_id=v_customer ORDER BY device_id;

	-- View : 04 - PARTS
	ELSIF p_resource='parts' THEN
		IF p_role NOT IN ('FRONT_DESK','SUPERVISOR','INSPECTOR','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;

		OPEN p_result FOR SELECT * FROM parts WHERE LOWER(part_name) LIKE v_search OR TO_CHAR(part_id) LIKE v_search ORDER BY part_id;

	-- View : 05 - JOBS
	ELSIF p_resource='jobs' THEN
		IF p_role NOT IN ('SUPERVISOR','INSPECTOR','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;

		OPEN p_result FOR SELECT j.*,d.customer_id,c.customer_name,c.phone,d.serial_number,d.device_model,
 d.purchase_date,d.warranty_expiry,w.stage,w.estimate_id,w.registered_by,w.registration_event_id,rs.staff_name registered_by_name
 FROM repair_jobs j JOIN devices d ON d.device_id=j.device_id
 JOIN customers c ON c.customer_id=d.customer_id JOIN repair_workflow w ON w.job_id=j.job_id LEFT JOIN staff rs ON rs.staff_id=w.registered_by WHERE (v_customer IS NULL OR d.customer_id=v_customer)
 AND (v_stage IS NULL OR w.stage=v_stage)
 AND (p_role='MANAGER' OR (p_role='SUPERVISOR' AND w.stage<>'EVALUATED')
 OR (p_role='INSPECTOR' AND w.stage<>'AWAITING_ESTIMATE'))
 AND (LOWER(c.customer_name) LIKE v_search OR c.phone LIKE v_search
 OR LOWER(d.serial_number) LIKE v_search OR TO_CHAR(j.job_id) LIKE v_search)
 ORDER BY j.job_id DESC;

	-- View : 06 - JOB
	ELSIF p_resource='job' THEN
		IF p_role NOT IN ('FRONT_DESK','SUPERVISOR','INSPECTOR','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;
		repair_access.require_job(p_actor,p_role,v_job);
		OPEN p_result FOR SELECT j.*,d.customer_id,c.customer_name,c.phone,d.serial_number,d.device_model,
 d.purchase_date,d.warranty_expiry,w.stage,w.estimate_id,w.registered_by,w.registration_event_id,rs.staff_name registered_by_name
 FROM repair_jobs j JOIN devices d ON d.device_id=j.device_id
 JOIN customers c ON c.customer_id=d.customer_id JOIN repair_workflow w ON w.job_id=j.job_id LEFT JOIN staff rs ON rs.staff_id=w.registered_by WHERE j.job_id=v_job;

	-- View : 07 - ASSIGNED PARTS
	ELSIF p_resource='assigned_parts' THEN
		IF p_role NOT IN ('SUPERVISOR','INSPECTOR','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;
		repair_access.require_job(p_actor,p_role,v_job);
		OPEN p_result FOR SELECT r.*,p.part_name,p.catalog_price,r.quantity*r.unit_price line_cost
 FROM repair_parts r JOIN parts p ON p.part_id=r.part_id WHERE r.job_id=v_job ORDER BY r.part_id;

	-- View : 08 - ESTIMATE
	ELSIF p_resource='estimate' THEN
		IF p_role NOT IN ('SUPERVISOR','INSPECTOR','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;
		repair_access.require_job(p_actor,p_role,v_job);
		OPEN p_result FOR SELECT q.estimate_id,q.job_id,q.prepared_by,s.staff_name,q.event_id,
 TO_CHAR(q.prepared_at,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM') prepared_at,q.labor_cost,q.parts_cost,q.estimate_total,q.notes,q.source_claim_id
 FROM repair_estimates q LEFT JOIN staff s ON s.staff_id=q.prepared_by
 JOIN repair_workflow w ON w.estimate_id=q.estimate_id WHERE w.job_id=v_job;

	-- View : 09 - ESTIMATE PARTS
	ELSIF p_resource='estimate_parts' THEN
		IF p_role NOT IN ('SUPERVISOR','INSPECTOR','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;
		repair_access.require_job(p_actor,p_role,v_job);
		OPEN p_result FOR SELECT ep.* FROM estimate_parts ep JOIN repair_workflow w ON w.estimate_id=ep.estimate_id
 WHERE w.job_id=v_job ORDER BY ep.part_id;

	-- View : 10 - INSPECTIONS
	ELSIF p_resource='inspections' THEN
		IF p_role NOT IN ('INSPECTOR','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;
		repair_access.require_job(p_actor,p_role,v_job);
		OPEN p_result FOR SELECT i.inspection_id,i.job_id,i.revision_no,i.accidental_damage,i.findings,i.inspected_by,
 s.staff_name,TO_CHAR(i.inspected_at,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM') inspected_at FROM inspections i JOIN staff s ON s.staff_id=i.inspected_by
 WHERE i.job_id=v_job ORDER BY i.revision_no DESC;

	-- View : 11 - CLAIMS
	ELSIF p_resource='claims' THEN
		IF p_role NOT IN ('INSPECTOR','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;
		repair_access.require_job(p_actor,p_role,v_job);
		OPEN p_result FOR SELECT c.claim_id,c.job_id,c.inspection_id,c.event_id,c.decision,c.justification,
 c.rule_version,c.intake_date_used,c.purchase_date_used,c.warranty_expiry_used,
 c.accidental_damage_used,c.labor_cost_used,c.parts_cost_used,c.customer_charge,
 TO_CHAR(c.evaluated_at,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM') evaluated_at FROM warranty_claims c WHERE c.job_id=v_job ORDER BY c.claim_id DESC;

	-- View : 12 - CLAIM
	ELSIF p_resource='claim' THEN
		IF p_role NOT IN ('INSPECTOR','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;
		SELECT job_id INTO v_job FROM warranty_claims WHERE claim_id=v_claim;
		repair_access.require_job(p_actor,p_role,v_job);
		OPEN p_result FOR SELECT c.claim_id,c.job_id,c.inspection_id,c.event_id,c.decision,c.justification,
 c.rule_version,c.intake_date_used,c.purchase_date_used,c.warranty_expiry_used,
 c.accidental_damage_used,c.labor_cost_used,c.parts_cost_used,c.customer_charge,
 TO_CHAR(c.evaluated_at,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM') evaluated_at FROM warranty_claims c WHERE c.claim_id=v_claim;

	-- View : 13 - DECISION PARTS
	ELSIF p_resource='decision_parts' THEN
		IF p_role NOT IN ('INSPECTOR','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;
		SELECT job_id INTO v_job FROM warranty_claims WHERE claim_id=v_claim;
		repair_access.require_job(p_actor,p_role,v_job);
		OPEN p_result FOR SELECT * FROM decision_parts WHERE claim_id=v_claim ORDER BY repair_part_id;

	-- View : 14 - EVENTS
	ELSIF p_resource='events' THEN
		IF p_role NOT IN ('MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;
		repair_access.require_job(p_actor,p_role,v_job);
		OPEN p_result FOR SELECT e.event_id,e.staff_id,s.staff_name,e.db_user,e.reason,
 TO_CHAR(e.event_time,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM') event_time FROM provenance_events e JOIN staff s ON s.staff_id=e.staff_id WHERE EXISTS (SELECT 1 FROM audit_log x WHERE x.event_id=e.event_id AND (
 JSON_VALUE(COALESCE(x.new_data,x.old_data),'$.job_id' RETURNING NUMBER NULL ON ERROR)=v_job
 OR (x.table_name='DEVICES' AND x.row_key=(SELECT TO_CHAR(device_id) FROM repair_jobs WHERE job_id=v_job))
 OR (x.table_name='CUSTOMERS' AND x.row_key=(SELECT TO_CHAR(d.customer_id) FROM devices d JOIN repair_jobs j ON j.device_id=d.device_id WHERE j.job_id=v_job))
 OR (x.table_name='ESTIMATE_PARTS' AND JSON_VALUE(COALESCE(x.new_data,x.old_data),'$.estimate_id' RETURNING NUMBER NULL ON ERROR) IN (SELECT estimate_id FROM repair_estimates WHERE job_id=v_job))
 OR (x.table_name='DECISION_PARTS' AND JSON_VALUE(COALESCE(x.new_data,x.old_data),'$.claim_id' RETURNING NUMBER NULL ON ERROR) IN (SELECT claim_id FROM warranty_claims WHERE job_id=v_job))
 OR (x.table_name='PARTS' AND x.row_key IN (SELECT TO_CHAR(part_id) FROM decision_parts dp JOIN warranty_claims wc ON wc.claim_id=dp.claim_id WHERE wc.job_id=v_job))
)) ORDER BY e.event_id DESC;

	-- View : 15 - EVENT
	ELSIF p_resource='event' THEN
		IF p_role NOT IN ('MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;

		OPEN p_result FOR SELECT e.event_id,e.staff_id,s.staff_name,e.db_user,e.reason,
 TO_CHAR(e.event_time,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM') event_time FROM provenance_events e JOIN staff s ON s.staff_id=e.staff_id WHERE e.event_id=v_event;

	-- View : 16 - AUDIT
	ELSIF p_resource='audit' THEN
		IF p_role NOT IN ('MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;

		OPEN p_result FOR SELECT a.audit_id,a.event_id,a.table_name,a.row_key,a.operation_type,
 a.old_data,a.new_data,e.staff_id,s.staff_name,e.reason,
 TO_CHAR(a.changed_at,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM') changed_at FROM audit_log a
 JOIN provenance_events e ON e.event_id=a.event_id JOIN staff s ON s.staff_id=e.staff_id WHERE (v_table IS NULL OR a.table_name=v_table) AND (v_staff IS NULL OR e.staff_id=v_staff)
 AND (v_since IS NULL OR a.changed_at>=TO_TIMESTAMP_TZ(v_since,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM'))
 AND (v_until IS NULL OR a.changed_at<TO_TIMESTAMP_TZ(v_until,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM')) AND (v_event IS NULL OR e.event_id=v_event) AND (v_job IS NULL OR EXISTS (SELECT 1 FROM audit_log x WHERE x.event_id=e.event_id AND (
 JSON_VALUE(COALESCE(x.new_data,x.old_data),'$.job_id' RETURNING NUMBER NULL ON ERROR)=v_job
 OR (x.table_name='DEVICES' AND x.row_key=(SELECT TO_CHAR(device_id) FROM repair_jobs WHERE job_id=v_job))
 OR (x.table_name='CUSTOMERS' AND x.row_key=(SELECT TO_CHAR(d.customer_id) FROM devices d JOIN repair_jobs j ON j.device_id=d.device_id WHERE j.job_id=v_job))
 OR (x.table_name='ESTIMATE_PARTS' AND JSON_VALUE(COALESCE(x.new_data,x.old_data),'$.estimate_id' RETURNING NUMBER NULL ON ERROR) IN (SELECT estimate_id FROM repair_estimates WHERE job_id=v_job))
 OR (x.table_name='DECISION_PARTS' AND JSON_VALUE(COALESCE(x.new_data,x.old_data),'$.claim_id' RETURNING NUMBER NULL ON ERROR) IN (SELECT claim_id FROM warranty_claims WHERE job_id=v_job))
 OR (x.table_name='PARTS' AND x.row_key IN (SELECT TO_CHAR(part_id) FROM decision_parts dp JOIN warranty_claims wc ON wc.claim_id=dp.claim_id WHERE wc.job_id=v_job))
))) ORDER BY a.audit_id DESC;

	-- View : 17 - CATALOG AUDIT
	ELSIF p_resource='catalog_audit' THEN
		IF p_role NOT IN ('SUPERVISOR','MANAGER') THEN
			RAISE_APPLICATION_ERROR(-20301,'You do not have permission for this view.');
		END IF;

		OPEN p_result FOR SELECT a.audit_id,a.event_id,a.table_name,a.row_key,a.operation_type,
 a.old_data,a.new_data,e.staff_id,s.staff_name,e.reason,
 TO_CHAR(a.changed_at,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM') changed_at FROM audit_log a
 JOIN provenance_events e ON e.event_id=a.event_id JOIN staff s ON s.staff_id=e.staff_id WHERE a.table_name='PARTS' AND (v_table IS NULL OR a.table_name=v_table) AND (v_staff IS NULL OR e.staff_id=v_staff)
 AND (v_since IS NULL OR a.changed_at>=TO_TIMESTAMP_TZ(v_since,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM'))
 AND (v_until IS NULL OR a.changed_at<TO_TIMESTAMP_TZ(v_until,'YYYY-MM-DD"T"HH24:MI:SS.FF6TZH:TZM')) ORDER BY a.audit_id DESC;

	ELSE
		RAISE_APPLICATION_ERROR(-20301,'Unsupported data view.');
	END IF;
 END;
END repair_read_api;
/

/*
==============================================================================
    PACKAGE SPECIFICATION : RT_DIRECTORY_API
==============================================================================

    Expose staff lookup and readiness to RT_DIRECTORY.
*/

CREATE OR REPLACE PACKAGE rt_directory_api AUTHID DEFINER
AS

 PROCEDURE list_staff(
   p_result  OUT SYS_REFCURSOR
 );

 PROCEDURE readiness(
   p_result  OUT SYS_REFCURSOR
 );
END rt_directory_api;
/


/*
==============================================================================
    PACKAGE BODY : RT_DIRECTORY_API
==============================================================================

    Expose staff lookup and readiness to RT_DIRECTORY.
*/

CREATE OR REPLACE PACKAGE BODY rt_directory_api
AS


 /*
 ==============================================================================
     PROCEDURE : 01 - LIST STAFF
 ==============================================================================

     Return staff identities and roles for the acting-staff selector.
     This lookup does not grant direct business-table access.
 */

 PROCEDURE list_staff(
   p_result  OUT SYS_REFCURSOR
 )
 IS
 BEGIN
	OPEN p_result FOR SELECT staff_id,staff_name,staff_role FROM staff ORDER BY staff_id;
 END;


 /*
 ==============================================================================
     PROCEDURE : 02 - READINESS
 ==============================================================================

     Return connection identity and installation readiness
     information for the directory diagnostic.
 */

 PROCEDURE readiness(
   p_result  OUT SYS_REFCURSOR
 )
 IS
 BEGIN
	OPEN p_result FOR SELECT SYS_CONTEXT('USERENV','SESSION_USER') connected_user,
 SYS_CONTEXT('USERENV','CON_NAME') container_name,
 (SELECT COUNT(*) FROM user_errors WHERE attribute='ERROR') compilation_errors,
 (SELECT COUNT(*) FROM user_objects WHERE object_name IN
 ('REPAIR_ACCESS','REPAIR_WORKFLOW_API','REPAIR_READ_API','RT_DIRECTORY_API',
 'RT_FRONT_DESK_API','RT_SUPERVISOR_API','RT_INSPECTOR_API','RT_MANAGER_API')
 AND object_type IN ('PACKAGE','PACKAGE BODY') AND status='VALID') valid_packages FROM dual;
 END;
END rt_directory_api;
/

/*
==============================================================================
    ROLE : FRONT_DESK
==============================================================================

    Expose role-specific reads and supported audited workflows.
*/

/*
==============================================================================
    PACKAGE SPECIFICATION : RT_FRONT_DESK_API
==============================================================================

    Expose front-desk reads and atomic check-in.
*/

CREATE OR REPLACE PACKAGE rt_front_desk_api AUTHID DEFINER
AS

 PROCEDURE read_result(
   p_actor     IN  NUMBER,
   p_resource  IN  VARCHAR2,
   p_filters   IN  CLOB,
   p_result    OUT SYS_REFCURSOR
 );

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
END rt_front_desk_api;
/


/*
==============================================================================
    PACKAGE BODY : RT_FRONT_DESK_API
==============================================================================

    Expose front-desk reads and atomic check-in.
*/

CREATE OR REPLACE PACKAGE BODY rt_front_desk_api
AS


 /*
 ==============================================================================
     PROCEDURE : 01 - READ RESULT
 ==============================================================================

     Return an allowlisted view through SYS_REFCURSOR with
     the applicable actor, role, and repair-access checks.
 */

 PROCEDURE read_result(
   p_actor     IN  NUMBER,
   p_resource  IN  VARCHAR2,
   p_filters   IN  CLOB,
   p_result    OUT SYS_REFCURSOR
 )
 IS
 BEGIN
	repair_read_api.read_result(p_actor,'FRONT_DESK',p_resource,p_filters,p_result);
 END;


 /*
 ==============================================================================
     PROCEDURE : 02 - CHECK IN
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
 BEGIN
	repair_workflow_api.check_in(p_actor,p_reason,p_customer,p_name,p_phone,p_device,p_serial,p_model,p_purchase,p_expiry,p_intake,p_fault,p_job);
 END;
END rt_front_desk_api;
/

/*
==============================================================================
    ROLE : SUPERVISOR
==============================================================================

    Expose role-specific reads and supported audited workflows.
*/

/*
==============================================================================
    PACKAGE SPECIFICATION : RT_SUPERVISOR_API
==============================================================================

    Expose supervisor reads, estimates, and price updates.
*/

CREATE OR REPLACE PACKAGE rt_supervisor_api AUTHID DEFINER
AS

 PROCEDURE read_result(
   p_actor     IN  NUMBER,
   p_resource  IN  VARCHAR2,
   p_filters   IN  CLOB,
   p_result    OUT SYS_REFCURSOR
 );

 PROCEDURE prepare_estimate(
   p_actor   IN  NUMBER,
   p_job     IN  NUMBER,
   p_labor   IN  NUMBER,
   p_parts   IN  CLOB,
   p_reason  IN  VARCHAR2
 );

 PROCEDURE update_price(
   p_actor   IN  NUMBER,
   p_part    IN  NUMBER,
   p_price   IN  NUMBER,
   p_reason  IN  VARCHAR2
 );
END rt_supervisor_api;
/


/*
==============================================================================
    PACKAGE BODY : RT_SUPERVISOR_API
==============================================================================

    Expose supervisor reads, estimates, and price updates.
*/

CREATE OR REPLACE PACKAGE BODY rt_supervisor_api
AS


 /*
 ==============================================================================
     PROCEDURE : 01 - READ RESULT
 ==============================================================================

     Return an allowlisted view through SYS_REFCURSOR with
     the applicable actor, role, and repair-access checks.
 */

 PROCEDURE read_result(
   p_actor     IN  NUMBER,
   p_resource  IN  VARCHAR2,
   p_filters   IN  CLOB,
   p_result    OUT SYS_REFCURSOR
 )
 IS
 BEGIN
	repair_read_api.read_result(p_actor,'SUPERVISOR',p_resource,p_filters,p_result);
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
 BEGIN
	repair_workflow_api.prepare_estimate(p_actor,p_job,p_labor,p_parts,p_reason);
 END;


 /*
 ==============================================================================
     PROCEDURE : 03 - UPDATE PRICE
 ==============================================================================

     Delegate an authorized catalog price change to the audited
     workflow or core implementation.
 */

 PROCEDURE update_price(
   p_actor   IN  NUMBER,
   p_part    IN  NUMBER,
   p_price   IN  NUMBER,
   p_reason  IN  VARCHAR2
 )
 IS
 BEGIN
	repair_workflow_api.update_price(p_actor,'SUPERVISOR',p_part,p_price,p_reason);
 END;
END rt_supervisor_api;
/

/*
==============================================================================
    ROLE : INSPECTOR
==============================================================================

    Expose role-specific reads and supported audited workflows.
*/

/*
==============================================================================
    PACKAGE SPECIFICATION : RT_INSPECTOR_API
==============================================================================

    Expose inspector reads, inspections, and corrections.
*/

CREATE OR REPLACE PACKAGE rt_inspector_api AUTHID DEFINER
AS

 PROCEDURE read_result(
   p_actor     IN  NUMBER,
   p_resource  IN  VARCHAR2,
   p_filters   IN  CLOB,
   p_result    OUT SYS_REFCURSOR
 );

 PROCEDURE inspect(
   p_actor     IN  NUMBER,
   p_job       IN  NUMBER,
   p_damage    IN  CHAR,
   p_findings  IN  VARCHAR2,
   p_reason    IN  VARCHAR2
 );
END rt_inspector_api;
/


/*
==============================================================================
    PACKAGE BODY : RT_INSPECTOR_API
==============================================================================

    Expose inspector reads, inspections, and corrections.
*/

CREATE OR REPLACE PACKAGE BODY rt_inspector_api
AS


 /*
 ==============================================================================
     PROCEDURE : 01 - READ RESULT
 ==============================================================================

     Return an allowlisted view through SYS_REFCURSOR with
     the applicable actor, role, and repair-access checks.
 */

 PROCEDURE read_result(
   p_actor     IN  NUMBER,
   p_resource  IN  VARCHAR2,
   p_filters   IN  CLOB,
   p_result    OUT SYS_REFCURSOR
 )
 IS
 BEGIN
	repair_read_api.read_result(p_actor,'INSPECTOR',p_resource,p_filters,p_result);
 END;


 /*
 ==============================================================================
     PROCEDURE : 02 - INSPECT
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
 BEGIN
	repair_workflow_api.inspect(p_actor,p_job,p_damage,p_findings,p_reason);
 END;
END rt_inspector_api;
/

/*
==============================================================================
    ROLE : MANAGER
==============================================================================

    Expose role-specific reads and supported audited workflows.
*/

/*
==============================================================================
    PACKAGE SPECIFICATION : RT_MANAGER_API
==============================================================================

    Expose Manager reads and all supported workflow operations.
*/

CREATE OR REPLACE PACKAGE rt_manager_api AUTHID DEFINER
AS

 PROCEDURE read_result(
   p_actor     IN  NUMBER,
   p_resource  IN  VARCHAR2,
   p_filters   IN  CLOB,
   p_result    OUT SYS_REFCURSOR
 );

 PROCEDURE update_price(
   p_actor   IN  NUMBER,
   p_part    IN  NUMBER,
   p_price   IN  NUMBER,
   p_reason  IN  VARCHAR2
 );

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
END rt_manager_api;
/


/*
==============================================================================
    PACKAGE BODY : RT_MANAGER_API
==============================================================================

    Expose Manager reads and all supported workflow operations.
*/

CREATE OR REPLACE PACKAGE BODY rt_manager_api
AS


 /*
 ==============================================================================
     PROCEDURE : 01 - READ RESULT
 ==============================================================================

     Return an allowlisted view through SYS_REFCURSOR with
     the applicable actor, role, and repair-access checks.
 */

 PROCEDURE read_result(
   p_actor     IN  NUMBER,
   p_resource  IN  VARCHAR2,
   p_filters   IN  CLOB,
   p_result    OUT SYS_REFCURSOR
 )
 IS
 BEGIN
	repair_read_api.read_result(p_actor,'MANAGER',p_resource,p_filters,p_result);
 END;


 /*
 ==============================================================================
     PROCEDURE : 02 - UPDATE PRICE
 ==============================================================================

     Delegate an authorized catalog price change to the audited
     workflow or core implementation.
 */

 PROCEDURE update_price(
   p_actor   IN  NUMBER,
   p_part    IN  NUMBER,
   p_price   IN  NUMBER,
   p_reason  IN  VARCHAR2
 )
 IS
 BEGIN
	repair_workflow_api.update_price(p_actor,'MANAGER',p_part,p_price,p_reason);
 END;


 /*
 ==============================================================================
     PROCEDURE : 03 - CHECK IN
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
 BEGIN
	repair_workflow_api.check_in(p_actor,p_reason,p_customer,p_name,p_phone,p_device,p_serial,p_model,p_purchase,p_expiry,p_intake,p_fault,p_job);
 END;


 /*
 ==============================================================================
     PROCEDURE : 04 - PREPARE ESTIMATE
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
 BEGIN
	repair_workflow_api.prepare_estimate(p_actor,p_job,p_labor,p_parts,p_reason);
 END;


 /*
 ==============================================================================
     PROCEDURE : 05 - INSPECT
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
 BEGIN
	repair_workflow_api.inspect(p_actor,p_job,p_damage,p_findings,p_reason);
 END;
END rt_manager_api;
/

/*
==============================================================================
    COMPILATION VERIFICATION
==============================================================================

    Display errors and stop if a project object failed compilation.
*/

SELECT name,type,line,text FROM user_errors WHERE attribute='ERROR' ORDER BY name,sequence;
DECLARE
  v_errors NUMBER;
BEGIN
	SELECT COUNT(*) INTO v_errors FROM user_errors WHERE attribute='ERROR';
	IF v_errors>0 THEN
		RAISE_APPLICATION_ERROR(-20310,'Compilation errors remain. Review USER_ERRORS.');
	END IF;
END;
/


PROMPT Role API packages installed. Run 12_create_runtime_accounts.sql as SYSTEM next.
