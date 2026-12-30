# Original diagram

The 66 original tables and the 110 relationships between them, with every column. Six columns that `his_expansion.sql` adds to these tables are labelled. The other 54 tables are in the [expansion diagrams](his_erd_expansion.md).

```mermaid
erDiagram
  allergen_codes {
    int allergen_code_id PK
    string allergen_name UK
    string code_system
    string external_code
    string allergy_type
  }
  allergies {
    int allergy_id PK
    int allergen_code_id FK
    string allergen_name UK
    string allergy_type
  }
  allowances {
    int allowance_id PK
    string allowance_name UK
    string allowance_description
  }
  api_key_roles {
    int api_key_id PK, FK
    int role_id PK, FK
  }
  api_keys {
    int api_key_id PK
    string key_hash
    string client_name
    int user_id FK
    int role_id FK
    boolean is_active
    int rate_limit_per_min
    datetime expires_at
    datetime created_at
    datetime last_used_at
  }
  appointments {
    int appointment_id PK
    int patient_id FK
    int provider_id FK
    int department_id FK
    int cancelled_by_user_id FK
    datetime appt_datetime
    int duration_minutes
    string status
    string cancel_reason
    datetime cancelled_at
  }
  attendance {
    int attendance_id PK
    int employee_id FK
    string log_type
    datetime datetime_log
    datetime created_at
  }
  audit_logs {
    int audit_id PK
    datetime event_time
    int actor_user_id FK
    string action_type
    string entity_name
    int entity_pk
    string changed_columns
    string old_values_json
    string new_values_json
    string status
    string ip_address
  }
  beds {
    int bed_id PK
    int room_id FK
    string bed_label
    string status
    datetime deleted_at
  }
  charges {
    int charge_id PK
    int encounter_id FK
    string charge_type
    string code
    string description
    decimal amount
    datetime charge_datetime
    int procedure_id FK
    int lab_order_id FK
    int med_order_id FK
    int source_room_id FK
  }
  check_ins {
    int checkin_id PK
    int patient_id FK
    int appointment_id FK
    datetime checkin_time
    string method
    string status
    string triage_level
    string symptoms
    string ai_notes
  }
  claim_insurances {
    int claim_id PK, FK
    int insurance_id PK, FK
    int sequence
    decimal billed_amount
    decimal allowed_amount
    decimal paid_amount
    decimal adjustment_amount
    string status
  }
  claims {
    int claim_id PK
    int encounter_id FK
    int insurance_id FK
    string claim_status
    string denial_code
    string denial_reason
    decimal total_amount
    datetime submitted_datetime
    datetime reviewed_at
  }
  clinical_note_amendments {
    int amendment_id PK
    int note_id FK
    int amended_by_provider_id FK
    datetime amended_at
    string reason
    string previous_text
    string new_text
  }
  clinical_notes {
    int note_id PK
    int provider_id FK
    int encounter_id FK
    int note_type_id FK
    string note_title
    string note_text
    string note_status
    datetime created_at
    datetime signed_at
  }
  deductions {
    int deduction_id PK
    string deduction_name UK
    string deduction_description
  }
  departments {
    int department_id PK
    string department_name
    int facility_id FK "added by his_expansion.sql"
  }
  diagnoses {
    int diagnosis_id PK
    int encounter_id FK
    string icd10_code FK
    string description
    string diagnosis_type
    int diagnosed_by_provider_id FK
    datetime diagnosed_datetime
  }
  discharge_note_medications {
    int discharge_note_id PK, FK
    int prescription_id PK, FK
    string notes
  }
  discharge_notes {
    int discharge_note_id PK
    int encounter_id FK, UK
    int patient_id FK
    int provider_id FK
    string discharge_diagnosis
    string instructions
    string medications_on_discharge
    date follow_up_date
    string follow_up_location
    string return_precautions
    string discharge_status
    datetime created_at
    datetime signed_at
    datetime delivered_at
  }
  employee_addresses {
    int employee_address_id PK
    int employee_id FK
    string line1
    string line2
    string city
    string state
    string postal_code
    string country
    string address_type
    boolean is_primary
    datetime created_at
    datetime updated_at
    boolean is_active
  }
  employee_allowances {
    int employee_id PK, FK
    int allowance_id PK, FK
    string calc_type
    decimal amount
    date effective_date
    datetime created_at
  }
  employee_deductions {
    int employee_id PK, FK
    int deduction_id PK, FK
    string calc_type
    decimal amount
    date effective_date
    datetime created_at
  }
  employee_licenses {
    int license_id PK
    int employee_id FK
    string license_type
    string license_number
    string issuing_state
    date issue_date
    date expiration_date
    boolean is_primary
    datetime verified_at
    int verified_by_user_id FK
    string status
    datetime created_at
  }
  employees {
    int employee_id PK
    string employee_no UK
    string first_name
    string middle_name
    string last_name
    date hire_date
    string employment_type
    string pay_type
    decimal pay_rate
    decimal base_salary
    string license_type
    string license_number
    date license_expiration
    int department_id FK
    int position_id FK
    string status
    datetime created_at
    datetime updated_at
  }
  encounter_events {
    int event_id PK
    int encounter_id FK
    string event_type
    datetime event_time
    int performed_by_user_id FK
    string details
  }
  encounters {
    int encounter_id PK
    int patient_id FK
    int department_id FK
    int attending_provider_id FK
    int room_id FK
    int checkin_id FK
    string encounter_type
    datetime admit_datetime
    datetime discharge_datetime
    string discharge_disposition
    string status
    datetime deleted_at
  }
  icd10_codes {
    string icd10_code PK
    string description
    string category
  }
  insurance_plans {
    int insurance_id PK
    string payer_name
    string plan_name
  }
  lab_order_items {
    int lab_order_id PK, FK
    int lab_test_id PK, FK
  }
  lab_orders {
    int lab_order_id PK
    int encounter_id FK
    int ordered_by_provider_id FK
    datetime order_datetime
    string status
    datetime created_at
    datetime updated_at
  }
  lab_results {
    int lab_result_id PK
    int lab_order_id FK
    int lab_test_id FK
    string result_value
    datetime result_datetime
    string flag
  }
  lab_tests {
    int lab_test_id PK
    string test_name UK
    string unit
    string reference_range
    string loinc_code "added by his_expansion.sql"
  }
  medication_orders {
    int med_order_id PK
    int encounter_id FK
    int ordered_by_provider_id FK
    int medication_id FK
    string dose
    string route
    string frequency
    datetime start_datetime
    datetime end_datetime
    string status
  }
  medications {
    int medication_id PK
    string med_name
    string strength
    string form
    string rxnorm_code "added by his_expansion.sql"
    boolean is_controlled "added by his_expansion.sql"
    boolean requires_witness "added by his_expansion.sql"
  }
  note_types {
    int note_type_id PK
    string note_type_name UK
  }
  patient_accounts {
    int patient_account_id PK
    int patient_id FK, UK
    string username UK
    string password_hash
    string account_status
    string email UK
    datetime created_at
  }
  patient_addresses {
    int patient_address_id PK
    int patient_id FK
    string line1
    string line2
    string city
    string state
    string postal_code
    string country
    string address_type
    boolean is_primary
    datetime created_at
    datetime updated_at
    boolean is_active
  }
  patient_allergies {
    int patient_allergy_id PK
    int patient_id FK
    int allergy_id FK
    int recorded_by_provider_id FK
    string reaction
    string severity
    date noted_date
    string status
  }
  patient_consents {
    int consent_id PK
    int patient_id FK
    int encounter_id FK
    string consent_type
    string consented_by
    string relationship
    datetime consented_at
    int witnessed_by_user_id FK
    boolean is_withdrawn
    datetime withdrawn_at
    string notes
  }
  patient_emergency_contacts {
    int contact_id PK
    int patient_id FK
    string contact_name
    string relationship_to_patient
    string phone
    string alternate_phone
    boolean is_primary
  }
  patient_insurance {
    int patient_insurance_id PK
    int patient_id FK
    int insurance_id FK
    string policy_number
    string group_number
    date effective_date
    date expiration_date
    boolean is_primary
    datetime deleted_at
  }
  patient_sessions {
    int session_id PK
    int patient_account_id FK
    datetime created_at
    datetime expires_at
  }
  patients {
    int patient_id PK
    string mrn UK
    string first_name
    string preferred_name
    string middle_name
    string last_name
    date dob
    string sex
    string gender_identity
    string pronouns
    string race
    string ethnicity
    string preferred_language
    string phone
    datetime created_at
    datetime updated_at
    datetime deleted_at
  }
  payments {
    int payment_id PK
    int claim_id FK
    int patient_id FK
    string payment_method
    decimal amount
    string payment_status
    int reversal_payment_id FK
    string payment_source
    string transaction_reference UK
    string notes
    datetime payment_datetime
  }
  payroll {
    int payroll_id PK
    string ref_no UK
    date date_from
    date date_to
    string pay_type
    string status
    datetime created_at
    datetime updated_at
  }
  payroll_item_allowances {
    int payroll_id PK, FK
    int employee_id PK, FK
    int allowance_id PK, FK
    decimal amount
  }
  payroll_item_deductions {
    int payroll_id PK, FK
    int employee_id PK, FK
    int deduction_id PK, FK
    decimal amount
  }
  payroll_items {
    int payroll_id PK, FK
    int employee_id PK, FK
    int present_days
    int absent_days
    int late_minutes
    decimal base_salary
    decimal allowances_total
    decimal deductions_total
    decimal net_pay
    datetime created_at
  }
  permissions {
    int permission_id PK
    string permission_name UK
  }
  positions {
    int position_id PK
    string position_name UK
    string position_description
  }
  prescriptions {
    int prescription_id PK
    int encounter_id FK
    int patient_id FK
    int provider_id FK
    int medication_id FK
    string dose
    string route
    string frequency
    string quantity
    int refills
    datetime prescribed_date
    date start_date
    date end_date
    string instructions
    string status
  }
  procedures {
    int procedure_id PK
    int encounter_id FK
    int performed_by_provider_id FK
    string cpt_code
    string description
    datetime procedure_datetime
  }
  providers {
    int provider_id PK
    int employee_id FK, UK
    string specialty
    string npi_number UK
    string dea_number
    date credentialed_until
    boolean is_active
    datetime deleted_at
  }
  referrals {
    int referral_id PK
    int encounter_id FK
    int referring_provider_id FK
    int referred_to_provider_id FK
    string referred_to_organization
    string referred_to_specialty
    string reason
    date referral_date
    string priority
    string status
    date completed_date
    string notes
    datetime deleted_at
  }
  role_permissions {
    int permission_id PK, FK
    int role_id PK, FK
  }
  roles {
    int role_id PK
    string role_name UK
  }
  rooms {
    int room_id PK
    int department_id FK
    string room_number
    string room_type
    string status
    int facility_id FK "added by his_expansion.sql"
  }
  shifts {
    int shift_id PK
    string shift_name
    time start_time
    time end_time
  }
  staff_schedule {
    int schedule_id PK
    int employee_id FK
    int department_id FK
    int shift_id FK
    date shift_date
    string status
    datetime created_at
    datetime updated_at
  }
  timesheets {
    int timesheet_id PK
    int employee_id FK
    int schedule_id FK
    date work_date
    datetime clock_in
    datetime clock_out
    int regular_minutes
    int overtime_minutes
    string approval_status
    int approved_by_employee_id FK
    int approved_by_user_id FK
    datetime approved_at
  }
  user_roles {
    int role_id PK, FK
    int user_id PK, FK
  }
  user_sessions {
    string session_id PK
    int user_id FK
    datetime created_at
    datetime expires_at
    string ip_address
    string device_info
    boolean is_active
  }
  users {
    int user_id PK
    int employee_id FK, UK
    int patient_id FK
    string username UK
    string password_hash
    string account_status
    datetime created_at
    string email UK
  }
  vital_signs {
    int vital_id PK
    int encounter_id FK
    int checkin_id FK
    int recorded_by_employee_id FK
    decimal temperature
    int heart_rate
    int respiratory_rate
    int systolic_bp
    int diastolic_bp
    decimal oxygen_saturation
    decimal weight_kg
    decimal height_cm
    decimal bmi
    datetime recorded_at
  }
  webhook_subscription {
    int webhook_id PK
    int api_key_id FK
    string event_type
    string target_url
    string secret_hash
    boolean is_active
    datetime created_at
    datetime last_triggered_at
    int last_status_code
    int failure_count
    boolean is_suspended
  }

  allergen_codes |o--o{ allergies : "allergen_code_id"
  api_keys ||--o{ api_key_roles : "api_key_id"
  roles ||--o{ api_key_roles : "role_id"
  users |o--o{ api_keys : "user_id"
  roles |o--o{ api_keys : "role_id"
  patients ||--o{ appointments : "patient_id"
  providers ||--o{ appointments : "provider_id"
  departments |o--o{ appointments : "department_id"
  users |o--o{ appointments : "cancelled_by_user_id"
  employees ||--o{ attendance : "employee_id"
  users |o--o{ audit_logs : "actor_user_id"
  rooms ||--o{ beds : "room_id"
  encounters ||--o{ charges : "encounter_id"
  lab_orders |o--o{ charges : "lab_order_id"
  medication_orders |o--o{ charges : "med_order_id"
  procedures |o--o{ charges : "procedure_id"
  rooms |o--o{ charges : "source_room_id"
  patients ||--o{ check_ins : "patient_id"
  appointments |o--o{ check_ins : "appointment_id"
  claims ||--o{ claim_insurances : "claim_id"
  insurance_plans ||--o{ claim_insurances : "insurance_id"
  encounters ||--o{ claims : "encounter_id"
  insurance_plans |o--o{ claims : "insurance_id"
  clinical_notes ||--o{ clinical_note_amendments : "note_id"
  providers ||--o{ clinical_note_amendments : "amended_by_provider_id"
  providers ||--o{ clinical_notes : "provider_id"
  encounters ||--o{ clinical_notes : "encounter_id"
  note_types ||--o{ clinical_notes : "note_type_id"
  encounters ||--o{ diagnoses : "encounter_id"
  icd10_codes |o--o{ diagnoses : "icd10_code"
  providers |o--o{ diagnoses : "diagnosed_by_provider_id"
  discharge_notes ||--o{ discharge_note_medications : "discharge_note_id"
  prescriptions ||--o{ discharge_note_medications : "prescription_id"
  encounters ||--o| discharge_notes : "encounter_id"
  patients ||--o{ discharge_notes : "patient_id"
  providers ||--o{ discharge_notes : "provider_id"
  employees ||--o{ employee_addresses : "employee_id"
  employees ||--o{ employee_allowances : "employee_id"
  allowances ||--o{ employee_allowances : "allowance_id"
  employees ||--o{ employee_deductions : "employee_id"
  deductions ||--o{ employee_deductions : "deduction_id"
  employees ||--o{ employee_licenses : "employee_id"
  users |o--o{ employee_licenses : "verified_by_user_id"
  departments |o--o{ employees : "department_id"
  positions |o--o{ employees : "position_id"
  encounters ||--o{ encounter_events : "encounter_id"
  users |o--o{ encounter_events : "performed_by_user_id"
  patients ||--o{ encounters : "patient_id"
  departments |o--o{ encounters : "department_id"
  providers |o--o{ encounters : "attending_provider_id"
  rooms |o--o{ encounters : "room_id"
  check_ins |o--o{ encounters : "checkin_id"
  lab_orders ||--o{ lab_order_items : "lab_order_id"
  lab_tests ||--o{ lab_order_items : "lab_test_id"
  encounters ||--o{ lab_orders : "encounter_id"
  providers ||--o{ lab_orders : "ordered_by_provider_id"
  encounters ||--o{ medication_orders : "encounter_id"
  providers |o--o{ medication_orders : "ordered_by_provider_id"
  medications ||--o{ medication_orders : "medication_id"
  patients ||--o| patient_accounts : "patient_id"
  patients ||--o{ patient_addresses : "patient_id"
  patients ||--o{ patient_allergies : "patient_id"
  allergies ||--o{ patient_allergies : "allergy_id"
  providers |o--o{ patient_allergies : "recorded_by_provider_id"
  encounters |o--o{ patient_consents : "encounter_id"
  patients ||--o{ patient_consents : "patient_id"
  users |o--o{ patient_consents : "witnessed_by_user_id"
  patients ||--o{ patient_emergency_contacts : "patient_id"
  patients ||--o{ patient_insurance : "patient_id"
  insurance_plans ||--o{ patient_insurance : "insurance_id"
  patient_accounts ||--o{ patient_sessions : "patient_account_id"
  payments |o--o{ payments : "reversal_payment_id"
  claims ||--o{ payments : "claim_id"
  patients ||--o{ payments : "patient_id"
  allowances ||--o{ payroll_item_allowances : "allowance_id"
  deductions ||--o{ payroll_item_deductions : "deduction_id"
  payroll ||--o{ payroll_items : "payroll_id"
  employees ||--o{ payroll_items : "employee_id"
  encounters ||--o{ prescriptions : "encounter_id"
  patients ||--o{ prescriptions : "patient_id"
  providers ||--o{ prescriptions : "provider_id"
  medications ||--o{ prescriptions : "medication_id"
  providers |o--o{ procedures : "performed_by_provider_id"
  encounters ||--o{ procedures : "encounter_id"
  employees ||--o| providers : "employee_id"
  encounters ||--o{ referrals : "encounter_id"
  providers |o--o{ referrals : "referred_to_provider_id"
  providers ||--o{ referrals : "referring_provider_id"
  permissions ||--o{ role_permissions : "permission_id"
  roles ||--o{ role_permissions : "role_id"
  departments |o--o{ rooms : "department_id"
  employees ||--o{ staff_schedule : "employee_id"
  departments ||--o{ staff_schedule : "department_id"
  shifts ||--o{ staff_schedule : "shift_id"
  users |o--o{ timesheets : "approved_by_user_id"
  employees ||--o{ timesheets : "employee_id"
  staff_schedule |o--o{ timesheets : "schedule_id"
  employees |o--o{ timesheets : "approved_by_employee_id"
  roles ||--o{ user_roles : "role_id"
  users ||--o{ user_roles : "user_id"
  users ||--o{ user_sessions : "user_id"
  patients |o--o{ users : "patient_id"
  employees |o--o| users : "employee_id"
  encounters |o--o{ vital_signs : "encounter_id"
  check_ins |o--o{ vital_signs : "checkin_id"
  employees |o--o{ vital_signs : "recorded_by_employee_id"
  api_keys ||--o{ webhook_subscription : "api_key_id"
  lab_order_items ||--o{ lab_results : "lab_order_id, lab_test_id"
  payroll_items ||--o{ payroll_item_allowances : "payroll_id, employee_id"
  payroll_items ||--o{ payroll_item_deductions : "payroll_id, employee_id"
```
