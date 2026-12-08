/* SQL*Plus evidence of EXECUTE-only privileges. No business rows are changed.
   User: run this separately; enter the RT_FRONT_DESK password when prompted. */
WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
SET ECHO ON
CONNECT rt_front_desk@localhost:1521/XEPDB1
SHOW USER
VARIABLE staff_rows REFCURSOR
VARIABLE denied_rows REFCURSOR
PROMPT Direct owner-table access should fail with ORA-00942:
WHENEVER SQLERROR CONTINUE NONE
SELECT * FROM repair_project.customers;
PROMPT Another role's package should fail with a privilege/identifier error:
EXEC repair_project.rt_manager_api.read_result(6,'customers','{}',:denied_rows)
PROMPT Our own package with the wrong staff role should fail with ORA-20301:
EXEC repair_project.rt_front_desk_api.read_result(6,'customers','{}',:denied_rows)
WHENEVER SQLERROR EXIT FAILURE ROLLBACK
PROMPT Our granted lookup with a front-desk staff member should succeed:
EXEC repair_project.rt_front_desk_api.read_result(1,'customers','{}',:staff_rows)
PRINT staff_rows
ROLLBACK;
SET ECHO OFF
