/* Run as SYSTEM in XEPDB1 AFTER owner scripts 10 and 11.
   Creates five NEW restricted accounts; never modifies an existing account.
   Password input is hidden. Choose passwords without double quotes or &.
   No owner table grants, broad roles, or core-package grants are issued. */
WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET ECHO OFF
SET VERIFY OFF
SET DEFINE ON
SET SERVEROUTPUT ON
DECLARE
  v_count NUMBER;
BEGIN
	IF USER<>'SYSTEM' OR SYS_CONTEXT('USERENV','CON_NAME')<>'XEPDB1' THEN
		RAISE_APPLICATION_ERROR(-20310,'Connect as SYSTEM to XEPDB1.');
	END IF;
	SELECT COUNT(*) INTO v_count FROM dba_users WHERE username IN
    ('RT_DIRECTORY','RT_FRONT_DESK','RT_SUPERVISOR','RT_INSPECTOR','RT_MANAGER');
	IF v_count>0 THEN
		RAISE_APPLICATION_ERROR(-20310,'A runtime account already exists. Stop and inspect grants; this provisioning script is first-run only.');
	END IF;
	SELECT COUNT(*) INTO v_count FROM dba_objects WHERE owner='REPAIR_PROJECT'
    AND object_name IN ('RT_DIRECTORY_API','RT_FRONT_DESK_API','RT_SUPERVISOR_API','RT_INSPECTOR_API','RT_MANAGER_API')
    AND object_type IN ('PACKAGE','PACKAGE BODY') AND status='VALID';
	IF v_count<>10 THEN
		RAISE_APPLICATION_ERROR(-20310,'Install and compile the five role packages first.');
	END IF;
END;
/

ACCEPT runtime_password CHAR PROMPT 'Choose RT_DIRECTORY password: ' HIDE
CREATE USER rt_directory IDENTIFIED BY "&runtime_password";
UNDEFINE runtime_password
GRANT CREATE SESSION TO rt_directory;
GRANT EXECUTE ON repair_project.rt_directory_api TO rt_directory;

ACCEPT runtime_password CHAR PROMPT 'Choose RT_FRONT_DESK password: ' HIDE
CREATE USER rt_front_desk IDENTIFIED BY "&runtime_password";
UNDEFINE runtime_password
GRANT CREATE SESSION TO rt_front_desk;
GRANT EXECUTE ON repair_project.rt_front_desk_api TO rt_front_desk;

ACCEPT runtime_password CHAR PROMPT 'Choose RT_SUPERVISOR password: ' HIDE
CREATE USER rt_supervisor IDENTIFIED BY "&runtime_password";
UNDEFINE runtime_password
GRANT CREATE SESSION TO rt_supervisor;
GRANT EXECUTE ON repair_project.rt_supervisor_api TO rt_supervisor;

ACCEPT runtime_password CHAR PROMPT 'Choose RT_INSPECTOR password: ' HIDE
CREATE USER rt_inspector IDENTIFIED BY "&runtime_password";
UNDEFINE runtime_password
GRANT CREATE SESSION TO rt_inspector;
GRANT EXECUTE ON repair_project.rt_inspector_api TO rt_inspector;

ACCEPT runtime_password CHAR PROMPT 'Choose RT_MANAGER password: ' HIDE
CREATE USER rt_manager IDENTIFIED BY "&runtime_password";
UNDEFINE runtime_password
GRANT CREATE SESSION TO rt_manager;
GRANT EXECUTE ON repair_project.rt_manager_api TO rt_manager;

SET DEFINE OFF
SELECT grantee,privilege FROM dba_sys_privs
WHERE grantee IN ('RT_DIRECTORY','RT_FRONT_DESK','RT_SUPERVISOR','RT_INSPECTOR','RT_MANAGER')
ORDER BY grantee;
SELECT grantee,owner,table_name,privilege FROM dba_tab_privs
WHERE grantee IN ('RT_DIRECTORY','RT_FRONT_DESK','RT_SUPERVISOR','RT_INSPECTOR','RT_MANAGER') ORDER BY grantee;
PROMPT Add the five passwords to your existing .env using .env.example as a reference.
