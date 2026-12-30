# Expansion diagrams

The 54 tables added by `his_expansion.sql`, grouped by area, with every column. Tables shown without columns are from the [original diagram](his_erd.md).

## Hospitals and beds

```mermaid
erDiagram
  facilities {
    int facility_id PK
    string facility_code UK
    string facility_name
    string facility_type
    int parent_facility_id FK
    string city
    string state
    string time_zone
    boolean is_active
  }
  employee_facilities {
    int employee_id PK, FK
    int facility_id PK, FK
    boolean is_primary
    date start_date
    date end_date
  }
  patient_identifiers {
    int patient_identifier_id PK
    int patient_id FK
    int facility_id FK
    string identifier_system
    string identifier_value
  }
  bed_assignments {
    int bed_assignment_id PK
    int encounter_id FK
    int bed_id FK
    datetime assigned_at
    datetime released_at
    int assigned_by_user_id FK
    string move_reason
    int current_bed_id UK
    int current_encounter_id UK
  }
  beds ||--o{ bed_assignments : "bed_id"
  encounters ||--o{ bed_assignments : "encounter_id"
  users |o--o{ bed_assignments : "assigned_by_user_id"
  employees ||--o{ employee_facilities : "employee_id"
  facilities ||--o{ employee_facilities : "facility_id"
  facilities |o--o{ facilities : "parent_facility_id"
  facilities |o--o{ patient_identifiers : "facility_id"
  patients ||--o{ patient_identifiers : "patient_id"
  facilities ||--o{ departments : "facility_id"
  facilities ||--o{ rooms : "facility_id"
```

## Medication safety

```mermaid
erDiagram
  drug_interactions {
    int interaction_id PK
    int medication_a_id FK
    int medication_b_id FK
    string severity
    string effect
  }
  allergy_medication_rules {
    int allergy_id PK, FK
    int medication_id PK, FK
    string match_type
    string severity
  }
  patient_home_medications {
    int home_medication_id PK
    int patient_id FK
    int medication_id FK
    string dose
    string frequency
    date started_on
    date stopped_on
    string information_source
    int reconciled_by_provider_id FK
    datetime reconciled_at
  }
  medication_administrations {
    int administration_id PK
    int med_order_id FK
    datetime scheduled_at
    string status
    datetime administered_at
    string dose_given
    string route
    int administered_by_employee_id FK
    int witness_employee_id FK
    string reason
    datetime recorded_at
  }
  medication_dispenses {
    int dispense_id PK
    int med_order_id FK
    int prescription_id FK
    int stock_id FK
    int quantity
    int refill_number
    int dispensed_by_employee_id FK
    datetime dispensed_at
  }
  clinical_alerts {
    int alert_id PK
    int patient_id FK
    int med_order_id FK
    int prescription_id FK
    int imaging_order_id FK
    string alert_type
    string alert_key
    string severity
    string message
    string status
    datetime created_at
    int reviewed_by_provider_id FK
    datetime reviewed_at
    string override_reason
  }
  allergies ||--o{ allergy_medication_rules : "allergy_id"
  medications ||--o{ allergy_medication_rules : "medication_id"
  imaging_orders |o--o{ clinical_alerts : "imaging_order_id"
  medication_orders |o--o{ clinical_alerts : "med_order_id"
  patients ||--o{ clinical_alerts : "patient_id"
  prescriptions |o--o{ clinical_alerts : "prescription_id"
  providers |o--o{ clinical_alerts : "reviewed_by_provider_id"
  medications ||--o{ drug_interactions : "medication_a_id"
  medications ||--o{ drug_interactions : "medication_b_id"
  employees ||--o{ medication_administrations : "administered_by_employee_id"
  medication_orders ||--o{ medication_administrations : "med_order_id"
  employees |o--o{ medication_administrations : "witness_employee_id"
  employees ||--o{ medication_dispenses : "dispensed_by_employee_id"
  medication_orders |o--o{ medication_dispenses : "med_order_id"
  prescriptions |o--o{ medication_dispenses : "prescription_id"
  inventory_stock |o--o{ medication_dispenses : "stock_id"
  medications ||--o{ patient_home_medications : "medication_id"
  patients ||--o{ patient_home_medications : "patient_id"
  providers |o--o{ patient_home_medications : "reconciled_by_provider_id"
```

