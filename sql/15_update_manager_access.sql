-- Run as REPAIR_PROJECT in XEPDB1 after scripts 10 and 11.
-- Replaces package logic only; no data or account creation, grants, or deletions.
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON
SET SERVEROUTPUT ON
CREATE OR REPLACE PACKAGE BODY repair_access
AS
 PROCEDURE require_actor(
   p_actor IN  NUMBER,
   p_role  IN  VARCHAR2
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

 PROCEDURE require_job(
   p_actor IN  NUMBER,
   p_role  IN  VARCHAR2,
   p_job   IN  NUMBER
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

CREATE OR REPLACE PACKAGE rt_manager_api AUTHID DEFINER
AS
 PROCEDURE read_result(
   p_actor    IN  NUMBER,
   p_resource IN  VARCHAR2,
   p_filters  IN  CLOB,
   p_result   OUT SYS_REFCURSOR
 );
 PROCEDURE update_price(
   p_actor  IN  NUMBER,
   p_part   IN  NUMBER,
   p_price  IN  NUMBER,
   p_reason IN  VARCHAR2
 );

 PROCEDURE check_in(
   p_actor    IN  NUMBER,
   p_reason   IN  VARCHAR2,
   p_customer IN  NUMBER,
   p_name     IN  VARCHAR2,
   p_phone    IN  VARCHAR2,
   p_device   IN  NUMBER,
   p_serial   IN  VARCHAR2,
   p_model    IN  VARCHAR2,
   p_purchase IN  DATE,
   p_expiry   IN  DATE,
   p_intake   IN  DATE,
   p_fault    IN  VARCHAR2,
   p_job      OUT NUMBER
 );
 PROCEDURE prepare_estimate(
   p_actor  IN  NUMBER,
   p_job    IN  NUMBER,
   p_labor  IN  NUMBER,
   p_parts  IN  CLOB,
   p_reason IN  VARCHAR2
 );
 PROCEDURE inspect(
   p_actor    IN  NUMBER,
   p_job      IN  NUMBER,
   p_damage   IN  CHAR,
   p_findings IN  VARCHAR2,
   p_reason   IN  VARCHAR2
 );
END rt_manager_api;
/
CREATE OR REPLACE PACKAGE BODY rt_manager_api
AS
 PROCEDURE read_result(
   p_actor    IN  NUMBER,
   p_resource IN  VARCHAR2,
   p_filters  IN  CLOB,
   p_result   OUT SYS_REFCURSOR
 )
 IS
 BEGIN
	repair_read_api.read_result(p_actor,'MANAGER',p_resource,p_filters,p_result);
 END;

 PROCEDURE update_price(
   p_actor  IN  NUMBER,
   p_part   IN  NUMBER,
   p_price  IN  NUMBER,
   p_reason IN  VARCHAR2
 )
 IS
 BEGIN
	repair_workflow_api.update_price(p_actor,'MANAGER',p_part,p_price,p_reason);
 END;

 PROCEDURE check_in(
   p_actor    IN  NUMBER,
   p_reason   IN  VARCHAR2,
   p_customer IN  NUMBER,
   p_name     IN  VARCHAR2,
   p_phone    IN  VARCHAR2,
   p_device   IN  NUMBER,
   p_serial   IN  VARCHAR2,
   p_model    IN  VARCHAR2,
   p_purchase IN  DATE,
   p_expiry   IN  DATE,
   p_intake   IN  DATE,
   p_fault    IN  VARCHAR2,
   p_job      OUT NUMBER
 )
 IS
 BEGIN
	repair_workflow_api.check_in(p_actor,p_reason,p_customer,p_name,p_phone,p_device,p_serial,p_model,p_purchase,p_expiry,p_intake,p_fault,p_job);
 END;

 PROCEDURE prepare_estimate(
   p_actor  IN  NUMBER,
   p_job    IN  NUMBER,
   p_labor  IN  NUMBER,
   p_parts  IN  CLOB,
   p_reason IN  VARCHAR2
 )
 IS
 BEGIN
	repair_workflow_api.prepare_estimate(p_actor,p_job,p_labor,p_parts,p_reason);
 END;

 PROCEDURE inspect(
   p_actor    IN  NUMBER,
   p_job      IN  NUMBER,
   p_damage   IN  CHAR,
   p_findings IN  VARCHAR2,
   p_reason   IN  VARCHAR2
 )
 IS
 BEGIN
	repair_workflow_api.inspect(p_actor,p_job,p_damage,p_findings,p_reason);
 END;
END rt_manager_api;
/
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
