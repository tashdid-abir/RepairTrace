/*
==============================================================================
    DATABASE SCHEMA INSTALLATION
==============================================================================

    Purpose:
    Create eleven tables, keys and constraints, and four lookup indexes.

    How to run in CMD / SQL*Plus:
    @01_create_tables.sql

    Requirements:
    Use an empty dedicated schema with CREATE TABLE, CREATE SEQUENCE,
    and tablespace quota. Identity columns create internal sequences.
    Oracle DDL commits automatically. Run once. Editing this file does not
    migrate tables that already exist.
    Quantity NUMBER fields retain fractional inputs so CHECK can reject them.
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
    TABLE 01. CUSTOMERS
==============================================================================

    Customer names and contact references. Each device belongs to a
    customer.
*/

CREATE TABLE customers (
 customer_id NUMBER PRIMARY KEY,
 customer_name VARCHAR2(100) NOT NULL,
 phone VARCHAR2(30) NOT NULL
);


/*
==============================================================================
    TABLE 02. STAFF
==============================================================================

    Demonstration staff identities and descriptive roles. Roles do not grant
    database permissions.
*/

CREATE TABLE staff (
 staff_id NUMBER PRIMARY KEY,
 staff_name VARCHAR2(100) NOT NULL,
 staff_role VARCHAR2(30) NOT NULL
);


/*
==============================================================================
    TABLE 03. DEVICES
==============================================================================

    Physical devices, owners, serial numbers, purchase dates, and warranty
    dates.
*/

CREATE TABLE devices (
 device_id NUMBER PRIMARY KEY,
 customer_id NUMBER NOT NULL REFERENCES customers(customer_id),
 serial_number VARCHAR2(80) NOT NULL UNIQUE,
 device_model VARCHAR2(100) NOT NULL,
 purchase_date DATE NOT NULL,
 warranty_expiry DATE NOT NULL,

  -- Integrity constraints
 CONSTRAINT ck_device_dates CHECK (warranty_expiry >= purchase_date)
);


/*
==============================================================================
    TABLE 04. REPAIR_JOBS
==============================================================================

    One device visit, its reported fault, estimated costs, and current
    customer charge.
*/

CREATE TABLE repair_jobs (
 job_id NUMBER PRIMARY KEY,
 device_id NUMBER NOT NULL REFERENCES devices(device_id),
 intake_date DATE NOT NULL,
 fault_description VARCHAR2(500) NOT NULL,
 labor_cost NUMBER(12,2) DEFAULT 0 NOT NULL,
 parts_cost NUMBER(12,2) DEFAULT 0 NOT NULL,
 customer_charge NUMBER(12,2),

  -- Integrity constraints
 CONSTRAINT ck_job_costs CHECK (
  labor_cost >= 0 AND parts_cost >= 0 AND
  (customer_charge IS NULL OR customer_charge >= 0))
);


/*
==============================================================================
    TABLE 05. INSPECTIONS
==============================================================================

    Append-only inspection revisions, their responsible staff, findings, and
    timestamps.
*/

CREATE TABLE inspections (
 inspection_id NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 job_id NUMBER NOT NULL REFERENCES repair_jobs(job_id),
 revision_no NUMBER NOT NULL,
 accidental_damage CHAR(1) NOT NULL,
 findings VARCHAR2(1000) NOT NULL,
 inspected_by NUMBER NOT NULL REFERENCES staff(staff_id),
 inspected_at TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP NOT NULL,

  -- Integrity constraints
 CONSTRAINT uq_inspection_revision UNIQUE (job_id, revision_no),
 CONSTRAINT ck_inspection_damage CHECK (accidental_damage IN ('Y','N')),
 CONSTRAINT ck_inspection_revision CHECK (revision_no > 0 AND revision_no = TRUNC(revision_no))
);


/*
==============================================================================
    TABLE 06. PARTS
==============================================================================

    Current replacement-parts catalog and catalog prices.
*/

CREATE TABLE parts (
 part_id NUMBER PRIMARY KEY,
 part_name VARCHAR2(100) NOT NULL,
 catalog_price NUMBER(12,2) NOT NULL,

  -- Integrity constraints
 CONSTRAINT ck_part_price CHECK (catalog_price >= 0)
);


/*
==============================================================================
    TABLE 07. REPAIR_PARTS
==============================================================================

    Current parts assigned to repairs, with integer quantities and recorded
    unit prices.
*/