## Long-term health record

```mermaid
erDiagram
  patient_problems {
    int problem_id PK
    int patient_id FK
    string icd10_code FK
    string problem_name
    string status
    date onset_date
    date resolved_date
    int recorded_by_provider_id FK
    datetime created_at
  }
  vaccines {
    int vaccine_id PK
    string cvx_code UK
    string vaccine_name
  }
  patient_immunizations {
    int immunization_id PK
    int patient_id FK
    int encounter_id FK
    int vaccine_id FK
    int dose_number
    date administered_on
    string lot_number
    date lot_expiration
    string body_site
    int administered_by_employee_id FK
    string information_source
  }
  patient_family_history {
    int family_history_id PK
    int patient_id FK
    string relationship
    string icd10_code FK
    string condition_name
    int age_at_onset
  }
  patient_social_history {
    int social_history_id PK
    int patient_id FK
    date recorded_on
    string smoking_status
    string alcohol_use
    boolean housing_need
    boolean food_need
    boolean transport_need
    string occupation
  }
  patient_assessments {
    int assessment_id PK
    int patient_id FK
    int encounter_id FK
    string assessment_name
    decimal score
    string interpretation
    int assessed_by_employee_id FK
    datetime assessed_at
  }
  patient_goals {
    int goal_id PK
    int patient_id FK
    int problem_id FK
    string goal_text
    date target_date
    string status
    int created_by_provider_id FK
  }
  patient_care_team {
    int care_team_id PK
    int patient_id FK
    int employee_id FK
    string care_role
    date start_date
    date end_date
  }
  patient_devices {
    int patient_device_id PK
    int patient_id FK
    int surgical_case_id FK
    string device_type
    string udi
    string manufacturer
    string serial_number
    date implanted_on
    date removed_on
    string mri_safety
  }
  employees |o--o{ patient_assessments : "assessed_by_employee_id"
  encounters |o--o{ patient_assessments : "encounter_id, patient_id"
  patients ||--o{ patient_assessments : "patient_id"
  employees ||--o{ patient_care_team : "employee_id"
  patients ||--o{ patient_care_team : "patient_id"
  surgical_cases |o--o{ patient_devices : "surgical_case_id"
  patients ||--o{ patient_devices : "patient_id"
  icd10_codes |o--o{ patient_family_history : "icd10_code"
  patients ||--o{ patient_family_history : "patient_id"
  patients ||--o{ patient_goals : "patient_id"
  patient_problems |o--o{ patient_goals : "problem_id"
  providers |o--o{ patient_goals : "created_by_provider_id"
  employees |o--o{ patient_immunizations : "administered_by_employee_id"
  encounters |o--o{ patient_immunizations : "encounter_id, patient_id"
  patients ||--o{ patient_immunizations : "patient_id"
  vaccines ||--o{ patient_immunizations : "vaccine_id"
  icd10_codes |o--o{ patient_problems : "icd10_code"
  patients ||--o{ patient_problems : "patient_id"
  providers |o--o{ patient_problems : "recorded_by_provider_id"
  patients ||--o{ patient_social_history : "patient_id"
```

## Imaging and pathology

