# RepairTrace

A device repair and warranty management application with traceable decisions. Built with **Oracle PL/SQL**, **FastAPI**, and a local **HTML, CSS, and JavaScript** interface.

RepairTrace follows a repair from customer check-in through cost estimation and inspection. Each warranty decision keeps its own evidence and cost snapshot, so later corrections or catalog price changes do not overwrite earlier results.

## Features

- **Home:** repair stage counts and a compact recent repairs list.
- **New repair:** register customers and devices, or reuse returning customers and their registered devices.
- **Manage repairs:** prepare estimates with multiple parts and labor, record inspections, and append corrections.
- **Parts catalog:** search a scrollable parts list, update prices, and review before/after changes with staff attribution and timestamps.
- **Customer records:** browse devices and repair visits, then explore why a decision was made, where its evidence came from, and how the cost was calculated.
- **Dark interface:** charcoal backgrounds, blue repair cards, readable status colors, and consistent hover and focus states.

## How it works

```text
Customer check-in → Awaiting estimate → Awaiting inspection → Warranty evaluated
```

The supervisor saves the parts and labor estimate. The inspector records accidental damage and findings. Oracle applies the warranty rule and calculates the customer charge. A correction creates another decision revision while preserving the previous one.

| Provenance view | What it explains |
| --- | --- |
| Why | The selected decision, warranty rule, justification, and inspection findings. |
| Where | The linked customer, device, repair, inspection, and decision-time inputs. |
| How | Saved quantities and prices, labor, warranty coverage, customer charge, and recorded changes. |

## Architecture

```text
Browser → Frontend server (8501) → FastAPI backend (8000) → Oracle Database
```

The frontend serves local assets and forwards allowed API requests. The backend validates requests and uses restricted Oracle accounts. Business rules and warranty evaluation run in PL/SQL. Successful writes commit together; failed operations roll back.

| Role | Responsibilities |
| --- | --- |
| Front Desk | Customer and device lookup, registration, and check-in. |
| Supervisor | Repair estimates and catalog prices. |
| Inspector | Inspections and decision corrections. |
| Manager | All application operations and provenance records. |

The staff selector demonstrates permissions and attribution; it is not a login system. Restricted database accounts enforce access to the corresponding role packages.

## Project structure

```text
RepairTrace/
├── backend/                   # Python API and Oracle access
│   ├── main.py                # Backend server entry point
│   ├── api/routes.py          # HTTP endpoints
│   ├── core/                  # Settings and shared error handling
│   ├── database/
│   │   ├── connection.py      # Owner connection for manual diagnostics
│   │   ├── runtime.py         # Restricted role connections used by the app
│   │   ├── repository.py      # Allowed Oracle package calls and result parsing
│   │   ├── service.py         # Transactions and application operations
│   │   ├── check_connection.py # Read-only owner connection/package check
│   │   └── check_role_access.py # Read-only check of all runtime accounts
│   └── schemas/models.py      # Request and response validation
├── frontend/
│   ├── app.py                 # Frontend server and API proxy
│   ├── source/
│   │   ├── page_template.html # Interface layout, styles, and screen renderer
│   │   └── api_adapter.js     # Connects the interface to the live backend
│   └── assets/                # Generated browser files, logo, and local icons
├── sql/                       # Numbered Oracle setup, demo, and verification scripts
├── scripts/build_frontend.py  # Rebuilds frontend assets from source
├── tests/                     # Isolated Python and JavaScript regression checks
├── .vscode/                   # Python editor and test settings
├── .env.example               # Configuration template without passwords
├── pyproject.toml             # Dependencies and tool settings
├── uv.lock                    # Locked dependency versions
└── README.md                  # This guide
```

The local `.env` contains private settings and `.venv` contains the Python environment. Both are excluded from Git. Files named `__init__.py` mark Python packages. Cache folders can be recreated by Python and development tools.

## Requirements

