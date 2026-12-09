/*
==============================================================================
    MANAGER ACCESS PACKAGE UPDATE
==============================================================================

    Purpose:
    Replace the authorization body and Manager entry points so
    RT_MANAGER can use all supported workflows.

    How to run in CMD / SQL*Plus:
    @15_update_manager_access.sql

    Requirements:
    Run as REPAIR_PROJECT in XEPDB1 after scripts 10 and 11.
    Package DDL commits automatically. This script creates no accounts,
    changes no grants, and inserts or deletes no business rows.
    Run 13_verify_workflows.sql after successful compilation.
*/


/*
==============================================================================
    EXECUTION CONFIGURATION
==============================================================================
*/

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON
SET SERVEROUTPUT ON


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
    Run script 13 after a successful update.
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


PROMPT Manager access update completed. Run 13_verify_workflows.sql next.