```mermaid
erDiagram
  imaging_procedures {
    int imaging_procedure_id PK
    string cpt_code UK
    string procedure_name
    string modality
    boolean uses_contrast
  }
  imaging_orders {
    int imaging_order_id PK
    int encounter_id FK
    int imaging_procedure_id FK
    int ordered_by_provider_id FK
    string priority
    string reason
    string status
    datetime ordered_at
    datetime scheduled_at
  }
  imaging_studies {
    int imaging_study_id PK
    int imaging_order_id FK
    string accession_number UK
    string study_instance_uid UK
    int room_id FK
    int technologist_employee_id FK
    datetime performed_at
    int image_count
  }
  imaging_reports {
    int imaging_report_id PK
    int imaging_study_id FK
    int radiologist_provider_id FK
    string findings
    string impression
    string status
    boolean is_critical
    int critical_notified_provider_id FK
    datetime critical_notified_at
    datetime reported_at
  }
  specimens {
    int specimen_id PK
    string barcode UK
    int encounter_id FK
    int lab_order_id FK
    string specimen_type
    string body_site
    int collected_by_employee_id FK
    datetime collected_at
    datetime received_at
    string status
    string rejection_reason
  }
  pathology_reports {
    int pathology_report_id PK
    int specimen_id FK
    int pathologist_provider_id FK
    string gross_description
    string microscopic_description
    string diagnosis
    string status
    datetime reported_at
  }
  encounters ||--o{ imaging_orders : "encounter_id"
  imaging_procedures ||--o{ imaging_orders : "imaging_procedure_id"
  providers ||--o{ imaging_orders : "ordered_by_provider_id"
  providers |o--o{ imaging_reports : "critical_notified_provider_id"
  providers ||--o{ imaging_reports : "radiologist_provider_id"
  imaging_studies ||--o{ imaging_reports : "imaging_study_id"
  imaging_orders ||--o{ imaging_studies : "imaging_order_id"
  rooms |o--o{ imaging_studies : "room_id"
  employees |o--o{ imaging_studies : "technologist_employee_id"
  providers ||--o{ pathology_reports : "pathologist_provider_id"
  specimens ||--o{ pathology_reports : "specimen_id"
  employees |o--o{ specimens : "collected_by_employee_id"
  encounters ||--o{ specimens : "encounter_id"
  lab_orders |o--o{ specimens : "lab_order_id"
```

## Surgery

```mermaid
erDiagram
  surgical_cases {
    int surgical_case_id PK
    int encounter_id FK
    int room_id FK
    int primary_surgeon_id FK
    string cpt_code
    string procedure_name
    string body_side
    string priority
    datetime scheduled_start
    datetime scheduled_end
    datetime actual_start
    datetime actual_end
    string status
    string cancel_reason
  }
  surgical_case_team {
    int surgical_case_id PK, FK
    int employee_id PK, FK
    string team_role
  }
  surgical_checklists {
    int surgical_case_id PK, FK
    datetime sign_in_at
    int sign_in_by_employee_id FK
    datetime time_out_at
    int time_out_by_employee_id FK
    datetime sign_out_at
    int sign_out_by_employee_id FK
    boolean counts_correct
  }
  anesthesia_records {
    int anesthesia_record_id PK
    int surgical_case_id FK, UK
    int anesthesia_provider_id FK
    string anesthesia_type
    int asa_class
    datetime started_at
    datetime ended_at
    int estimated_blood_loss_ml
    string complications
  }
  surgical_cases ||--o| anesthesia_records : "surgical_case_id"
  providers ||--o{ anesthesia_records : "anesthesia_provider_id"
  surgical_cases ||--o{ surgical_case_team : "surgical_case_id"
  employees ||--o{ surgical_case_team : "employee_id"
  encounters ||--o{ surgical_cases : "encounter_id"
  rooms ||--o{ surgical_cases : "room_id"
  providers ||--o{ surgical_cases : "primary_surgeon_id"
  surgical_cases ||--o| surgical_checklists : "surgical_case_id"
  employees |o--o{ surgical_checklists : "sign_in_by_employee_id"
  employees |o--o{ surgical_checklists : "sign_out_by_employee_id"
  employees |o--o{ surgical_checklists : "time_out_by_employee_id"
```

## Billing

