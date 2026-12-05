# RepairTrace

**Device repair and warranty management with an explainable database history.**

RepairTrace follows a device through customer registration, repair intake, inspection, parts assignment, and warranty evaluation. It preserves the evidence behind each decision so a repair shop can answer three questions: **Why was this claim approved or rejected? Where did its inputs come from? How did the result change?**

The Oracle database core and Python configuration/connection layer are implemented. The FastAPI routes and Streamlit interface are the next development stage.

## Contents

- [The repair shop workflow](#the-repair-shop-workflow)
- [Architecture and technology](#architecture-and-technology)
- [Getting started](#getting-started)
- [Database design](#database-design)
- [Stored procedures and functions](#stored-procedures-and-functions)
- [Triggers and audit history](#triggers-and-audit-history)
- [Provenance queries](#provenance-queries)
- [Python backend](#python-backend)
- [API and frontend roadmap](#api-and-frontend-roadmap)
- [Verification and development](#verification-and-development)
- [Repository structure](#repository-structure)
- [Design boundaries](#design-boundaries)

## The repair shop workflow

A customer brings a phone with a broken display to the counter. A service advisor registers the device, opens a repair, and records an estimate. A technician adds the required part and inspects the fault. Oracle evaluates the warranty using the intake date, warranty dates, and inspection evidence.

If a supervisor later corrects the inspection, RepairTrace creates a new inspection revision and warranty decision. The earlier rejection, its charge, and its supporting inputs remain available.

```mermaid
flowchart LR
    A[Customer and device] --> B[Open repair]
    B --> C[Parts and labor]
    C --> D[Inspection]
    D --> E[Warranty decision]
    E --> F[Charge and evidence]
    F --> G[Review or correction]
    G --> D
```

### Warranty rules

| Condition | Decision | Customer charge |
|---|---|---|
| Intake is within the inclusive warranty period and the inspection reports no accidental damage | Approved | BDT 0 |
| Intake is outside the warranty period, or accidental damage is reported | Rejected | Labor + assigned parts cost |
| No inspection has been recorded | Not evaluated | Unknown (`NULL`) |

Parts cost is the sum of `quantity × assigned unit price`. An existing assignment retains its agreed price when the catalog price changes.

### Included demonstration

The sample data uses fictional customers and fixed business dates so the scenarios remain reproducible.

| Scenario | Before | After | Preserved history |
|---|---|---|---|
| Supervisor corrects job 1001's inspection | Rejected; BDT 4200 | Approved; BDT 0 | Both inspections and both decisions |
| Battery quantity for job 1002 changes from 1 to 2 | BDT 2000 | BDT 3200 | Original and revised part inputs |
| Battery catalog price increases | BDT 1200 | BDT 1500 | Catalog change; existing assigned price stays 1200 |
| Charging port is added, then removed | BDT 3200 | BDT 3900, then 3200 | The removed port remains in the earlier decision evidence |
| Temporary catalog item is inserted, updated, and deleted | No current row | No current row | All three operations and their old/new values |

## Architecture and technology

The database owns the warranty rules and audit behavior. The application layers will expose those operations through a repair-counter workflow.

```mermaid
flowchart TB
    UI[Streamlit interface - planned] -. HTTP requests .-> API[FastAPI routes - planned]
    API -. database access .-> PY[Python settings and Oracle connection layer]
    PY --> DB[(Oracle database)]
    CLI[SQL Plus scripts] --> DB
    DB --> RULES[REPAIR_API procedures]
    RULES --> EVENTS[Provenance events]
    RULES --> TRIGGERS[Automatic row triggers]
    TRIGGERS --> AUDIT[Old and new JSON snapshots]
```

| Layer | Technology | Current state |
|---|---|---|
| Data and rules | Oracle SQL and PL/SQL | Implemented and demonstrated |
| Provenance | Event context, triggers, JSON CLOB snapshots | Implemented and demonstrated |
| Python foundation | Python 3.12, python-oracledb, Pydantic Settings | Implemented |
| HTTP API | FastAPI and Uvicorn | Dependencies installed; routes planned |
| User interface | Streamlit and HTTPX | Dependencies installed; screens planned |
| Development | uv, pytest, Ruff | Configured; seven Python unit tests authored |

## Getting started

These instructions use PowerShell and SQL*Plus. The database scripts require Oracle Database 19c or newer; the recorded database demonstrations used Oracle 21c XE.

### 1. Clone and prepare Python

Install Git, [uv](https://docs.astral.sh/uv/getting-started/installation/), and access to Oracle/SQL*Plus, then run:

```powershell
git clone https://github.com/tashdid-abir/RepairTrace.git
Set-Location RepairTrace
uv sync --locked
```

`.python-version` selects Python 3.12. `uv.lock` records resolved dependency versions. Commands below run from the repository root unless stated otherwise.

### 2. Prepare a dedicated Oracle account

**For a fresh setup only.** If the RepairTrace database is already installed, keep that schema and skip to Python configuration. The installer intentionally rejects existing project objects.

Connect as an administrator to the pluggable database:

```powershell
sqlplus system@localhost:1521/XEPDB1
```

Enter the administrator password at the prompt. For a new account, run this at `SQL>`:

```sql
SET DEFINE ON
SET VERIFY OFF
ACCEPT project_password CHAR PROMPT 'Choose a project password: ' HIDE

CREATE USER repair_project
IDENTIFIED BY "&project_password"
DEFAULT TABLESPACE users
TEMPORARY TABLESPACE temp
QUOTA 50M ON users;

UNDEFINE project_password

GRANT CREATE SESSION, CREATE TABLE, CREATE SEQUENCE,
      CREATE PROCEDURE, CREATE TRIGGER
TO repair_project;

EXIT
```

`CREATE SEQUENCE` is required because identity columns create internal sequences. The installer checks all five privileges before creating the first table. Adjust the service, tablespaces, and quota to your Oracle environment if needed.

### 3. Install the database once

From the repository root:

```powershell
Set-Location sql
sqlplus repair_project@localhost:1521/XEPDB1
```

Enter the project password, then run:

```sql
SHOW USER
@00_environment.sql
@install.sql
```

`install.sql` runs scripts 01 through 04, checks compilation and required objects, and verifies the initial sample row counts. Do not run those four scripts again after the installer. Oracle DDL commits automatically, so an installation failure can leave created objects behind; inspect an error before retrying.

Capture the initial results before running the demonstration:

| Repair | Labor | Parts | Initial customer charge |
|---|---:|---:|---:|
| 1001 | 1700 | 2500 | 4200 |
| 1002 | 800 | 1200 | 2000 |
| 1003 | 500 | 0 | 0 |

### 4. Run the demonstration and inspect its evidence

In the same SQL*Plus session:

```sql
@09_schema_inspection.sql
@05_demo.sql
@06_provenance_queries.sql
@07_validation.sql
@08_edge_cases.sql
EXIT
```

Run the demonstration once against the initial sample data. It commits its scenarios and creates additional history if repeated. Final charges after one complete demonstration are **BDT 0, BDT 3200, and BDT 0** for jobs 1001, 1002, and 1003.

The edge-case script creates temporary examples and rolls them back. Use a session with no unrelated uncommitted work. If an Oracle or SQL*Plus error appears, stop and inspect it before continuing. After `EXIT`, return from `sql` to the repository root with `Set-Location ..`.

### 5. Configure the Python connection

From the repository root:

```powershell
Copy-Item -LiteralPath '.env.example' -Destination '.env'
```

Copy the template only if `.env` does not already exist. Edit `.env` locally:

```dotenv
APP_NAME=RepairTrace
ORACLE_USER=repair_project
ORACLE_PASSWORD=your_project_password
ORACLE_DSN=localhost:1521/XEPDB1
API_HOST=127.0.0.1
API_PORT=8000
API_BASE_URL=http://127.0.0.1:8000
```

Use your actual password only in the local `.env` file. Git ignores `.env` and `.venv`; the committed example contains no credentials. API settings are reserved for the upcoming application layer.

### 6. Check the Python-to-Oracle connection

```powershell
uv run python -m backend.db.check
```

The command reads the connected user, container, product/version, and the status of the two project packages and their bodies. A successful check prints four `VALID` package entries and confirms that the backend can reach the installed package definitions. It does not call a repair procedure or change business records.

There is no FastAPI or Streamlit launch command yet: their application entry points have not been implemented.

## Database design

The schema contains **11 tables, 12 foreign-key relationships, and four lookup indexes**.

| Table | What it stores | Main connection |
|---|---|---|
| `customers` | Customer name and contact reference | Owns devices |
| `staff` | Staff identity and descriptive role | Referenced by inspections and events |
| `devices` | Owner, serial number, model, purchase and warranty dates | Belongs to a customer |
| `repair_jobs` | Fault, intake date, labor, parts total, and current charge | Belongs to a device |
| `inspections` | Append-only findings, accidental-damage status, revision, and inspector | Belongs to a repair and staff member |
| `parts` | Current parts catalog and catalog prices | Referenced by current assignments |
| `repair_parts` | Current assigned quantities and agreed unit prices | Joins repairs to catalog parts |
| `provenance_events` | Actor, database user, timestamp, and reason for a business action | Groups related changes |
| `warranty_claims` | Immutable decision, justification, rule version, and input snapshots | Links a repair, inspection, and event |
| `decision_parts` | Historical part inputs used by a particular decision | Belongs to a claim |
| `audit_log` | Operation, table, row key, timestamp, and old/new JSON | Belongs to an event |

`decision_parts` keeps source assignment and catalog IDs as historical identifiers, without foreign keys back to those current rows. Removing an assignment therefore does not erase the inputs of an earlier decision. Its `claim_id` remains a foreign key to `warranty_claims`.

## Stored procedures and functions

### `repair_api`: eight public operations

Every public operation accepts a staff ID and a reason. The package starts a provenance event, performs the supported change, and clears the event context. It uses a savepoint to undo its own partial work on failure; the caller decides when to commit.

| Procedure | What it does |
|---|---|
| `register_device` | Registers a device for an existing customer and validates its warranty dates. |
| `open_job` | Opens a repair with its fault, intake date, and nonnegative labor estimate. |
| `inspect_job` | Adds an inspection revision and automatically evaluates the warranty in the same event. |
| `evaluate_claim` | Creates a new evaluation using the latest inspection and current repair inputs. |
| `set_repair_part` | Adds a part or changes its whole-number quantity, retaining an existing assignment's price. |
| `remove_repair_part` | Removes a current assignment and refreshes the repair estimate. |
| `set_labor` | Changes labor cost and refreshes the estimate and decision when inspection evidence exists. |
| `update_part_price` | Updates the current catalog price while preserving assigned and historical prices. |

### Three private helpers

| Helper | Responsibility |
|---|---|
| `lock_job` | Locks the repair row while a supported operation changes its inputs. |
| `evaluate_internal` | Applies `WARRANTY_V1`, saves decision inputs and part snapshots, and updates the current estimate. |
| `refresh_job` | Reevaluates an inspected repair; otherwise updates parts cost and keeps the charge unknown. |

These helpers are package internals, not callable public operations.

### `provenance_ctx`: three procedures and one function

| Member | Type | Responsibility |
|---|---|---|
| `begin_event` | Procedure | Inserts an event and remembers its generated ID in the current database session. |
| `end_event` | Procedure | Clears the session's active event ID. |
| `write_audit` | Procedure | Saves an affected row's old/new JSON under the active event. |
| `current_event` | Function | Returns the active event ID or rejects a tracked change without an event. |

The SQL validation and edge-case scripts also contain local assertion helpers. Those are verification utilities, separate from the two application packages.

## Triggers and audit history

There are **16 triggers**: seven guard/audit pairs and two history-protection triggers.

| Table | Guard trigger | Audit trigger |
|---|---|---|
| `devices` | `guard_devices` | `audit_devices` |
| `repair_jobs` | `guard_repair_jobs` | `audit_repair_jobs` |
| `inspections` | `guard_inspections` | `audit_inspections` |
| `parts` | `guard_parts` | `audit_parts` |
| `repair_parts` | `guard_repair_parts` | `audit_repair_parts` |
| `warranty_claims` | `guard_warranty_claims` | `audit_warranty_claims` |
| `decision_parts` | `guard_decision_parts` | `audit_decision_parts` |

Guards require an active event and reject primary-key changes. The inspection, claim, and decision-part guards also reject updates and deletes, preserving earlier evidence. Audit triggers capture each affected row using `:OLD` and `:NEW`, including multirow statements.

| Additional trigger | What it protects |
|---|---|
| `protect_provenance_events` | Rejects updates and deletes of recorded business events. |
| `protect_audit_log` | Rejects updates and deletes of audit history. |

For example, a corrected inspection produces an inspection row, a new claim, its part snapshots, and an updated repair estimate. Their audit entries share the same event ID. Business changes and audit entries belong to the same transaction and roll back together.

## Provenance queries

[`06_provenance_queries.sql`](sql/06_provenance_queries.sql) contains eight annotated queries.

| Query | Question answered | Category |
|---|---|---|
| Q1 | Why was the latest warranty decision made? | Why provenance |
| Q2 | Which inspection and device inputs support each decision? | Where provenance |
| Q3 | Which saved quantities, prices, and labor explain an earlier estimate? | Where and how provenance |
| Q4 | How did the decision and customer charge evolve? | How provenance |
| Q5 | Which related row changes came from one business operation? | How provenance |
| Q6 | What did a staff member change within a time range? | Actor auditing |
| Q7 | How did a catalog price change over time? | Attribute history |
| Q8 | What happened to a catalog row that has since been deleted? | Record lifecycle auditing |

The historical snapshots support explanations of earlier results. Actor logs alone do not establish the source lineage of a decision.

## Python backend

The current backend provides the connection foundation without duplicating Oracle's warranty logic.

| Module | Responsibility |
|---|---|
| [`backend/core/config.py`](backend/core/config.py) | Loads `.env` from the repository root, validates required settings, keeps the password as `SecretStr`, and caches settings. |
| [`backend/db/connection.py`](backend/db/connection.py) | Opens Oracle connections and reads database/package metadata for the connection check. |
| [`backend/db/check.py`](backend/db/check.py) | Provides the terminal connection check and readable configuration/database error messages. |
| `backend/api/` | Prepared for HTTP routes. |
| `backend/schemas/` | Prepared for request and response models. |

## API and frontend roadmap

### FastAPI

| Area | Planned behavior |
|---|---|
| Customer and device intake | Search/create customers, list devices, and call `register_device`. |
| Repair management | Open repairs and retrieve their current details. |
| Parts and labor | Assign/remove parts and change labor through the existing procedures. |
| Inspection and warranty | Record inspection revisions, evaluate claims, and return decisions with explanations. |
| Catalog | Read parts and update catalog prices through `update_part_price`. |
| History | Retrieve inspection revisions, decision snapshots, events, and old/new audit values. |

Writes will commit on success and roll back on failure. Database values will be passed as parameters. The API will return the Oracle results to the UI and clear event context before reusing connections.

### Streamlit

The planned interface has three areas: **New repair**, **Existing repairs**, and **Parts catalog**. A worker will select an acting staff member and follow the customer-to-device-to-repair flow. Each repair will expose inspections, assigned parts, charges, warranty decisions, and the evidence behind earlier evaluations.

Staff selection provides demonstration attribution; staff login and authorization are outside the current scope.

## Verification and development

### Database evidence

The recorded Oracle 21c XE execution completed **14 validation checks and 19 edge-case tests**. The schema inspection listed 68 columns across 11 tables, 11 primary keys, 12 foreign keys, and 592 stored source lines across the 16 triggers.

| Script | Purpose |
|---|---|
| [`00_environment.sql`](sql/00_environment.sql) | Displays Oracle version, schema/container, privileges, and existing project objects. |
| [`install.sql`](sql/install.sql) | Runs setup and sample data after preflight, then checks compilation and inventory. |
| [`05_demo.sql`](sql/05_demo.sql) | Demonstrates five committed business scenarios. |
| [`06_provenance_queries.sql`](sql/06_provenance_queries.sql) | Retrieves eight explanations and history views. |
| [`07_validation.sql`](sql/07_validation.sql) | Checks objects, constraints, evidence, arithmetic, warranty rules, and final demo results. |
| [`08_edge_cases.sql`](sql/08_edge_cases.sql) | Exercises boundaries, invalid input, history protection, multirow audit, and rollback. |
| [`09_schema_inspection.sql`](sql/09_schema_inspection.sql) | Displays columns, keys, and trigger source for inspection and screenshots. |

### Python checks

From the repository root:

```powershell
uv run pytest
uv run ruff check backend tests
uv run ruff format --check backend tests
```

The seven unit tests cover settings, blank/missing credentials, password representation, connection arguments, and metadata reporting. Connection tests use fake database objects; they do not establish live Oracle connectivity. Run the connection-check command separately against your own Oracle installation.

## Repository structure

```text
RepairTrace/
├── README.md
├── backend/
│   ├── api/                 # HTTP routes: planned
│   ├── core/config.py       # Environment settings
│   ├── db/connection.py     # Oracle connection and metadata reads
│   ├── db/check.py          # Terminal connection check
│   └── schemas/             # Request/response models: planned
├── frontend/
│   ├── assets/
│   └── pages/               # Streamlit screens: planned
├── sql/                     # Eleven setup, demo, query, and verification scripts
├── tests/                   # Settings and connection unit tests
├── .vscode/                 # Python interpreter and editor configuration
├── .editorconfig
├── .env.example
├── .gitignore
├── .python-version
├── pyproject.toml
└── uv.lock
```

The local virtual environment and real `.env` file are excluded from version control. Academic source materials, the working plan, and raw development transcripts are maintained separately from this repository.

## Design boundaries

- RepairTrace models repair estimates, warranty decisions, and their evidence; inventory stock and payment collection are outside its scope.
- History is protected against ordinary updates/deletes. A schema owner can still alter or disable database objects; this is not a tamper-proof audit service.
- Staff identity is supplied by the caller, while the database username is also recorded.
- Procedures manage their own savepoints, but callers control commits. Rolled-back attempts do not remain in the audit tables, and identity values may have gaps.
- Supported business changes should use `repair_api` so dependent calculations stay consistent.

The project demonstrates relational modeling, PL/SQL packages, row triggers, transaction handling, JSON audit snapshots, provenance queries, Python configuration, and isolated database-access tests. HTTP integration and the repair-counter UI build on that database foundation.