CREATE TABLE repair_parts (
 repair_part_id NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 job_id NUMBER NOT NULL REFERENCES repair_jobs(job_id),
 part_id NUMBER NOT NULL REFERENCES parts(part_id),
 quantity NUMBER NOT NULL,
 unit_price NUMBER(12,2) NOT NULL,

  -- Integrity constraints
 CONSTRAINT uq_job_part UNIQUE (job_id, part_id),
 CONSTRAINT ck_repair_part_qty CHECK (quantity BETWEEN 1 AND 999999 AND quantity = TRUNC(quantity)),
 CONSTRAINT ck_repair_part_price CHECK (unit_price >= 0)
);


/*
==============================================================================
    PROVENANCE AND HISTORICAL EVIDENCE
==============================================================================
*/


/*
==============================================================================
    TABLE 08. PROVENANCE_EVENTS
==============================================================================

    Business actions with their responsible staff, database user, time, and
    reason.
*/

CREATE TABLE provenance_events (
 event_id NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 staff_id NUMBER NOT NULL REFERENCES staff(staff_id),
 db_user VARCHAR2(128) NOT NULL,
 event_time TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP NOT NULL,
 reason VARCHAR2(500) NOT NULL
);


/*
==============================================================================
    TABLE 09. WARRANTY_CLAIMS
==============================================================================

    Append-only evaluations, source inspections, and decision-input
    snapshots.
*/

CREATE TABLE warranty_claims (
 claim_id NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 job_id NUMBER NOT NULL REFERENCES repair_jobs(job_id),
 inspection_id NUMBER NOT NULL REFERENCES inspections(inspection_id),
 event_id NUMBER NOT NULL REFERENCES provenance_events(event_id),
 decision VARCHAR2(10) NOT NULL,
 justification VARCHAR2(500) NOT NULL,
 rule_version VARCHAR2(30) DEFAULT 'WARRANTY_V1' NOT NULL,
 intake_date_used DATE NOT NULL,
 purchase_date_used DATE NOT NULL,
 warranty_expiry_used DATE NOT NULL,
 accidental_damage_used CHAR(1) NOT NULL,
 labor_cost_used NUMBER(12,2) NOT NULL,
 parts_cost_used NUMBER(12,2) NOT NULL,
 customer_charge NUMBER(12,2) NOT NULL,
 evaluated_at TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP NOT NULL,

  -- Integrity constraints
 CONSTRAINT ck_claim_decision CHECK (decision IN ('APPROVED','REJECTED')),
 CONSTRAINT ck_claim_damage CHECK (accidental_damage_used IN ('Y','N')),
 CONSTRAINT ck_claim_costs CHECK (
  labor_cost_used >= 0 AND parts_cost_used >= 0 AND customer_charge >= 0)
);


/*
==============================================================================
    TABLE 10. DECISION_PARTS
==============================================================================

    Append-only part-input snapshots. Source IDs intentionally survive
    assignment removal.
*/

CREATE TABLE decision_parts (
 claim_id NUMBER NOT NULL REFERENCES warranty_claims(claim_id),
 repair_part_id NUMBER NOT NULL,
 part_id NUMBER NOT NULL,
 part_name_used VARCHAR2(100) NOT NULL,
 quantity_used NUMBER NOT NULL,
 unit_price_used NUMBER(12,2) NOT NULL,

  -- Integrity constraints
 PRIMARY KEY (claim_id, repair_part_id),
 CONSTRAINT ck_decision_part_values CHECK (
  quantity_used BETWEEN 1 AND 999999 AND quantity_used = TRUNC(quantity_used) AND unit_price_used >= 0)
);


/*
==============================================================================
    TABLE 11. AUDIT_LOG
==============================================================================

    Old/new JSON row snapshots linked to the business event. Audit data
    follows its transaction.
*/

CREATE TABLE audit_log (
 audit_id NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 event_id NUMBER NOT NULL REFERENCES provenance_events(event_id),
 table_name VARCHAR2(30) NOT NULL,
 row_key VARCHAR2(100) NOT NULL,
 operation_type VARCHAR2(6) NOT NULL,
 changed_at TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP NOT NULL,
 old_data CLOB,
 new_data CLOB,

  -- Integrity constraints
 CONSTRAINT ck_audit_operation CHECK (operation_type IN ('INSERT','UPDATE','DELETE')),
 CONSTRAINT ck_audit_old_json CHECK (old_data IS JSON),
 CONSTRAINT ck_audit_new_json CHECK (new_data IS JSON)
);


/*
==============================================================================
    INDEXES
==============================================================================

    Support history by record, events, staff, and repair evaluation.
*/

CREATE INDEX ix_audit_event ON audit_log(event_id);
CREATE INDEX ix_audit_record ON audit_log(table_name,row_key,audit_id);
CREATE INDEX ix_claim_job ON warranty_claims(job_id,claim_id);
CREATE INDEX ix_event_staff ON provenance_events(staff_id,event_time);


PROMPT Schema objects created. See compilation and validation scripts later.