```mermaid
erDiagram
  fee_schedules {
    int fee_schedule_id PK
    int insurance_id FK
    string schedule_name UK
    date effective_from
    date effective_to
  }
  fee_schedule_items {
    int fee_schedule_id PK, FK
    string code PK
    string description
    decimal price
    boolean requires_authorization
  }
  prior_authorizations {
    int authorization_id PK
    int patient_id FK
    int insurance_id FK
    string code
    int requested_by_provider_id FK
    datetime requested_at
    string status
    string authorization_number
    date valid_from
    date valid_to
    string denial_reason
  }
  claim_lines {
    int claim_line_id PK
    int claim_id FK
    int line_number
    int charge_id FK
    string code
    string description
    date service_date
    decimal billed_amount
    decimal expected_amount
    decimal paid_amount
    decimal patient_owes
    string status
    string denial_code
  }
  claim_appeals {
    int appeal_id PK
    int claim_id FK
    int appeal_level
    date filed_on
    string reason
    string outcome
    date decided_on
  }
  claims ||--o{ claim_appeals : "claim_id"
  charges |o--o{ claim_lines : "charge_id"
  claims ||--o{ claim_lines : "claim_id"
  fee_schedules ||--o{ fee_schedule_items : "fee_schedule_id"
  insurance_plans |o--o{ fee_schedules : "insurance_id"
  insurance_plans ||--o{ prior_authorizations : "insurance_id"
  patients ||--o{ prior_authorizations : "patient_id"
  providers |o--o{ prior_authorizations : "requested_by_provider_id"
```

## Supplies

```mermaid
erDiagram
  suppliers {
    int supplier_id PK
    string supplier_name UK
    string phone
    string email
    boolean is_active
  }
  inventory_items {
    int item_id PK
    string sku UK
    string item_name
    string category
    int medication_id FK
    string unit_of_measure
    int reorder_level
  }
  inventory_stock {
    int stock_id PK
    int facility_id FK
    int item_id FK
    string lot_number
    date expiration_date
    int quantity_on_hand
  }
  inventory_transactions {
    int transaction_id PK
    int stock_id FK
    string transaction_type
    int quantity_change
    int dispense_id FK
    int surgical_case_id FK
    int po_item_id FK
    int performed_by_employee_id FK
    datetime performed_at
    string notes
  }
  purchase_orders {
    int purchase_order_id PK
    string po_number UK
    int supplier_id FK
    int facility_id FK
    int ordered_by_employee_id FK
    date ordered_on
    string status
  }
  purchase_order_items {
    int po_item_id PK
    int purchase_order_id FK
    int item_id FK
    int quantity_ordered
    int quantity_received
    decimal unit_cost
  }
  medications |o--o{ inventory_items : "medication_id"
  facilities ||--o{ inventory_stock : "facility_id"
  inventory_items ||--o{ inventory_stock : "item_id"
  surgical_cases |o--o{ inventory_transactions : "surgical_case_id"
  medication_dispenses |o--o{ inventory_transactions : "dispense_id"
  employees |o--o{ inventory_transactions : "performed_by_employee_id"
  purchase_order_items |o--o{ inventory_transactions : "po_item_id"
  inventory_stock ||--o{ inventory_transactions : "stock_id"
  inventory_items ||--o{ purchase_order_items : "item_id"
  purchase_orders ||--o{ purchase_order_items : "purchase_order_id"
  employees |o--o{ purchase_orders : "ordered_by_employee_id"
  facilities ||--o{ purchase_orders : "facility_id"
  suppliers ||--o{ purchase_orders : "supplier_id"
```

## Blood bank

```mermaid
erDiagram
  patient_blood_types {
    int patient_id PK, FK
    string abo_group
    string rh_factor
    string antibodies
    datetime confirmed_at
  }
  blood_units {
    int blood_unit_id PK
    string unit_number UK
    int facility_id FK
    string component
    string abo_group
    string rh_factor
    date collected_on
    datetime expires_at
    string status
  }
  transfusions {
    int transfusion_id PK
    int encounter_id FK
    int blood_unit_id FK, UK
    int ordered_by_provider_id FK
    string crossmatch_result
    int administered_by_employee_id FK
    int verified_by_employee_id FK
    datetime started_at
    datetime ended_at
    string reaction
  }
  facilities ||--o{ blood_units : "facility_id"
  patients ||--o| patient_blood_types : "patient_id"
  employees ||--o{ transfusions : "administered_by_employee_id"
  encounters ||--o{ transfusions : "encounter_id"
  providers ||--o{ transfusions : "ordered_by_provider_id"
  blood_units ||--o| transfusions : "blood_unit_id"
  employees ||--o{ transfusions : "verified_by_employee_id"
```

