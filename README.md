# Hospital Information System (HIS) — Database

A centralized relational database for hospital operations, covering clinical workflows, billing and revenue cycle, human resources, payroll, and security. Built on **MySQL 8.0** with full referential integrity, role-based access control tables, and audit logging of key events across 120 tables.

---

## Table of Contents

- [Overview](#overview)
- [Schema Structure](#schema-structure)
- [Domain Breakdown](#domain-breakdown)
- [Health System Expansion](#health-system-expansion)
- [Getting Started](#getting-started)
- [Automation & Triggers](#automation--triggers)
- [Views & Stored Procedures](#views--stored-procedures)
- [Security Model](#security-model)
- [API Integration](#api-integration)
- [Project Files](#project-files)


---

## Overview

The HIS database is the single source of truth for all hospital operational data. It replaces disconnected spreadsheets, paper records, and siloed departmental systems with a unified relational data platform.

**Key capabilities:**

- Full patient lifecycle — registration, appointments, check-in, encounters, discharge
- Clinical documentation — diagnoses (ICD-10), procedures (CPT), notes, labs, medications, prescriptions, vitals, allergies
- Revenue cycle — charge capture, insurance claims, coordination of benefits, payment processing
- HR & workforce — employee records, license tracking, scheduling, attendance, timesheets
- Payroll — configurable allowances and deductions, itemized pay stubs, payroll run management
- Health system scale — several hospitals, medication safety, imaging, surgery, blood bank, supplies, genetics, and research
- Security — tables for role-based access control (RBAC), patient portal accounts, API keys, webhook subscriptions, sessions, and audit logs

---

## Schema Structure

| Stat | Value |
|---|---|
| Database Engine | MySQL 8.0 (InnoDB) |
| Total Tables | 120 (66 original, 54 added by the expansion) |
| Functional Domains | 6 original, 11 added |
| Foreign Key Relationships | 236 |
| Views | 28 |
| Stored Procedures | 22 |
| Functions | 9 |
| Triggers | 176 |
| Schema Version | 5.0 |

---

## Domain Breakdown

###  Clinical (33 tables)

The largest domain. All clinical data is anchored to an `ENCOUNTERS` record, which links a patient to a provider, department, and room.

| Table | Purpose |
|---|---|
| `PATIENTS` | Core demographics and MRN |
| `PATIENT_ADDRESSES` | Mailing and home addresses |
| `PATIENT_EMERGENCY_CONTACTS` | Emergency contact info |
| `PATIENT_ACCOUNTS` | Patient portal credentials |
| `PATIENT_SESSIONS` | Patient portal sessions |
| `PATIENT_CONSENTS` | HIPAA and procedural consents |
| `PATIENT_ALLERGIES` | Patient-allergy links with reaction and severity |
| `APPOINTMENTS` | Scheduled visits with cancellation tracking |
| `CHECK_INS` | Kiosk / Mobile / Front Desk check-in with triage |
| `ENCOUNTERS` | Active clinical visits — the central anchor |
| `ENCOUNTER_EVENTS` | Timestamped lifecycle events per encounter |
| `DIAGNOSES` | ICD-10 coded diagnoses |
| `ICD10_CODES` | ICD-10 reference catalog (FK integrity) |
| `PROCEDURES` | CPT coded procedures |
| `NOTE_TYPES` | Lookup table for clinical note classification |
| `CLINICAL_NOTES` | Provider-authored clinical documentation |
| `CLINICAL_NOTE_AMENDMENTS` | Amendment history for signed notes |
| `DISCHARGE_NOTES` | Structured discharge instructions (1-to-1 per encounter) |
| `DISCHARGE_NOTE_MEDICATIONS` | Medications listed on a discharge note |
| `VITAL_SIGNS` | Temperature, BP, O2, weight, height, BMI |
| `ALLERGIES` | Allergen catalog |
| `ALLERGEN_CODES` | Standardised allergen reference with code systems |
| `MEDICATIONS` | Medication catalog (name, strength, form) |
| `MEDICATION_ORDERS` | Inpatient medication orders |
| `PRESCRIPTIONS` | Outpatient prescriptions with refills |
| `LAB_TESTS` | Lab test catalog with reference ranges |
| `LAB_ORDERS` | Lab orders per encounter |
| `LAB_ORDER_ITEMS` | Junction: individual tests within a lab order |
| `LAB_RESULTS` | Results with values and Normal/High/Low flags |
| `PROVIDERS` | Clinicians linked to employee records |
| `ROOMS` | Room inventory (Exam/ICU/OR/Inpatient/Support/Office/ER) |
| `BEDS` | Individual bed tracking within rooms |
| `REFERRALS` | Inbound and outbound referrals |

###  Billing (6 tables)

Tracks the full financial lifecycle from charge capture through payment.

| Table | Purpose |
|---|---|
| `INSURANCE_PLANS` | Payer and plan information |
| `PATIENT_INSURANCE` | Patient-to-plan junction with primary/secondary designation |
| `CHARGES` | Encounter-level charges (Procedure/Lab/Medication/Room) |
| `CLAIMS` | Insurance claims with status tracking |
| `CLAIM_INSURANCES` | Coordination of benefits — COB junction |
| `PAYMENTS` | Payments from patients and payers, with reversal support |

###  HR (8 tables)

Employee records, credentialing, department structure, shift management, and attendance.

| Table | Purpose |
|---|---|
| `EMPLOYEES` | Full employee records with pay configuration |
| `EMPLOYEE_ADDRESSES` | Employee mailing and home addresses |
| `EMPLOYEE_LICENSES` | Professional licenses (type, number, expiration) |
| `DEPARTMENTS` | Department directory |
| `POSITIONS` | Job position catalog |
| `SHIFTS` | Shift templates (Day/Night/Weekend) |
| `STAFF_SCHEDULE` | Employee-to-shift assignments by date |
| `ATTENDANCE` | Clock-in/out event log |

###  Payroll (8 tables)

Configurable allowances and deductions with transparent, itemized pay stubs.

| Table | Purpose |
|---|---|
| `PAYROLL` | Payroll run headers (Draft/Processed/Paid/Void/Cancelled) |
| `PAYROLL_ITEMS` | Per-employee payroll calculations |
| `PAYROLL_ITEM_ALLOWANCES` | Itemized allowances per payroll item |
| `PAYROLL_ITEM_DEDUCTIONS` | Itemized deductions per payroll item |
| `ALLOWANCES` | System-level allowance type definitions |
| `DEDUCTIONS` | System-level deduction type definitions |
| `EMPLOYEE_ALLOWANCES` | Per-employee allowance config (fixed or %) |
| `EMPLOYEE_DEDUCTIONS` | Per-employee deduction config (fixed or %) |

###  Workforce (1 table)

| Table | Purpose |
|---|---|
| `TIMESHEETS` | Processed work hours with overtime, linked to schedules and approvals |

###  Auth (10 tables)

Full security stack — staff auth, RBAC, patient portal, API keys, webhooks, sessions, and audit.

| Table | Purpose |
|---|---|
| `USERS` | Staff user accounts linked to employee records |
| `ROLES` | Role definitions (35 in the sample data, such as Physician, Pharmacist, HR Manager, and Auditor) |
| `USER_ROLES` | Junction: users to roles |
| `PERMISSIONS` | Granular permission definitions (e.g. `edit_encounters`) |
| `ROLE_PERMISSIONS` | Junction: roles to permissions |
| `USER_SESSIONS` | Staff session tokens with IP, device, and expiry |
| `AUDIT_LOGS` | Log of changes to 22 core tables (see [Automation & Triggers](#automation--triggers)) |
| `API_KEYS` | External system API keys (hashed, rate-limited, expiring) |
| `API_KEY_ROLES` | Junction: multi-role assignments per API key |
| `WEBHOOK_SUBSCRIPTION` | Outbound event subscriptions for external systems |

---

## Health System Expansion

`his_expansion.sql` adds what a large health system needs beyond one hospital. See the [diagrams](his_erd_expansion.md) for every column.

> The drug, allergy, genetic, and blood rules are a small teaching set. They are not complete and must not be used to treat real patients.

| Area | Tables added |
|---|---|
| Hospitals and beds | `FACILITIES`, `EMPLOYEE_FACILITIES`, `PATIENT_IDENTIFIERS`, `BED_ASSIGNMENTS` |
| Medication safety | `DRUG_INTERACTIONS`, `ALLERGY_MEDICATION_RULES`, `PATIENT_HOME_MEDICATIONS`, `MEDICATION_ADMINISTRATIONS`, `MEDICATION_DISPENSES`, `CLINICAL_ALERTS` |
| Long-term health record | `PATIENT_PROBLEMS`, `VACCINES`, `PATIENT_IMMUNIZATIONS`, `PATIENT_FAMILY_HISTORY`, `PATIENT_SOCIAL_HISTORY`, `PATIENT_ASSESSMENTS`, `PATIENT_GOALS`, `PATIENT_CARE_TEAM`, `PATIENT_DEVICES` |
| Imaging and pathology | `IMAGING_PROCEDURES`, `IMAGING_ORDERS`, `IMAGING_STUDIES`, `IMAGING_REPORTS`, `SPECIMENS`, `PATHOLOGY_REPORTS` |
| Surgery | `SURGICAL_CASES`, `SURGICAL_CASE_TEAM`, `SURGICAL_CHECKLISTS`, `ANESTHESIA_RECORDS` |
| Billing | `FEE_SCHEDULES`, `FEE_SCHEDULE_ITEMS`, `PRIOR_AUTHORIZATIONS`, `CLAIM_LINES`, `CLAIM_APPEALS` |
| Supplies | `SUPPLIERS`, `INVENTORY_ITEMS`, `INVENTORY_STOCK`, `INVENTORY_TRANSACTIONS`, `PURCHASE_ORDERS`, `PURCHASE_ORDER_ITEMS` |
| Blood bank | `PATIENT_BLOOD_TYPES`, `BLOOD_UNITS`, `TRANSFUSIONS` |
| Genetics | `GENETIC_TEST_ORDERS`, `PATIENT_GENETIC_RESULTS`, `DRUG_GENE_RULES` |
| Research | `RESEARCH_STUDIES`, `STUDY_ENROLLMENTS`, `STUDY_VISITS` |
| Access, privacy and quality | `APPOINTMENT_WAITLIST`, `TELEHEALTH_SESSIONS`, `PATIENT_MESSAGES`, `SAFETY_EVENTS`, `CHART_ACCESS_LOGS` |

It also adds a hospital to each department and room, LOINC codes to common lab tests, and RxNorm codes to most medications.

### Rules the database enforces

- **Medication alerts:** a new order or prescription is checked against the patient's allergies, other drugs, and genetic results. A new or changed allergy, home medication, or genetic result rechecks current drugs. A contrast allergy also rechecks scans that are waiting.
- **Blocked until reviewed:** a dose, dispense, or contrast scan is refused while a Major or Contraindicated alert is open. A provider can override it with a reason.
- **Second check:** high-risk drugs and all transfusions need two different people.
- **Beds:** one patient per bed, and closing a visit frees the bed.
- **Surgery:** no double-booked room or surgeon, and no start without a recorded time-out.
- **Blood:** the unit must be unexpired and match the patient's blood type.
- **Supplies:** stock cannot go below zero, and expired lots cannot be used.
- **Research:** a study needs current ethics approval, space, and the patient's research consent.
- **Audit:** changes to 21 of the new tables are recorded in `AUDIT_LOGS`.

Rows in the new tables block deletion of the patient or visit they belong to. Set `deleted_at` instead.

### Views, procedures and functions

| Name | Description |
|---|---|
| `v_hospital_dashboard` | Beds, visits, surgeries, low stock, and safety events for each hospital |
| `v_patient_chart_summary` | Allergies, problems, medications, devices, and alerts for each patient |
| `v_open_alerts` | Safety alerts waiting for review |
| `v_bed_board`, `v_patients_awaiting_bed` | Who is in each bed, and who needs one |
| `v_medication_administration_record` | Every dose given, held, or refused |
| `v_patient_active_medications` | Hospital orders, prescriptions, and home medicines together |
| `v_imaging_worklist`, `v_surgery_schedule` | Scans and surgeries |
| `v_claim_line_detail`, `v_missing_authorizations` | Itemized claims, and charges that need insurer approval |
| `v_low_stock`, `v_study_recruitment` | Items to reorder, and study progress |
| `v_encounter_facility` | The hospital each visit belongs to |
| `v_fhir_patient`, `v_fhir_lab_observation` | Records as FHIR R4 JSON, the format hospitals use to share data |
| `sp_assign_bed(encounter_id, bed_id, reason)` | Places or moves a patient |
| `sp_override_alert(alert_id, provider_id, reason)` | Records why a provider went ahead |
| `sp_receive_purchase_item(po_item_id, quantity, lot, expires, employee_id)` | Receives goods into stock |
| `sp_find_compatible_blood(patient_id, component)` | Lists matching blood units |
| `sp_build_claim_lines(claim_id)` | Itemizes a claim that has no lines yet |
| `sp_recheck_all_medications()` | Checks every patient's drugs and waiting scans again |
| `fn_contract_price(insurance_id, code, date)` | The price agreed with an insurer |
| `fn_blood_compatible(component, donor_abo, donor_rh, patient_abo, patient_rh)` | Whether a blood unit matches a patient |

The other new procedures, `sp_check_dose`, `sp_check_imaging_safety`, `sp_check_medication_safety`, `sp_check_surgical_case`, `sp_recheck_patient_medications`, and `sp_require_no_blocking_alerts`, are used by the triggers.

### Tests

`tests/run_tests.sh` installs everything on a test server and checks the rules above. GitHub runs it on every pull request and every change to `main`. It refuses to run if the database already exists.

```bash
MYSQL="mysql -h 127.0.0.1 -u root" MYSQL_PWD=your_test_password tests/run_tests.sh
```

---

## Getting Started

### Prerequisites

- MySQL 8.0, version 8.0.16 or later. The tests run on MySQL 8.0; other major versions are untested
- MySQL Workbench or any MySQL client
- The `root` account, or another administrator account that also has the `SET_USER_ID` privilege, because the dump creates its views, triggers, and routines as `root@localhost`

### Installation

From the folder that contains `dump.sql`, run these in order. On Windows, use Command Prompt, because PowerShell does not support `<`:

```bash
mysql -u root -p < dump.sql
mysql -u root -p < his_features.sql
mysql -u root -p < his_sample_data_corrections.sql
mysql -u root -p < his_expansion.sql
mysql -u root -p < his_expansion_sample_data.sql   # optional, run once
```

The dump creates the `hospital_information_system` database itself, then loads the tables, sample data, and the original views, triggers, functions, and procedures. `his_features.sql` adds room status updates, audit logging, and the views and procedures whose names start with `v_` and `sp_`. It can be run again safely. `his_sample_data_corrections.sql` fixes mistakes in the dump's sample data: wrong department names, drugs that did not match their doses, and drugs that conflicted with a patient's allergy. `his_expansion.sql` adds the [health system expansion](#health-system-expansion) and both can also be run again safely.

> **Warning:** the dump drops and recreates its tables. If you already have a `hospital_information_system` database, back it up first. To start over after installing the expansion, drop the whole database before loading the dump again.

### Verify

```sql
USE hospital_information_system;
SELECT COUNT(*) FROM information_schema.TABLES
WHERE TABLE_SCHEMA = 'hospital_information_system'
  AND TABLE_TYPE = 'BASE TABLE';
-- Expected: 120 (66 before his_expansion.sql)
```

---

## Automation & Triggers

The database has 176 triggers. Most of them write the audit log. This table lists the original ones; the expansion's safety rules are listed [above](#rules-the-database-enforces).

| Trigger | Fires on | What it does |
|---|---|---|
| `procedure_charge_trigger` | Insert on `PROCEDURES` | Adds a 200.00 procedure charge with the CPT code |
| `lab_result_charge_trigger` | Insert on `LAB_RESULTS` | Adds a 75.00 lab charge |
| `medication_order_charge_trigger` | Insert on `MEDICATION_ORDERS` | Adds a 50.00 medication charge |
| `inpatient_room_charge_trigger` | Insert on `ENCOUNTERS` | Adds a 500.00 room charge for inpatient encounters |
| `encounter_close_discharge_trigger` | Update on `ENCOUNTERS` | Fills in the discharge time when an encounter is closed |
| `encounter_room_insert_trigger`, `encounter_room_update_trigger`, `encounter_room_delete_trigger` | Changes to `ENCOUNTERS` | Marks a room Occupied while an open encounter uses it, otherwise Available. Rooms under Maintenance are left alone |
| `audit_<table>_insert`, `_update`, `_delete` | Changes to 22 core tables | Records the change in `AUDIT_LOGS` with before and after values |
| `audit_logs_no_update`, `audit_logs_no_delete` | Changes to `AUDIT_LOGS` | Refuses edits and deletes |

**Audited tables:** patients, patient accounts, allergies and insurance, appointments, encounters, diagnoses, procedures, clinical notes, prescriptions, medication orders, lab orders and results, charges, claims, payments, payroll and payroll items, employees, users, user roles, and role permissions.

To record who made a change, set the staff user in the same connection first:

```sql
SET @app_user_id = 1;  -- a users.user_id
```

**Limits:** password hashes are never copied into the log. MySQL does not run triggers for rows removed by a foreign key cascade, so those are not logged. A database administrator can still remove the triggers or truncate the log.

---

## Views & Stored Procedures

These come with the original database and `his_features.sql`. The expansion's are listed [above](#views-procedures-and-functions).

### Views

| View | Description |
|---|---|
| `appointment_checkin_view` | Appointments with their check-ins |
| `claim_payment_summary_view` | Claims with payment totals |
| `encounter_provider_view` | Encounters with patient and provider details |
| `lab_results_report_view` | Lab results with test details |
| `open_encounters_view` | Encounters that are still open |
| `patient_insurance_view` | Patients with their insurance plans |
| `payroll_summary` | Payroll items with employee names |
| `v_encounter_summary` | Encounters with patient, provider, department and room, plus diagnosis and procedure counts |
| `v_claim_status` | Claims with insurance plan, completed payments and balance |
| `v_payroll_detail` | Payroll items with itemized allowances and deductions |
| `v_provider_schedule` | Providers with their shifts |
| `v_lab_results_with_flags` | Lab results, marking those out of range |

### Stored Procedures

These procedures take a patient ID, for example `CALL patient_visit_report(1);`:

| Procedure | Description |
|---|---|
| `patient_visit_report` | A patient's visits |
| `patient_appointment_history` | A patient's appointments |
| `patient_clinical_notes_history` | A patient's clinical notes |
| `patient_lab_history` | A patient's lab history |
| `claim_summary_report` | A patient's claims |

These procedures change data:

| Procedure | Description |
|---|---|
| `sp_create_encounter_from_checkin(checkin_id, encounter_type, room_id)` | Opens an encounter from a check-in |
| `sp_close_encounter(encounter_id, discharge_disposition)` | Closes an encounter, records the discharge time and frees the room |
| `sp_submit_claim(encounter_id, insurance_id)` | Totals the encounter's charges into a new claim. Pass `NULL` to use the patient's primary or only plan |
| `sp_generate_payroll(ref_no, date_from, date_to, pay_type)` | Creates a Draft payroll run for all active employees |

`sp_refresh_room_status(room_id)` is used by the room triggers.

In `sp_generate_payroll`, `base_salary` is treated as the pay for one period, hourly pay comes from approved timesheets with overtime at 1.5 times the rate, and percentages apply to base pay.

### Functions

| Function | Returns |
|---|---|
| `fn_patient_full_name(patient_id)` | Patient's full name |
| `fn_patient_age(date_of_birth)` | Age in years |
| `fn_employee_full_name(employee_id)` | Employee's full name |
| `fn_open_encounter_count_by_patient(patient_id)` | Number of open encounters |
| `fn_total_encounter_charges(encounter_id)` | Total charges for an encounter |
| `fn_total_patient_payments(patient_id)` | Total payments recorded for a patient |
| `fn_claim_balance(claim_id)` | Claim total minus payments recorded |

---

## Security Model

This repository contains the database only. The tables below store the security data; an application built on top must enforce the login, permission, session, and webhook rules described here.

### Staff Authentication

Each staff account in `USERS` belongs to one record in `EMPLOYEES`. The sample passwords are bcrypt hashes. `USER_SESSIONS` holds each session's IP address, device, and expiry time. The planned design uses JWTs that expire after 15 minutes, with refresh token rotation.

### RBAC Chain

```
USERS → USER_ROLES → ROLES → ROLE_PERMISSIONS → PERMISSIONS
```

Permissions are granular strings like `view_patients`, `edit_encounters`, `process_payroll`. The application should resolve a user's full permission set through this chain on every request and return `403` if it is insufficient.

### Patient Portal

Patients authenticate through a separate `PATIENT_ACCOUNTS` / `PATIENT_SESSIONS` system. The application must make sure that a patient can only read their own records.

### API Keys

External systems (lab interfaces, insurance clearinghouses, pharmacy systems) will authenticate with an `X-API-Key` header, checked against the `API_KEYS` table. It stores a hash of each key, its rate limit, and its expiry date. `API_KEY_ROLES` gives a key its roles.

### Webhook Events

`WEBHOOK_SUBSCRIPTION` stores which events an external system wants to hear about. The planned API will send signed `POST` requests with HMAC-verified payloads. Planned events include:

```
encounter.created        encounter.closed
lab_result.created
claim.submitted          claim.status_changed
payment.received
appointment.scheduled    appointment.cancelled
checkin.completed
employee.created         payroll.posted
```

---

## API Integration

This is the planned API design. The API is not part of this repository. It will be a RESTful API over HTTPS with JSON payloads.

- **Rate limits:** 1,000 req/min for staff · configurable per API key · 100 req/min for patient portal
- **Pagination:** all list endpoints support `?page`, `?per_page`, `?sort`, `?order`
- **Audit:** all write operations (`POST`, `PUT`, `PATCH`, `DELETE`) will be logged by middleware, in addition to the database's own audit triggers

API endpoint groups: Authentication, Patient Management, Patient Portal, Check-In, Appointments, Encounters, Clinical Documentation, Medication Orders, Lab Orders & Results, Billing & Claims, HR & Scheduling, Payroll.


---

## Project Files

| File | Description |
|---|---|
| `dump.sql` | MySQL dump of the original database (66 tables and sample data) |
| `his_features.sql` | Room status, audit logging, and the `v_` views and `sp_` procedures. Run after `dump.sql` |
| `his_sample_data_corrections.sql` | Fixes mistakes in the sample data. Run after `his_features.sql` |
| `his_expansion.sql` | The health system expansion. Run after `his_sample_data_corrections.sql` |
| `his_expansion_sample_data.sql` | Made-up sample data for the expansion. Optional |
| `his_erd.md` | Diagram of the 66 original tables and their 110 relationships |
| `his_erd_expansion.md` | Diagrams of the 54 added tables, by area |
| `web/` | The web app: patient portal and staff screens. See [web/README.md](web/README.md) |
| `tests/run_tests.sh` | Installs everything on a test server and checks the rules |
| `.github/workflows/test.yml` | Runs the tests on GitHub |
| `business_requirements_v5.docx` | Business & Technical Requirements Document v5.0, including what the database leaves to the application |

---