- Python **3.12 or newer** and [uv](https://docs.astral.sh/uv/).
- Oracle Database **19c or newer**, with the RepairTrace schema and runtime accounts installed. The local configuration uses `localhost:1521/XEPDB1`.
- SQL*Plus for database setup and manual SQL demonstrations.
- Node.js only for the JavaScript regression check; the application has no Node build step.

## Configuration

Open the **RepairTrace folder itself** in VS Code, then open its terminal.

```powershell
uv sync --locked
```

For a new checkout, copy the configuration template once:

```powershell
Copy-Item .env.example .env
```

If `.env` already exists, keep it. Fill in the Oracle DSN and passwords for `RT_DIRECTORY`, `RT_FRONT_DESK`, `RT_SUPERVISOR`, `RT_INSPECTOR`, and `RT_MANAGER`. The application uses these restricted accounts. Optional `ORACLE_USER` and `ORACLE_PASSWORD` are used only by the manual owner connection check.

Keep `.env` private. Do not include passwords in Git or terminal commands.

### Database scripts

An already installed database does **not** need to be reinstalled to run the app. Installation and demo scripts can create objects or change data; verification below uses read-only checks.

| Scripts | Purpose |
| --- | --- |
| `00_check_environment.sql` | Inspect the Oracle environment. |
| `install.sql` | Install the original core and sample data into an empty dedicated project schema. Runs scripts 01–04. |
| `01_create_tables.sql`–`03_repair_procedures.sql` | Core tables, audit triggers, and repair procedures. |
| `04_sample_data.sql`, `05_demo_workflow.sql` | Original sample data and demonstration workflow. |
| `06_provenance_queries.sql` | SQL examples for exploring provenance. |
| `07_validate_database.sql`–`09_inspect_schema.sql` | Validation, edge cases, and schema inspection. |
| `10_repair_workflows.sql` | Workflow extension; includes `10_workflow_audit_triggers.sql` automatically. |
| `11_staff_role_apis.sql` | Restricted role API packages. |
| `12_create_runtime_accounts.sql` | Runtime accounts and package grants; follow its administrative connection instructions. |
| `13_verify_workflows.sql` | Verify workflow database objects. |
| `14_demo_permissions.sql` | Demonstrate role permissions. |
| `15_update_manager_access.sql` | Update installed role packages to support Manager operations. |

For a fresh database, inspect each script's prerequisites and connection instructions. Install the core, then scripts 10, 11, 12, and 15 in that order. Script 12 requires an administrative connection; other installation scripts use the project owner. Run script 13 to check the installed workflow objects. Do not rerun installation against existing data.

## Run from VS Code

Use two terminals opened in the project root.

**Terminal 1 — backend**

```powershell
uv run uvicorn backend.main:app --host 127.0.0.1 --port 8000
```

**Terminal 2 — frontend**

```powershell
uv run python -m frontend.app
```

Open **[RepairTrace](http://127.0.0.1:8501)**. The backend also provides **[API documentation](http://127.0.0.1:8000/docs)**.

Press `Ctrl+C` in each terminal to stop the servers. If Windows reports error **10048**, an existing process is already using that port. Stop the earlier server terminal before starting another instance. After frontend changes, refresh the browser with `Ctrl+F5`.

## Edit the interface

Edit `frontend/source/page_template.html` for the interface and `frontend/source/api_adapter.js` for live API integration. Rebuild the browser assets afterward:

```powershell
uv run python scripts/build_frontend.py
```

The builder strips preview sample data and replaces simulated operations with live API calls. The running app reads Oracle data; preview records are not automatically inserted into the database. Keep the generated `frontend/assets` files in the project so it can run without a separate build step.

## Verification

Check the installed runtime connections and permissions without changing business records:

```powershell
uv run python -m backend.database.check_role_access
```

Run the isolated regression checks:

```powershell
uv run pytest -q
uv run ruff check backend frontend tests scripts
uv run ruff format --check backend frontend tests scripts
uv lock --check
uv pip check
```

The test suite blocks live Oracle and unmocked HTTP connections. It checks transactions, validation, permissions, API/proxy behavior, frontend interactions, and SQL contracts. These checks complement the live connection check; they do not compile Oracle packages or replace manually exercising the application against your database.

Money is displayed in **BDT**. Backend amounts use `Decimal` and API values use decimal strings. Historical decisions retain their saved cost inputs even when catalog prices change.

Latest verification (8 December 2026): **110 tests passed**, Ruff checks passed, dependency checks passed, all five Oracle runtime profiles responded, and both local servers and the frontend API proxy returned successful responses. Live verification used read-only operations and did not change business records.