## Genetics

```mermaid
erDiagram
  genetic_test_orders {
    int genetic_order_id PK
    int encounter_id FK
    int ordered_by_provider_id FK
    string test_name
    string performing_lab
    string status
    datetime ordered_at
  }
  patient_genetic_results {
    int genetic_result_id PK
    int patient_id FK
    int genetic_order_id FK
    string gene
    string genotype
    string phenotype
    date reported_on
  }
  drug_gene_rules {
    int drug_gene_rule_id PK
    string gene
    string phenotype
    int medication_id FK
    string severity
    string recommendation
  }
  medications ||--o{ drug_gene_rules : "medication_id"
  encounters ||--o{ genetic_test_orders : "encounter_id"
  providers ||--o{ genetic_test_orders : "ordered_by_provider_id"
  genetic_test_orders |o--o{ patient_genetic_results : "genetic_order_id"
  patients ||--o{ patient_genetic_results : "patient_id"
```

## Research

```mermaid
erDiagram
  research_studies {
    int study_id PK
    string protocol_number UK
    string title
    string phase
    int principal_investigator_id FK
    string sponsor
    date irb_approved_on
    date irb_expires_on
    int target_enrollment
    string status
  }
  study_enrollments {
    int enrollment_id PK
    int study_id FK
    int patient_id FK
    int consent_id FK
    string subject_code
    string study_arm
    date enrolled_on
    string status
    date ended_on
    string withdrawal_reason
  }
  study_visits {
    int study_visit_id PK
    int enrollment_id FK
    string visit_name
    date scheduled_on
    date completed_on
    string notes
  }
  providers ||--o{ research_studies : "principal_investigator_id"
  patient_consents ||--o{ study_enrollments : "consent_id, patient_id"
  patients ||--o{ study_enrollments : "patient_id"
  research_studies ||--o{ study_enrollments : "study_id"
  study_enrollments ||--o{ study_visits : "enrollment_id"
```

## Access, privacy and quality

```mermaid
erDiagram
  appointment_waitlist {
    int waitlist_id PK
    int patient_id FK
    int provider_id FK
    int department_id FK
    string priority
    date earliest_date
    date latest_date
    string status
    int appointment_id FK
    datetime added_at
  }
  telehealth_sessions {
    int telehealth_session_id PK
    int appointment_id FK, UK
    string platform
    string patient_state
    datetime started_at
    datetime ended_at
    string outcome
  }
  patient_messages {
    int message_id PK
    int patient_id FK
    int provider_id FK
    string sent_by
    int reply_to_message_id FK
    string subject
    string body
    datetime sent_at
    datetime read_at
  }
  safety_events {
    int safety_event_id PK
    int facility_id FK
    int patient_id FK
    int encounter_id FK
    string event_type
    string harm_level
    string description
    datetime occurred_at
    int reported_by_employee_id FK
    string status
    string corrective_action
  }
  chart_access_logs {
    int chart_access_id PK
    int user_id FK
    int patient_id FK
    datetime accessed_at
    string section_viewed
    boolean is_emergency_access
    string reason
  }
  appointments |o--o{ appointment_waitlist : "appointment_id"
  departments ||--o{ appointment_waitlist : "department_id"
  patients ||--o{ appointment_waitlist : "patient_id"
  providers |o--o{ appointment_waitlist : "provider_id"
  patients ||--o{ chart_access_logs : "patient_id"
  users ||--o{ chart_access_logs : "user_id"
  patients ||--o{ patient_messages : "patient_id"
  providers ||--o{ patient_messages : "provider_id"
  patient_messages |o--o{ patient_messages : "reply_to_message_id"
  employees |o--o{ safety_events : "reported_by_employee_id"
  encounters |o--o{ safety_events : "encounter_id, patient_id"
  facilities ||--o{ safety_events : "facility_id"
  patients |o--o{ safety_events : "patient_id"
  appointments ||--o| telehealth_sessions : "appointment_id"
```
