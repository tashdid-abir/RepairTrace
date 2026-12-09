/*
==============================================================================
    WORKFLOW AND SNAPSHOT VERIFICATION
==============================================================================

    Purpose:
    Display compilation errors, staff roles, and queue counts. Verify
    packages, triggers, queue links, and saved estimate costs.

    How to run in CMD / SQL*Plus:
    @13_verify_workflows.sql

    Requirements:
    Run as REPAIR_PROJECT after scripts 10 and 11. Script 12 creates
    the runtime accounts separately. These read-only checks raise an
    error if an assertion fails; no business rows are changed.
*/


/*
==============================================================================
    EXECUTION CONFIGURATION
==============================================================================
*/

WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET DEFINE OFF
SET SERVEROUTPUT ON


/*
==============================================================================
    01. INSTALLATION OVERVIEW
==============================================================================

    Display compilation errors, staff roles, and queue counts.
*/

SELECT name,type,line,text FROM user_errors WHERE attribute='ERROR' ORDER BY name,sequence;


-- Staff identities and application roles.

SELECT staff_id,staff_name,staff_role FROM staff ORDER BY staff_id;


-- Queue counts by saved workflow stage.

SELECT stage,COUNT(*) jobs FROM repair_workflow GROUP BY stage;

/*
==============================================================================
    02. OBJECT AND SNAPSHOT ASSERTIONS
==============================================================================

    Require valid packages, enabled triggers, complete queue links,
    and consistent saved estimate amounts.
*/

DECLARE
  v_count NUMBER;
BEGIN

	-- Compilation errors must be absent.
	SELECT COUNT(*) INTO v_count FROM user_errors WHERE attribute='ERROR';
	IF v_count<>0 THEN
		RAISE_APPLICATION_ERROR(-20310,'Compilation errors remain.');
	END IF;

	-- Require eight valid package specifications and bodies.
	SELECT COUNT(*) INTO v_count FROM user_objects WHERE object_name IN
    ('REPAIR_ACCESS','REPAIR_WORKFLOW_API','REPAIR_READ_API','RT_DIRECTORY_API',
     'RT_FRONT_DESK_API','RT_SUPERVISOR_API','RT_INSPECTOR_API','RT_MANAGER_API')
    AND object_type IN ('PACKAGE','PACKAGE BODY') AND status='VALID';
	IF v_count<>16 THEN
		RAISE_APPLICATION_ERROR(-20310,'Expected eight valid package specifications and bodies.');
	END IF;

	-- Require all four enabled guard/audit trigger pairs.
	SELECT COUNT(*) INTO v_count FROM user_triggers WHERE trigger_name IN
    ('GUARD_CUSTOMERS','AUDIT_CUSTOMERS','GUARD_REPAIR_WORKFLOW','AUDIT_REPAIR_WORKFLOW',
     'GUARD_REPAIR_ESTIMATES','AUDIT_REPAIR_ESTIMATES','GUARD_ESTIMATE_PARTS','AUDIT_ESTIMATE_PARTS')
    AND status='ENABLED';
	IF v_count<>8 THEN
		RAISE_APPLICATION_ERROR(-20310,'Expected eight enabled extension triggers.');
	END IF;

	-- Every repair must have a workflow queue record.
	SELECT COUNT(*) INTO v_count FROM repair_jobs j WHERE NOT EXISTS
    (SELECT 1 FROM repair_workflow w WHERE w.job_id=j.job_id);
	IF v_count<>0 THEN
		RAISE_APPLICATION_ERROR(-20310,'A repair is missing its queue record.');
	END IF;

	-- Parts costs must equal the saved quantity-times-price sum.
	SELECT COUNT(*) INTO v_count FROM repair_estimates e WHERE e.parts_cost<>
    (SELECT NVL(SUM(p.quantity_used*p.unit_price_used),0) FROM estimate_parts p WHERE p.estimate_id=e.estimate_id);
	IF v_count<>0 THEN
		RAISE_APPLICATION_ERROR(-20310,'An estimate snapshot total differs from its saved parts.');
	END IF;

	-- The queue estimate must belong to the same repair.
	SELECT COUNT(*) INTO v_count FROM repair_workflow w JOIN repair_estimates e ON e.estimate_id=w.estimate_id
    WHERE w.job_id<>e.job_id;
	IF v_count<>0 THEN
		RAISE_APPLICATION_ERROR(-20310,'A workflow refers to another repair estimate.');
	END IF;

	-- Prepared and evaluated repairs must retain an estimate link.
	SELECT COUNT(*) INTO v_count FROM repair_workflow w WHERE w.stage<>'AWAITING_ESTIMATE' AND w.estimate_id IS NULL;
	IF v_count<>0 THEN
		RAISE_APPLICATION_ERROR(-20310,'A prepared repair is missing its estimate.');
	END IF;
	DBMS_OUTPUT.PUT_LINE('Workflow object and snapshot checks passed.');
END;
/
