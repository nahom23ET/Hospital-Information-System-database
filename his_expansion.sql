-- Hospital Information System: expansion to a multi-hospital health system
--
-- Run after dump.sql, his_features.sql and his_sample_data_corrections.sql:
--   mysql -u root -p < his_expansion.sql
--
-- Adds hospitals, medication safety, the long-term health record, imaging,
-- surgery, bed tracking, standard codes, deeper billing, supplies, blood bank,
-- genetics and research. Safe to run again: tables and reference rows are only
-- added when missing, and views, triggers and procedures are replaced.
--
-- The drug, allergy, genetic and blood rules here are a small teaching set.
-- They are not complete and must not be used to treat real patients.
--
-- Rows in the new tables block the deletion of the patient or visit they belong
-- to. To retire a patient or visit, set its deleted_at instead.

USE `hospital_information_system`;

-- ------------------------------------------------------------- Helpers

DROP PROCEDURE IF EXISTS sp_add_column;
DROP PROCEDURE IF EXISTS sp_add_index;
DROP PROCEDURE IF EXISTS sp_drop_index;
DROP PROCEDURE IF EXISTS sp_add_fk;
DELIMITER ;;
CREATE PROCEDURE sp_add_column(IN p_table VARCHAR(64), IN p_column VARCHAR(64), IN p_definition VARCHAR(500))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE()
                   AND TABLE_NAME = p_table AND COLUMN_NAME = p_column) THEN
        SET @ddl = CONCAT('ALTER TABLE `', p_table, '` ADD COLUMN `', p_column, '` ', p_definition);
        PREPARE s FROM @ddl; EXECUTE s; DEALLOCATE PREPARE s;
    END IF;
END;;
CREATE PROCEDURE sp_add_index(IN p_table VARCHAR(64), IN p_index VARCHAR(64), IN p_columns VARCHAR(200))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE()
                   AND TABLE_NAME = p_table AND INDEX_NAME = p_index) THEN
        SET @ddl = CONCAT('ALTER TABLE `', p_table, '` ADD UNIQUE KEY `', p_index, '` (', p_columns, ')');
        PREPARE s FROM @ddl; EXECUTE s; DEALLOCATE PREPARE s;
    END IF;
END;;
CREATE PROCEDURE sp_drop_index(IN p_table VARCHAR(64), IN p_index VARCHAR(64))
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE()
               AND TABLE_NAME = p_table AND INDEX_NAME = p_index) THEN
        SET @ddl = CONCAT('ALTER TABLE `', p_table, '` DROP INDEX `', p_index, '`');
        PREPARE s FROM @ddl; EXECUTE s; DEALLOCATE PREPARE s;
    END IF;
END;;
CREATE PROCEDURE sp_add_fk(IN p_table VARCHAR(64), IN p_name VARCHAR(64), IN p_definition VARCHAR(500))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.TABLE_CONSTRAINTS WHERE CONSTRAINT_SCHEMA = DATABASE()
                   AND TABLE_NAME = p_table AND CONSTRAINT_NAME = p_name) THEN
        SET @ddl = CONCAT('ALTER TABLE `', p_table, '` ADD CONSTRAINT `', p_name, '` ', p_definition);
        PREPARE s FROM @ddl; EXECUTE s; DEALLOCATE PREPARE s;
    END IF;
END;;
DELIMITER ;

-- ----------------------------------------------------- Multiple hospitals

CREATE TABLE IF NOT EXISTS facilities (
  facility_id INT NOT NULL AUTO_INCREMENT,
  facility_code VARCHAR(20) NOT NULL,
  facility_name VARCHAR(150) NOT NULL,
  facility_type ENUM('Hospital','Clinic','Surgery Center','Laboratory','Pharmacy') NOT NULL,
  parent_facility_id INT DEFAULT NULL COMMENT 'The hospital a clinic or lab belongs to',
  city VARCHAR(100) DEFAULT NULL,
  state VARCHAR(50) DEFAULT NULL,
  time_zone VARCHAR(50) NOT NULL DEFAULT 'America/Indiana/Indianapolis',
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  PRIMARY KEY (facility_id),
  UNIQUE KEY uq_facility_code (facility_code),
  CONSTRAINT fk_facility_parent FOREIGN KEY (parent_facility_id) REFERENCES facilities (facility_id)
);
-- Everything already recorded belongs to the first hospital.
INSERT IGNORE INTO facilities (facility_id, facility_code, facility_name, facility_type)
VALUES (1, 'MAIN', 'Main Hospital', 'Hospital');

CALL sp_add_column('departments', 'facility_id', 'INT NOT NULL DEFAULT 1');
CALL sp_add_fk('departments', 'fk_departments_facility', 'FOREIGN KEY (facility_id) REFERENCES facilities (facility_id)');
CALL sp_add_index('departments', 'uq_department_facility_name', 'facility_id, department_name');
CALL sp_drop_index('departments', 'department_name');
CALL sp_add_column('rooms', 'facility_id', 'INT NOT NULL DEFAULT 1');
CALL sp_add_fk('rooms', 'fk_rooms_facility', 'FOREIGN KEY (facility_id) REFERENCES facilities (facility_id)');
CALL sp_add_index('rooms', 'uq_room_facility_number', 'facility_id, room_number');
CALL sp_drop_index('rooms', 'room_number');
CALL sp_add_index('beds', 'uq_bed_room_label', 'room_id, bed_label');

-- These keys let new tables guarantee that a visit or consent belongs to the patient.
CALL sp_add_index('encounters', 'uq_encounter_patient', 'encounter_id, patient_id');
CALL sp_add_index('patient_consents', 'uq_consent_patient', 'consent_id, patient_id');

CREATE TABLE IF NOT EXISTS employee_facilities (
  employee_id INT NOT NULL,
  facility_id INT NOT NULL,
  is_primary TINYINT(1) NOT NULL DEFAULT 0,
  start_date DATE NOT NULL,
  end_date DATE DEFAULT NULL,
  PRIMARY KEY (employee_id, facility_id),
  CONSTRAINT fk_ef_employee FOREIGN KEY (employee_id) REFERENCES employees (employee_id),
  CONSTRAINT fk_ef_facility FOREIGN KEY (facility_id) REFERENCES facilities (facility_id)
);

CREATE TABLE IF NOT EXISTS patient_identifiers (
  patient_identifier_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  facility_id INT DEFAULT NULL,
  identifier_system VARCHAR(100) NOT NULL COMMENT 'Who issued it, such as a partner hospital',
  identifier_value VARCHAR(100) NOT NULL,
  PRIMARY KEY (patient_identifier_id),
  UNIQUE KEY uq_identifier (identifier_system, identifier_value),
  CONSTRAINT fk_pi_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_pi_facility FOREIGN KEY (facility_id) REFERENCES facilities (facility_id)
);

-- ---------------------------------------------------------- Standard codes

CALL sp_add_column('lab_tests', 'loinc_code', "VARCHAR(20) DEFAULT NULL COMMENT 'LOINC code for sharing results'");
CALL sp_add_column('medications', 'rxnorm_code', "VARCHAR(20) DEFAULT NULL COMMENT 'RxNorm ingredient code'");
CALL sp_add_column('medications', 'is_controlled', 'TINYINT(1) NOT NULL DEFAULT 0');
CALL sp_add_column('medications', 'requires_witness', "TINYINT(1) NOT NULL DEFAULT 0 COMMENT 'A second person must check each dose'");

-- ------------------------------------------------------ Medication safety

CREATE TABLE IF NOT EXISTS drug_interactions (
  interaction_id INT NOT NULL AUTO_INCREMENT,
  medication_a_id INT NOT NULL,
  medication_b_id INT NOT NULL,
  severity ENUM('Contraindicated','Major','Moderate','Minor') NOT NULL,
  effect VARCHAR(255) NOT NULL,
  PRIMARY KEY (interaction_id),
  UNIQUE KEY uq_interaction (medication_a_id, medication_b_id),
  CONSTRAINT chk_interaction_order CHECK (medication_a_id < medication_b_id),
  CONSTRAINT fk_di_a FOREIGN KEY (medication_a_id) REFERENCES medications (medication_id),
  CONSTRAINT fk_di_b FOREIGN KEY (medication_b_id) REFERENCES medications (medication_id)
);

CREATE TABLE IF NOT EXISTS allergy_medication_rules (
  allergy_id INT NOT NULL,
  medication_id INT NOT NULL,
  match_type ENUM('Same drug','Same class','Possible cross-reaction') NOT NULL,
  severity ENUM('Contraindicated','Major','Moderate','Minor') NOT NULL,
  PRIMARY KEY (allergy_id, medication_id),
  CONSTRAINT fk_amr_allergy FOREIGN KEY (allergy_id) REFERENCES allergies (allergy_id),
  CONSTRAINT fk_amr_medication FOREIGN KEY (medication_id) REFERENCES medications (medication_id)
);

CREATE TABLE IF NOT EXISTS patient_home_medications (
  home_medication_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  medication_id INT NOT NULL,
  dose VARCHAR(50) DEFAULT NULL,
  frequency VARCHAR(50) DEFAULT NULL,
  started_on DATE DEFAULT NULL,
  stopped_on DATE DEFAULT NULL,
  information_source ENUM('Patient','Family','Pharmacy','Other hospital') NOT NULL DEFAULT 'Patient',
  reconciled_by_provider_id INT DEFAULT NULL,
  reconciled_at DATETIME DEFAULT NULL,
  PRIMARY KEY (home_medication_id),
  CONSTRAINT chk_hm_dates CHECK (stopped_on IS NULL OR started_on IS NULL OR stopped_on >= started_on),
  CONSTRAINT fk_hm_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_hm_medication FOREIGN KEY (medication_id) REFERENCES medications (medication_id),
  CONSTRAINT fk_hm_provider FOREIGN KEY (reconciled_by_provider_id) REFERENCES providers (provider_id)
);

CREATE TABLE IF NOT EXISTS medication_administrations (
  administration_id INT NOT NULL AUTO_INCREMENT,
  med_order_id INT NOT NULL,
  scheduled_at DATETIME DEFAULT NULL,
  status ENUM('Given','Held','Refused','Missed') NOT NULL,
  administered_at DATETIME DEFAULT NULL,
  dose_given VARCHAR(50) DEFAULT NULL,
  route VARCHAR(50) DEFAULT NULL,
  administered_by_employee_id INT NOT NULL COMMENT 'Who gave the dose, or recorded why it was not given',
  witness_employee_id INT DEFAULT NULL,
  reason VARCHAR(255) DEFAULT NULL COMMENT 'Required when the dose was not given',
  recorded_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (administration_id),
  UNIQUE KEY uq_scheduled_dose (med_order_id, scheduled_at),
  KEY idx_ma_administered_at (administered_at),
  CONSTRAINT chk_ma_given CHECK ((status = 'Given' AND administered_at IS NOT NULL AND dose_given IS NOT NULL)
                              OR (status <> 'Given' AND administered_at IS NULL AND reason IS NOT NULL)),
  CONSTRAINT chk_ma_witness CHECK (witness_employee_id IS NULL OR witness_employee_id <> administered_by_employee_id),
  CONSTRAINT fk_ma_order FOREIGN KEY (med_order_id) REFERENCES medication_orders (med_order_id),
  CONSTRAINT fk_ma_employee FOREIGN KEY (administered_by_employee_id) REFERENCES employees (employee_id),
  CONSTRAINT fk_ma_witness FOREIGN KEY (witness_employee_id) REFERENCES employees (employee_id)
);

-- -------------------------------------------------- Long-term health record

CREATE TABLE IF NOT EXISTS patient_problems (
  problem_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  icd10_code VARCHAR(20) DEFAULT NULL,
  problem_name VARCHAR(255) NOT NULL,
  status ENUM('Active','Inactive','Resolved') NOT NULL DEFAULT 'Active',
  onset_date DATE DEFAULT NULL,
  resolved_date DATE DEFAULT NULL,
  recorded_by_provider_id INT DEFAULT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (problem_id),
  KEY idx_pp_patient_status (patient_id, status),
  CONSTRAINT chk_pp_dates CHECK (resolved_date IS NULL OR (status <> 'Active' AND (onset_date IS NULL OR resolved_date >= onset_date))),
  CONSTRAINT fk_pp_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_pp_icd10 FOREIGN KEY (icd10_code) REFERENCES icd10_codes (icd10_code),
  CONSTRAINT fk_pp_provider FOREIGN KEY (recorded_by_provider_id) REFERENCES providers (provider_id)
);

CREATE TABLE IF NOT EXISTS vaccines (
  vaccine_id INT NOT NULL AUTO_INCREMENT,
  cvx_code VARCHAR(10) NOT NULL COMMENT 'CDC vaccine code',
  vaccine_name VARCHAR(150) NOT NULL,
  PRIMARY KEY (vaccine_id),
  UNIQUE KEY uq_cvx (cvx_code)
);

CREATE TABLE IF NOT EXISTS patient_immunizations (
  immunization_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  encounter_id INT DEFAULT NULL COMMENT 'NULL when given elsewhere',
  vaccine_id INT NOT NULL,
  dose_number INT DEFAULT NULL,
  administered_on DATE NOT NULL,
  lot_number VARCHAR(50) DEFAULT NULL,
  lot_expiration DATE DEFAULT NULL,
  body_site VARCHAR(50) DEFAULT NULL,
  administered_by_employee_id INT DEFAULT NULL,
  information_source ENUM('Given here','Patient report','Other hospital','State registry') NOT NULL DEFAULT 'Given here',
  PRIMARY KEY (immunization_id),
  UNIQUE KEY uq_immunization (patient_id, vaccine_id, administered_on),
  CONSTRAINT chk_im_lot CHECK (lot_expiration IS NULL OR administered_on <= lot_expiration),
  CONSTRAINT fk_im_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_im_encounter FOREIGN KEY (encounter_id, patient_id) REFERENCES encounters (encounter_id, patient_id),
  CONSTRAINT fk_im_vaccine FOREIGN KEY (vaccine_id) REFERENCES vaccines (vaccine_id),
  CONSTRAINT fk_im_employee FOREIGN KEY (administered_by_employee_id) REFERENCES employees (employee_id)
);

CREATE TABLE IF NOT EXISTS patient_family_history (
  family_history_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  relationship ENUM('Mother','Father','Sister','Brother','Daughter','Son','Grandparent','Aunt or uncle','Other') NOT NULL,
  icd10_code VARCHAR(20) DEFAULT NULL,
  condition_name VARCHAR(255) NOT NULL,
  age_at_onset INT DEFAULT NULL,
  PRIMARY KEY (family_history_id),
  CONSTRAINT chk_fh_age CHECK (age_at_onset BETWEEN 0 AND 120),
  CONSTRAINT fk_fh_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_fh_icd10 FOREIGN KEY (icd10_code) REFERENCES icd10_codes (icd10_code)
);

CREATE TABLE IF NOT EXISTS patient_social_history (
  social_history_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  recorded_on DATE NOT NULL,
  smoking_status ENUM('Never','Former','Current some days','Current every day','Unknown') NOT NULL DEFAULT 'Unknown',
  alcohol_use ENUM('None','Occasional','Moderate','Heavy','Unknown') NOT NULL DEFAULT 'Unknown',
  housing_need TINYINT(1) DEFAULT NULL,
  food_need TINYINT(1) DEFAULT NULL,
  transport_need TINYINT(1) DEFAULT NULL,
  occupation VARCHAR(100) DEFAULT NULL,
  PRIMARY KEY (social_history_id),
  UNIQUE KEY uq_social_history (patient_id, recorded_on),
  CONSTRAINT fk_sh_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id)
);

CREATE TABLE IF NOT EXISTS patient_assessments (
  assessment_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  encounter_id INT DEFAULT NULL,
  assessment_name VARCHAR(100) NOT NULL COMMENT 'Such as PHQ-9 or Morse Fall Scale',
  score DECIMAL(6,2) DEFAULT NULL,
  interpretation VARCHAR(255) DEFAULT NULL,
  assessed_by_employee_id INT DEFAULT NULL,
  assessed_at DATETIME NOT NULL,
  PRIMARY KEY (assessment_id),
  CONSTRAINT fk_as_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_as_encounter FOREIGN KEY (encounter_id, patient_id) REFERENCES encounters (encounter_id, patient_id),
  CONSTRAINT fk_as_employee FOREIGN KEY (assessed_by_employee_id) REFERENCES employees (employee_id)
);

CREATE TABLE IF NOT EXISTS patient_goals (
  goal_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  problem_id INT DEFAULT NULL,
  goal_text VARCHAR(500) NOT NULL,
  target_date DATE DEFAULT NULL,
  status ENUM('Planned','In Progress','Achieved','Abandoned') NOT NULL DEFAULT 'Planned',
  created_by_provider_id INT DEFAULT NULL,
  PRIMARY KEY (goal_id),
  CONSTRAINT fk_go_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_go_problem FOREIGN KEY (problem_id) REFERENCES patient_problems (problem_id),
  CONSTRAINT fk_go_provider FOREIGN KEY (created_by_provider_id) REFERENCES providers (provider_id)
);

CREATE TABLE IF NOT EXISTS patient_care_team (
  care_team_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  employee_id INT NOT NULL,
  care_role VARCHAR(100) NOT NULL,
  start_date DATE NOT NULL,
  end_date DATE DEFAULT NULL,
  PRIMARY KEY (care_team_id),
  UNIQUE KEY uq_care_team (patient_id, employee_id, care_role, start_date),
  CONSTRAINT chk_ct_dates CHECK (end_date IS NULL OR end_date >= start_date),
  CONSTRAINT fk_ct_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_ct_employee FOREIGN KEY (employee_id) REFERENCES employees (employee_id)
);

-- ---------------------------------------------------------------- Imaging

CREATE TABLE IF NOT EXISTS imaging_procedures (
  imaging_procedure_id INT NOT NULL AUTO_INCREMENT,
  cpt_code VARCHAR(20) NOT NULL,
  procedure_name VARCHAR(150) NOT NULL,
  modality ENUM('X-ray','CT','MRI','Ultrasound','Mammography','Nuclear','Fluoroscopy') NOT NULL,
  uses_contrast TINYINT(1) NOT NULL DEFAULT 0,
  PRIMARY KEY (imaging_procedure_id),
  UNIQUE KEY uq_imaging_cpt (cpt_code)
);

CREATE TABLE IF NOT EXISTS imaging_orders (
  imaging_order_id INT NOT NULL AUTO_INCREMENT,
  encounter_id INT NOT NULL,
  imaging_procedure_id INT NOT NULL,
  ordered_by_provider_id INT NOT NULL,
  priority ENUM('Routine','Urgent','STAT') NOT NULL DEFAULT 'Routine',
  reason VARCHAR(255) NOT NULL,
  status ENUM('Ordered','Scheduled','Completed','Cancelled') NOT NULL DEFAULT 'Ordered',
  ordered_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  scheduled_at DATETIME DEFAULT NULL,
  PRIMARY KEY (imaging_order_id),
  KEY idx_io_status (status, priority),
  CONSTRAINT fk_io_encounter FOREIGN KEY (encounter_id) REFERENCES encounters (encounter_id),
  CONSTRAINT fk_io_procedure FOREIGN KEY (imaging_procedure_id) REFERENCES imaging_procedures (imaging_procedure_id),
  CONSTRAINT fk_io_provider FOREIGN KEY (ordered_by_provider_id) REFERENCES providers (provider_id)
);

CREATE TABLE IF NOT EXISTS imaging_studies (
  imaging_study_id INT NOT NULL AUTO_INCREMENT,
  imaging_order_id INT NOT NULL,
  accession_number VARCHAR(50) NOT NULL,
  study_instance_uid VARCHAR(64) DEFAULT NULL COMMENT 'DICOM ID of the study in the image archive',
  room_id INT DEFAULT NULL,
  technologist_employee_id INT DEFAULT NULL,
  performed_at DATETIME NOT NULL,
  image_count INT DEFAULT NULL,
  PRIMARY KEY (imaging_study_id),
  UNIQUE KEY uq_accession (accession_number),
  UNIQUE KEY uq_study_uid (study_instance_uid),
  CONSTRAINT fk_is_order FOREIGN KEY (imaging_order_id) REFERENCES imaging_orders (imaging_order_id),
  CONSTRAINT fk_is_room FOREIGN KEY (room_id) REFERENCES rooms (room_id),
  CONSTRAINT fk_is_technologist FOREIGN KEY (technologist_employee_id) REFERENCES employees (employee_id)
);

CREATE TABLE IF NOT EXISTS imaging_reports (
  imaging_report_id INT NOT NULL AUTO_INCREMENT,
  imaging_study_id INT NOT NULL,
  radiologist_provider_id INT NOT NULL,
  findings TEXT NOT NULL,
  impression TEXT NOT NULL,
  status ENUM('Preliminary','Final','Corrected') NOT NULL DEFAULT 'Preliminary',
  is_critical TINYINT(1) NOT NULL DEFAULT 0,
  critical_notified_provider_id INT DEFAULT NULL,
  critical_notified_at DATETIME DEFAULT NULL,
  reported_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (imaging_report_id),
  KEY idx_ir_study (imaging_study_id),
  CONSTRAINT chk_ir_critical CHECK (is_critical = 0 OR status = 'Preliminary'
      OR (critical_notified_provider_id IS NOT NULL AND critical_notified_at IS NOT NULL)),
  CONSTRAINT fk_ir_study FOREIGN KEY (imaging_study_id) REFERENCES imaging_studies (imaging_study_id),
  CONSTRAINT fk_ir_radiologist FOREIGN KEY (radiologist_provider_id) REFERENCES providers (provider_id),
  CONSTRAINT fk_ir_notified FOREIGN KEY (critical_notified_provider_id) REFERENCES providers (provider_id)
);

-- One alert table covers medication, imaging and genetic warnings. Contraindicated
-- and Major alerts block the dose, dispense or scan until a provider overrides them.
CREATE TABLE IF NOT EXISTS clinical_alerts (
  alert_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  med_order_id INT DEFAULT NULL,
  prescription_id INT DEFAULT NULL,
  imaging_order_id INT DEFAULT NULL,
  alert_type ENUM('Allergy','Drug interaction','Drug-gene','Duplicate drug','Contrast allergy') NOT NULL,
  alert_key VARCHAR(100) NOT NULL COMMENT 'Stops the same warning being raised twice',
  severity ENUM('Contraindicated','Major','Moderate','Minor') NOT NULL,
  message VARCHAR(500) NOT NULL,
  status ENUM('Open','Overridden','Resolved') NOT NULL DEFAULT 'Open',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  reviewed_by_provider_id INT DEFAULT NULL,
  reviewed_at DATETIME DEFAULT NULL,
  override_reason VARCHAR(255) DEFAULT NULL,
  PRIMARY KEY (alert_id),
  UNIQUE KEY uq_alert_order (med_order_id, alert_key),
  UNIQUE KEY uq_alert_prescription (prescription_id, alert_key),
  UNIQUE KEY uq_alert_imaging (imaging_order_id, alert_key),
  KEY idx_alert_status (status, severity),
  CONSTRAINT chk_alert_source CHECK ((med_order_id IS NOT NULL) + (prescription_id IS NOT NULL) + (imaging_order_id IS NOT NULL) = 1),
  CONSTRAINT chk_alert_override CHECK (status <> 'Overridden'
      OR (reviewed_by_provider_id IS NOT NULL AND reviewed_at IS NOT NULL AND CHAR_LENGTH(TRIM(COALESCE(override_reason, ''))) > 0)),
  CONSTRAINT fk_al_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_al_order FOREIGN KEY (med_order_id) REFERENCES medication_orders (med_order_id),
  CONSTRAINT fk_al_prescription FOREIGN KEY (prescription_id) REFERENCES prescriptions (prescription_id),
  CONSTRAINT fk_al_imaging FOREIGN KEY (imaging_order_id) REFERENCES imaging_orders (imaging_order_id),
  CONSTRAINT fk_al_provider FOREIGN KEY (reviewed_by_provider_id) REFERENCES providers (provider_id)
);

-- --------------------------------------------------------------- Pathology

CREATE TABLE IF NOT EXISTS specimens (
  specimen_id INT NOT NULL AUTO_INCREMENT,
  barcode VARCHAR(50) NOT NULL,
  encounter_id INT NOT NULL,
  lab_order_id INT DEFAULT NULL,
  specimen_type VARCHAR(100) NOT NULL COMMENT 'Such as blood, urine or tissue',
  body_site VARCHAR(100) DEFAULT NULL,
  collected_by_employee_id INT DEFAULT NULL,
  collected_at DATETIME NOT NULL,
  received_at DATETIME DEFAULT NULL,
  status ENUM('Collected','Received','Rejected','Discarded') NOT NULL DEFAULT 'Collected',
  rejection_reason VARCHAR(255) DEFAULT NULL,
  PRIMARY KEY (specimen_id),
  UNIQUE KEY uq_specimen_barcode (barcode),
  CONSTRAINT chk_sp_rejected CHECK (status <> 'Rejected' OR rejection_reason IS NOT NULL),
  CONSTRAINT fk_sp_encounter FOREIGN KEY (encounter_id) REFERENCES encounters (encounter_id),
  CONSTRAINT fk_sp_lab_order FOREIGN KEY (lab_order_id) REFERENCES lab_orders (lab_order_id),
  CONSTRAINT fk_sp_employee FOREIGN KEY (collected_by_employee_id) REFERENCES employees (employee_id)
);

CREATE TABLE IF NOT EXISTS pathology_reports (
  pathology_report_id INT NOT NULL AUTO_INCREMENT,
  specimen_id INT NOT NULL,
  pathologist_provider_id INT NOT NULL,
  gross_description TEXT,
  microscopic_description TEXT,
  diagnosis TEXT NOT NULL,
  status ENUM('Preliminary','Final','Corrected') NOT NULL DEFAULT 'Preliminary',
  reported_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (pathology_report_id),
  CONSTRAINT fk_pr_specimen FOREIGN KEY (specimen_id) REFERENCES specimens (specimen_id),
  CONSTRAINT fk_pr_pathologist FOREIGN KEY (pathologist_provider_id) REFERENCES providers (provider_id)
);

-- ---------------------------------------------------------------- Surgery

CREATE TABLE IF NOT EXISTS surgical_cases (
  surgical_case_id INT NOT NULL AUTO_INCREMENT,
  encounter_id INT NOT NULL,
  room_id INT NOT NULL,
  primary_surgeon_id INT NOT NULL,
  cpt_code VARCHAR(20) DEFAULT NULL,
  procedure_name VARCHAR(255) NOT NULL,
  body_side ENUM('Left','Right','Both','Not applicable') NOT NULL DEFAULT 'Not applicable',
  priority ENUM('Elective','Urgent','Emergency') NOT NULL DEFAULT 'Elective',
  scheduled_start DATETIME NOT NULL,
  scheduled_end DATETIME NOT NULL,
  actual_start DATETIME DEFAULT NULL,
  actual_end DATETIME DEFAULT NULL,
  status ENUM('Scheduled','In Progress','Completed','Cancelled') NOT NULL DEFAULT 'Scheduled',
  cancel_reason VARCHAR(255) DEFAULT NULL,
  PRIMARY KEY (surgical_case_id),
  KEY idx_sc_room_time (room_id, scheduled_start),
  KEY idx_sc_surgeon_time (primary_surgeon_id, scheduled_start),
  CONSTRAINT chk_sc_schedule CHECK (scheduled_end > scheduled_start),
  CONSTRAINT chk_sc_actual CHECK (actual_end IS NULL OR (actual_start IS NOT NULL AND actual_end >= actual_start)),
  CONSTRAINT chk_sc_status CHECK ((status <> 'Completed' OR actual_end IS NOT NULL)
      AND (status <> 'In Progress' OR actual_start IS NOT NULL) AND (status <> 'Cancelled' OR cancel_reason IS NOT NULL)),
  CONSTRAINT fk_sc_encounter FOREIGN KEY (encounter_id) REFERENCES encounters (encounter_id),
  CONSTRAINT fk_sc_room FOREIGN KEY (room_id) REFERENCES rooms (room_id),
  CONSTRAINT fk_sc_surgeon FOREIGN KEY (primary_surgeon_id) REFERENCES providers (provider_id)
);

CREATE TABLE IF NOT EXISTS surgical_case_team (
  surgical_case_id INT NOT NULL,
  employee_id INT NOT NULL,
  team_role ENUM('Assistant surgeon','Anesthesiologist','Nurse anesthetist','Scrub nurse','Circulating nurse','Surgical technologist') NOT NULL,
  PRIMARY KEY (surgical_case_id, employee_id),
  CONSTRAINT fk_st_case FOREIGN KEY (surgical_case_id) REFERENCES surgical_cases (surgical_case_id),
  CONSTRAINT fk_st_employee FOREIGN KEY (employee_id) REFERENCES employees (employee_id)
);

CREATE TABLE IF NOT EXISTS surgical_checklists (
  surgical_case_id INT NOT NULL,
  sign_in_at DATETIME DEFAULT NULL COMMENT 'Before anesthesia: identity, site and consent',
  sign_in_by_employee_id INT DEFAULT NULL,
  time_out_at DATETIME DEFAULT NULL COMMENT 'Before the first cut: whole team agrees',
  time_out_by_employee_id INT DEFAULT NULL,
  sign_out_at DATETIME DEFAULT NULL COMMENT 'Before leaving: counts and specimens',
  sign_out_by_employee_id INT DEFAULT NULL,
  counts_correct TINYINT(1) DEFAULT NULL,
  PRIMARY KEY (surgical_case_id),
  CONSTRAINT chk_cl_order CHECK ((time_out_at IS NULL OR (sign_in_at IS NOT NULL AND time_out_at >= sign_in_at))
      AND (sign_out_at IS NULL OR (time_out_at IS NOT NULL AND sign_out_at >= time_out_at AND counts_correct IS NOT NULL))),
  CONSTRAINT fk_cl_case FOREIGN KEY (surgical_case_id) REFERENCES surgical_cases (surgical_case_id),
  CONSTRAINT fk_cl_sign_in FOREIGN KEY (sign_in_by_employee_id) REFERENCES employees (employee_id),
  CONSTRAINT fk_cl_time_out FOREIGN KEY (time_out_by_employee_id) REFERENCES employees (employee_id),
  CONSTRAINT fk_cl_sign_out FOREIGN KEY (sign_out_by_employee_id) REFERENCES employees (employee_id)
);

CREATE TABLE IF NOT EXISTS anesthesia_records (
  anesthesia_record_id INT NOT NULL AUTO_INCREMENT,
  surgical_case_id INT NOT NULL,
  anesthesia_provider_id INT NOT NULL,
  anesthesia_type ENUM('General','Regional','Spinal','Epidural','Local','Sedation') NOT NULL,
  asa_class TINYINT DEFAULT NULL COMMENT 'ASA physical status, 1 to 6',
  started_at DATETIME NOT NULL,
  ended_at DATETIME DEFAULT NULL,
  estimated_blood_loss_ml INT DEFAULT NULL,
  complications VARCHAR(500) DEFAULT NULL,
  PRIMARY KEY (anesthesia_record_id),
  UNIQUE KEY uq_anesthesia_case (surgical_case_id),
  CONSTRAINT chk_an_values CHECK ((asa_class IS NULL OR asa_class BETWEEN 1 AND 6) AND (ended_at IS NULL OR ended_at >= started_at)),
  CONSTRAINT fk_an_case FOREIGN KEY (surgical_case_id) REFERENCES surgical_cases (surgical_case_id),
  CONSTRAINT fk_an_provider FOREIGN KEY (anesthesia_provider_id) REFERENCES providers (provider_id)
);

CREATE TABLE IF NOT EXISTS patient_devices (
  patient_device_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  surgical_case_id INT DEFAULT NULL COMMENT 'NULL when implanted elsewhere',
  device_type VARCHAR(150) NOT NULL,
  udi VARCHAR(150) DEFAULT NULL COMMENT 'FDA unique device identifier',
  manufacturer VARCHAR(150) DEFAULT NULL,
  serial_number VARCHAR(100) DEFAULT NULL,
  implanted_on DATE NOT NULL,
  removed_on DATE DEFAULT NULL,
  mri_safety ENUM('Safe','Conditional','Unsafe','Unknown') NOT NULL DEFAULT 'Unknown',
  PRIMARY KEY (patient_device_id),
  CONSTRAINT chk_pd_dates CHECK (removed_on IS NULL OR removed_on >= implanted_on),
  CONSTRAINT fk_pd_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_pd_case FOREIGN KEY (surgical_case_id) REFERENCES surgical_cases (surgical_case_id)
);

-- ------------------------------------------------------------ Bed tracking

CREATE TABLE IF NOT EXISTS bed_assignments (
  bed_assignment_id INT NOT NULL AUTO_INCREMENT,
  encounter_id INT NOT NULL,
  bed_id INT NOT NULL,
  assigned_at DATETIME NOT NULL,
  released_at DATETIME DEFAULT NULL,
  assigned_by_user_id INT DEFAULT NULL,
  move_reason VARCHAR(255) DEFAULT NULL,
  current_bed_id INT GENERATED ALWAYS AS (IF(released_at IS NULL, bed_id, NULL)) VIRTUAL,
  current_encounter_id INT GENERATED ALWAYS AS (IF(released_at IS NULL, encounter_id, NULL)) VIRTUAL,
  PRIMARY KEY (bed_assignment_id),
  UNIQUE KEY uq_one_patient_per_bed (current_bed_id),
  UNIQUE KEY uq_one_bed_per_patient (current_encounter_id),
  CONSTRAINT chk_ba_dates CHECK (released_at IS NULL OR released_at >= assigned_at),
  CONSTRAINT fk_ba_encounter FOREIGN KEY (encounter_id) REFERENCES encounters (encounter_id),
  CONSTRAINT fk_ba_bed FOREIGN KEY (bed_id) REFERENCES beds (bed_id),
  CONSTRAINT fk_ba_user FOREIGN KEY (assigned_by_user_id) REFERENCES users (user_id)
);

-- ---------------------------------------------------------- Billing depth

CREATE TABLE IF NOT EXISTS fee_schedules (
  fee_schedule_id INT NOT NULL AUTO_INCREMENT,
  insurance_id INT DEFAULT NULL COMMENT 'NULL for the standard self-pay price list',
  schedule_name VARCHAR(150) NOT NULL,
  effective_from DATE NOT NULL,
  effective_to DATE DEFAULT NULL,
  PRIMARY KEY (fee_schedule_id),
  UNIQUE KEY uq_schedule_name (schedule_name),
  CONSTRAINT chk_fs_dates CHECK (effective_to IS NULL OR effective_to >= effective_from),
  CONSTRAINT fk_fs_insurance FOREIGN KEY (insurance_id) REFERENCES insurance_plans (insurance_id)
);

CREATE TABLE IF NOT EXISTS fee_schedule_items (
  fee_schedule_id INT NOT NULL,
  code VARCHAR(50) NOT NULL COMMENT 'Matches charges.code',
  description VARCHAR(255) DEFAULT NULL,
  price DECIMAL(10,2) NOT NULL,
  requires_authorization TINYINT(1) NOT NULL DEFAULT 0,
  PRIMARY KEY (fee_schedule_id, code),
  CONSTRAINT chk_fi_price CHECK (price >= 0),
  CONSTRAINT fk_fi_schedule FOREIGN KEY (fee_schedule_id) REFERENCES fee_schedules (fee_schedule_id)
);

CREATE TABLE IF NOT EXISTS prior_authorizations (
  authorization_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  insurance_id INT NOT NULL,
  code VARCHAR(50) NOT NULL COMMENT 'The service that needs approval',
  requested_by_provider_id INT DEFAULT NULL,
  requested_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  status ENUM('Pending','Approved','Denied','Expired') NOT NULL DEFAULT 'Pending',
  authorization_number VARCHAR(50) DEFAULT NULL,
  valid_from DATE DEFAULT NULL,
  valid_to DATE DEFAULT NULL,
  denial_reason VARCHAR(255) DEFAULT NULL,
  PRIMARY KEY (authorization_id),
  KEY idx_pa_lookup (patient_id, insurance_id, code, status),
  CONSTRAINT chk_pa_approved CHECK (status <> 'Approved'
      OR (authorization_number IS NOT NULL AND valid_from IS NOT NULL AND valid_to IS NOT NULL AND valid_to >= valid_from)),
  CONSTRAINT fk_pa_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_pa_insurance FOREIGN KEY (insurance_id) REFERENCES insurance_plans (insurance_id),
  CONSTRAINT fk_pa_provider FOREIGN KEY (requested_by_provider_id) REFERENCES providers (provider_id)
);

CREATE TABLE IF NOT EXISTS claim_lines (
  claim_line_id INT NOT NULL AUTO_INCREMENT,
  claim_id INT NOT NULL,
  line_number INT NOT NULL,
  charge_id INT DEFAULT NULL,
  code VARCHAR(50) DEFAULT NULL,
  description VARCHAR(255) DEFAULT NULL,
  service_date DATE DEFAULT NULL,
  billed_amount DECIMAL(10,2) NOT NULL,
  expected_amount DECIMAL(10,2) DEFAULT NULL COMMENT 'Price agreed with the insurer, when there is one',
  paid_amount DECIMAL(10,2) DEFAULT NULL,
  patient_owes DECIMAL(10,2) DEFAULT NULL,
  status ENUM('Submitted','Paid','Denied','Adjusted') NOT NULL DEFAULT 'Submitted',
  denial_code VARCHAR(50) DEFAULT NULL,
  PRIMARY KEY (claim_line_id),
  UNIQUE KEY uq_claim_line (claim_id, line_number),
  UNIQUE KEY uq_claim_charge (claim_id, charge_id),
  CONSTRAINT chk_cln_denied CHECK (status <> 'Denied' OR denial_code IS NOT NULL),
  CONSTRAINT fk_cln_claim FOREIGN KEY (claim_id) REFERENCES claims (claim_id),
  CONSTRAINT fk_cln_charge FOREIGN KEY (charge_id) REFERENCES charges (charge_id)
);

CREATE TABLE IF NOT EXISTS claim_appeals (
  appeal_id INT NOT NULL AUTO_INCREMENT,
  claim_id INT NOT NULL,
  appeal_level INT NOT NULL DEFAULT 1,
  filed_on DATE NOT NULL,
  reason VARCHAR(500) NOT NULL,
  outcome ENUM('Pending','Overturned','Upheld','Withdrawn') NOT NULL DEFAULT 'Pending',
  decided_on DATE DEFAULT NULL,
  PRIMARY KEY (appeal_id),
  UNIQUE KEY uq_appeal_level (claim_id, appeal_level),
  CONSTRAINT chk_ap_decided CHECK (outcome = 'Pending' OR (decided_on IS NOT NULL AND decided_on >= filed_on)),
  CONSTRAINT fk_ap_claim FOREIGN KEY (claim_id) REFERENCES claims (claim_id)
);

-- --------------------------------------------------- Supplies and pharmacy

CREATE TABLE IF NOT EXISTS suppliers (
  supplier_id INT NOT NULL AUTO_INCREMENT,
  supplier_name VARCHAR(150) NOT NULL,
  phone VARCHAR(50) DEFAULT NULL,
  email VARCHAR(150) DEFAULT NULL,
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  PRIMARY KEY (supplier_id),
  UNIQUE KEY uq_supplier_name (supplier_name)
);

CREATE TABLE IF NOT EXISTS inventory_items (
  item_id INT NOT NULL AUTO_INCREMENT,
  sku VARCHAR(50) NOT NULL,
  item_name VARCHAR(150) NOT NULL,
  category ENUM('Medication','Surgical','Medical supply','Implant','Protective equipment','Laboratory') NOT NULL,
  medication_id INT DEFAULT NULL,
  unit_of_measure VARCHAR(30) NOT NULL DEFAULT 'each',
  reorder_level INT NOT NULL DEFAULT 0 COMMENT 'Reorder when a hospital has this many or fewer',
  PRIMARY KEY (item_id),
  UNIQUE KEY uq_sku (sku),
  CONSTRAINT chk_ii_medication CHECK ((category = 'Medication') = (medication_id IS NOT NULL)),
  CONSTRAINT fk_ii_medication FOREIGN KEY (medication_id) REFERENCES medications (medication_id)
);

CREATE TABLE IF NOT EXISTS inventory_stock (
  stock_id INT NOT NULL AUTO_INCREMENT,
  facility_id INT NOT NULL,
  item_id INT NOT NULL,
  lot_number VARCHAR(50) NOT NULL DEFAULT 'NONE',
  expiration_date DATE DEFAULT NULL,
  quantity_on_hand INT NOT NULL DEFAULT 0 COMMENT 'Changed only by inventory_transactions',
  PRIMARY KEY (stock_id),
  UNIQUE KEY uq_stock_lot (facility_id, item_id, lot_number),
  CONSTRAINT chk_stock_quantity CHECK (quantity_on_hand >= 0),
  CONSTRAINT fk_isk_facility FOREIGN KEY (facility_id) REFERENCES facilities (facility_id),
  CONSTRAINT fk_isk_item FOREIGN KEY (item_id) REFERENCES inventory_items (item_id)
);

CREATE TABLE IF NOT EXISTS medication_dispenses (
  dispense_id INT NOT NULL AUTO_INCREMENT,
  med_order_id INT DEFAULT NULL,
  prescription_id INT DEFAULT NULL,
  stock_id INT DEFAULT NULL COMMENT 'The lot it came from, which is then reduced',
  quantity INT NOT NULL,
  refill_number INT NOT NULL DEFAULT 0 COMMENT 'Set automatically for prescriptions; 0 is the first fill',
  dispensed_by_employee_id INT NOT NULL,
  dispensed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (dispense_id),
  UNIQUE KEY uq_refill (prescription_id, refill_number),
  CONSTRAINT chk_md_quantity CHECK (quantity > 0),
  CONSTRAINT chk_md_source CHECK ((med_order_id IS NULL) <> (prescription_id IS NULL)),
  CONSTRAINT fk_md_order FOREIGN KEY (med_order_id) REFERENCES medication_orders (med_order_id),
  CONSTRAINT fk_md_prescription FOREIGN KEY (prescription_id) REFERENCES prescriptions (prescription_id),
  CONSTRAINT fk_md_stock FOREIGN KEY (stock_id) REFERENCES inventory_stock (stock_id),
  CONSTRAINT fk_md_employee FOREIGN KEY (dispensed_by_employee_id) REFERENCES employees (employee_id)
);

CREATE TABLE IF NOT EXISTS purchase_orders (
  purchase_order_id INT NOT NULL AUTO_INCREMENT,
  po_number VARCHAR(50) NOT NULL,
  supplier_id INT NOT NULL,
  facility_id INT NOT NULL,
  ordered_by_employee_id INT DEFAULT NULL,
  ordered_on DATE NOT NULL,
  status ENUM('Draft','Ordered','Partly Received','Received','Cancelled') NOT NULL DEFAULT 'Draft',
  PRIMARY KEY (purchase_order_id),
  UNIQUE KEY uq_po_number (po_number),
  CONSTRAINT fk_po_supplier FOREIGN KEY (supplier_id) REFERENCES suppliers (supplier_id),
  CONSTRAINT fk_po_facility FOREIGN KEY (facility_id) REFERENCES facilities (facility_id),
  CONSTRAINT fk_po_employee FOREIGN KEY (ordered_by_employee_id) REFERENCES employees (employee_id)
);

CREATE TABLE IF NOT EXISTS purchase_order_items (
  po_item_id INT NOT NULL AUTO_INCREMENT,
  purchase_order_id INT NOT NULL,
  item_id INT NOT NULL,
  quantity_ordered INT NOT NULL,
  quantity_received INT NOT NULL DEFAULT 0,
  unit_cost DECIMAL(10,2) NOT NULL,
  PRIMARY KEY (po_item_id),
  UNIQUE KEY uq_po_item (purchase_order_id, item_id),
  CONSTRAINT chk_poi_quantity CHECK (quantity_ordered > 0 AND quantity_received BETWEEN 0 AND quantity_ordered AND unit_cost >= 0),
  CONSTRAINT fk_poi_order FOREIGN KEY (purchase_order_id) REFERENCES purchase_orders (purchase_order_id),
  CONSTRAINT fk_poi_item FOREIGN KEY (item_id) REFERENCES inventory_items (item_id)
);

CREATE TABLE IF NOT EXISTS inventory_transactions (
  transaction_id INT NOT NULL AUTO_INCREMENT,
  stock_id INT NOT NULL,
  transaction_type ENUM('Receipt','Use','Dispense','Adjustment','Waste') NOT NULL,
  quantity_change INT NOT NULL COMMENT 'Positive adds stock, negative removes it',
  dispense_id INT DEFAULT NULL,
  surgical_case_id INT DEFAULT NULL,
  po_item_id INT DEFAULT NULL,
  performed_by_employee_id INT DEFAULT NULL,
  performed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  notes VARCHAR(255) DEFAULT NULL,
  PRIMARY KEY (transaction_id),
  CONSTRAINT chk_it_direction CHECK (quantity_change <> 0 AND (transaction_type <> 'Receipt' OR quantity_change > 0)
      AND (transaction_type NOT IN ('Use','Dispense','Waste') OR quantity_change < 0)),
  CONSTRAINT fk_it_stock FOREIGN KEY (stock_id) REFERENCES inventory_stock (stock_id),
  CONSTRAINT fk_it_dispense FOREIGN KEY (dispense_id) REFERENCES medication_dispenses (dispense_id),
  CONSTRAINT fk_it_case FOREIGN KEY (surgical_case_id) REFERENCES surgical_cases (surgical_case_id),
  CONSTRAINT fk_it_po_item FOREIGN KEY (po_item_id) REFERENCES purchase_order_items (po_item_id),
  CONSTRAINT fk_it_employee FOREIGN KEY (performed_by_employee_id) REFERENCES employees (employee_id)
);

-- -------------------------------------------------------------- Blood bank

CREATE TABLE IF NOT EXISTS patient_blood_types (
  patient_id INT NOT NULL,
  abo_group ENUM('A','B','AB','O') NOT NULL,
  rh_factor ENUM('Positive','Negative') NOT NULL,
  antibodies VARCHAR(255) DEFAULT NULL,
  confirmed_at DATETIME NOT NULL,
  PRIMARY KEY (patient_id),
  CONSTRAINT fk_bt_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id)
);

CREATE TABLE IF NOT EXISTS blood_units (
  blood_unit_id INT NOT NULL AUTO_INCREMENT,
  unit_number VARCHAR(50) NOT NULL,
  facility_id INT NOT NULL,
  component ENUM('Red cells','Plasma','Platelets') NOT NULL,
  abo_group ENUM('A','B','AB','O') NOT NULL,
  rh_factor ENUM('Positive','Negative') NOT NULL,
  collected_on DATE NOT NULL,
  expires_at DATETIME NOT NULL,
  status ENUM('Available','Transfused','Discarded') NOT NULL DEFAULT 'Available',
  PRIMARY KEY (blood_unit_id),
  UNIQUE KEY uq_blood_unit (unit_number),
  KEY idx_bu_search (status, component, abo_group, rh_factor, expires_at),
  CONSTRAINT chk_bu_dates CHECK (expires_at > collected_on),
  CONSTRAINT fk_bu_facility FOREIGN KEY (facility_id) REFERENCES facilities (facility_id)
);

CREATE TABLE IF NOT EXISTS transfusions (
  transfusion_id INT NOT NULL AUTO_INCREMENT,
  encounter_id INT NOT NULL,
  blood_unit_id INT NOT NULL,
  ordered_by_provider_id INT NOT NULL,
  crossmatch_result ENUM('Compatible','Emergency release','Not required') NOT NULL,
  administered_by_employee_id INT NOT NULL,
  verified_by_employee_id INT NOT NULL,
  started_at DATETIME NOT NULL,
  ended_at DATETIME DEFAULT NULL,
  reaction VARCHAR(255) DEFAULT NULL,
  PRIMARY KEY (transfusion_id),
  UNIQUE KEY uq_transfusion_unit (blood_unit_id),
  CONSTRAINT chk_tr_two_people CHECK (administered_by_employee_id <> verified_by_employee_id),
  CONSTRAINT chk_tr_dates CHECK (ended_at IS NULL OR ended_at >= started_at),
  CONSTRAINT fk_tr_encounter FOREIGN KEY (encounter_id) REFERENCES encounters (encounter_id),
  CONSTRAINT fk_tr_unit FOREIGN KEY (blood_unit_id) REFERENCES blood_units (blood_unit_id),
  CONSTRAINT fk_tr_provider FOREIGN KEY (ordered_by_provider_id) REFERENCES providers (provider_id),
  CONSTRAINT fk_tr_admin FOREIGN KEY (administered_by_employee_id) REFERENCES employees (employee_id),
  CONSTRAINT fk_tr_verify FOREIGN KEY (verified_by_employee_id) REFERENCES employees (employee_id)
);

-- ---------------------------------------------------------------- Genetics

CREATE TABLE IF NOT EXISTS genetic_test_orders (
  genetic_order_id INT NOT NULL AUTO_INCREMENT,
  encounter_id INT NOT NULL,
  ordered_by_provider_id INT NOT NULL,
  test_name VARCHAR(150) NOT NULL,
  performing_lab VARCHAR(150) DEFAULT NULL,
  status ENUM('Ordered','In Lab','Reported','Cancelled') NOT NULL DEFAULT 'Ordered',
  ordered_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (genetic_order_id),
  CONSTRAINT fk_gt_encounter FOREIGN KEY (encounter_id) REFERENCES encounters (encounter_id),
  CONSTRAINT fk_gt_provider FOREIGN KEY (ordered_by_provider_id) REFERENCES providers (provider_id)
);

CREATE TABLE IF NOT EXISTS patient_genetic_results (
  genetic_result_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  genetic_order_id INT DEFAULT NULL,
  gene VARCHAR(30) NOT NULL,
  genotype VARCHAR(100) DEFAULT NULL COMMENT 'Such as *4/*4',
  phenotype VARCHAR(100) NOT NULL COMMENT 'Such as Poor metabolizer',
  reported_on DATE NOT NULL,
  PRIMARY KEY (genetic_result_id),
  UNIQUE KEY uq_patient_gene (patient_id, gene),
  CONSTRAINT fk_gr_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_gr_order FOREIGN KEY (genetic_order_id) REFERENCES genetic_test_orders (genetic_order_id)
);

CREATE TABLE IF NOT EXISTS drug_gene_rules (
  drug_gene_rule_id INT NOT NULL AUTO_INCREMENT,
  gene VARCHAR(30) NOT NULL,
  phenotype VARCHAR(100) NOT NULL,
  medication_id INT NOT NULL,
  severity ENUM('Contraindicated','Major','Moderate','Minor') NOT NULL,
  recommendation VARCHAR(255) NOT NULL,
  PRIMARY KEY (drug_gene_rule_id),
  UNIQUE KEY uq_drug_gene (gene, phenotype, medication_id),
  CONSTRAINT fk_dg_medication FOREIGN KEY (medication_id) REFERENCES medications (medication_id)
);

-- ---------------------------------------------------------------- Research

CREATE TABLE IF NOT EXISTS research_studies (
  study_id INT NOT NULL AUTO_INCREMENT,
  protocol_number VARCHAR(50) NOT NULL,
  title VARCHAR(255) NOT NULL,
  phase ENUM('Observational','Phase 1','Phase 2','Phase 3','Phase 4') NOT NULL,
  principal_investigator_id INT NOT NULL,
  sponsor VARCHAR(150) DEFAULT NULL,
  irb_approved_on DATE DEFAULT NULL COMMENT 'Ethics board approval',
  irb_expires_on DATE DEFAULT NULL,
  target_enrollment INT NOT NULL,
  status ENUM('Draft','Recruiting','Closed to enrollment','Completed','Terminated') NOT NULL DEFAULT 'Draft',
  PRIMARY KEY (study_id),
  UNIQUE KEY uq_protocol (protocol_number),
  CONSTRAINT chk_rs_values CHECK (target_enrollment > 0
      AND (status <> 'Recruiting' OR (irb_approved_on IS NOT NULL AND irb_expires_on IS NOT NULL AND irb_expires_on > irb_approved_on))),
  CONSTRAINT fk_rs_investigator FOREIGN KEY (principal_investigator_id) REFERENCES providers (provider_id)
);

CREATE TABLE IF NOT EXISTS study_enrollments (
  enrollment_id INT NOT NULL AUTO_INCREMENT,
  study_id INT NOT NULL,
  patient_id INT NOT NULL,
  consent_id INT NOT NULL,
  subject_code VARCHAR(50) NOT NULL COMMENT 'Used in research data instead of the name',
  study_arm VARCHAR(100) DEFAULT NULL,
  enrolled_on DATE NOT NULL,
  status ENUM('Enrolled','Completed','Withdrawn') NOT NULL DEFAULT 'Enrolled',
  ended_on DATE DEFAULT NULL,
  withdrawal_reason VARCHAR(255) DEFAULT NULL,
  PRIMARY KEY (enrollment_id),
  UNIQUE KEY uq_study_patient (study_id, patient_id),
  UNIQUE KEY uq_subject_code (study_id, subject_code),
  CONSTRAINT chk_se_ended CHECK (status = 'Enrolled' OR (ended_on IS NOT NULL AND ended_on >= enrolled_on)),
  CONSTRAINT fk_se_study FOREIGN KEY (study_id) REFERENCES research_studies (study_id),
  CONSTRAINT fk_se_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_se_consent FOREIGN KEY (consent_id, patient_id) REFERENCES patient_consents (consent_id, patient_id)
);

CREATE TABLE IF NOT EXISTS study_visits (
  study_visit_id INT NOT NULL AUTO_INCREMENT,
  enrollment_id INT NOT NULL,
  visit_name VARCHAR(100) NOT NULL,
  scheduled_on DATE NOT NULL,
  completed_on DATE DEFAULT NULL,
  notes VARCHAR(500) DEFAULT NULL,
  PRIMARY KEY (study_visit_id),
  UNIQUE KEY uq_study_visit (enrollment_id, visit_name),
  CONSTRAINT fk_sv_enrollment FOREIGN KEY (enrollment_id) REFERENCES study_enrollments (enrollment_id)
);

-- --------------------------------------------- Access, privacy and quality

CREATE TABLE IF NOT EXISTS appointment_waitlist (
  waitlist_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  provider_id INT DEFAULT NULL,
  department_id INT NOT NULL,
  priority ENUM('Routine','Urgent') NOT NULL DEFAULT 'Routine',
  earliest_date DATE NOT NULL,
  latest_date DATE DEFAULT NULL,
  status ENUM('Waiting','Offered','Booked','Removed') NOT NULL DEFAULT 'Waiting',
  appointment_id INT DEFAULT NULL,
  added_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (waitlist_id),
  KEY idx_aw_queue (department_id, status, priority, added_at),
  CONSTRAINT chk_aw_values CHECK ((latest_date IS NULL OR latest_date >= earliest_date) AND (status <> 'Booked' OR appointment_id IS NOT NULL)),
  CONSTRAINT fk_aw_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_aw_provider FOREIGN KEY (provider_id) REFERENCES providers (provider_id),
  CONSTRAINT fk_aw_department FOREIGN KEY (department_id) REFERENCES departments (department_id),
  CONSTRAINT fk_aw_appointment FOREIGN KEY (appointment_id) REFERENCES appointments (appointment_id)
);

CREATE TABLE IF NOT EXISTS telehealth_sessions (
  telehealth_session_id INT NOT NULL AUTO_INCREMENT,
  appointment_id INT NOT NULL,
  platform VARCHAR(100) NOT NULL,
  patient_state VARCHAR(50) DEFAULT NULL COMMENT 'Where the patient is, which decides the license needed',
  started_at DATETIME DEFAULT NULL,
  ended_at DATETIME DEFAULT NULL,
  outcome ENUM('Scheduled','Completed','Technical failure','No show') NOT NULL DEFAULT 'Scheduled',
  PRIMARY KEY (telehealth_session_id),
  UNIQUE KEY uq_telehealth_appointment (appointment_id),
  CONSTRAINT chk_ts_dates CHECK (ended_at IS NULL OR (started_at IS NOT NULL AND ended_at >= started_at)),
  CONSTRAINT fk_ts_appointment FOREIGN KEY (appointment_id) REFERENCES appointments (appointment_id)
);

CREATE TABLE IF NOT EXISTS patient_messages (
  message_id INT NOT NULL AUTO_INCREMENT,
  patient_id INT NOT NULL,
  provider_id INT NOT NULL,
  sent_by ENUM('Patient','Provider') NOT NULL,
  reply_to_message_id INT DEFAULT NULL,
  subject VARCHAR(150) DEFAULT NULL,
  body TEXT NOT NULL,
  sent_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  read_at DATETIME DEFAULT NULL,
  PRIMARY KEY (message_id),
  KEY idx_pm_inbox (provider_id, read_at),
  CONSTRAINT fk_pm_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_pm_provider FOREIGN KEY (provider_id) REFERENCES providers (provider_id),
  CONSTRAINT fk_pm_reply FOREIGN KEY (reply_to_message_id) REFERENCES patient_messages (message_id)
);

CREATE TABLE IF NOT EXISTS safety_events (
  safety_event_id INT NOT NULL AUTO_INCREMENT,
  facility_id INT NOT NULL,
  patient_id INT DEFAULT NULL,
  encounter_id INT DEFAULT NULL,
  event_type ENUM('Fall','Medication error','Infection','Wrong site','Equipment failure','Pressure injury','Near miss','Other') NOT NULL,
  harm_level ENUM('None','Mild','Moderate','Severe','Death') NOT NULL,
  description TEXT NOT NULL,
  occurred_at DATETIME NOT NULL,
  reported_by_employee_id INT DEFAULT NULL COMMENT 'NULL for an anonymous report',
  status ENUM('Reported','Under Review','Closed') NOT NULL DEFAULT 'Reported',
  corrective_action TEXT,
  PRIMARY KEY (safety_event_id),
  CONSTRAINT chk_sfe_closed CHECK (status <> 'Closed' OR corrective_action IS NOT NULL),
  CONSTRAINT chk_sfe_encounter CHECK (encounter_id IS NULL OR patient_id IS NOT NULL),
  CONSTRAINT fk_sfe_facility FOREIGN KEY (facility_id) REFERENCES facilities (facility_id),
  CONSTRAINT fk_sfe_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id),
  CONSTRAINT fk_sfe_encounter FOREIGN KEY (encounter_id, patient_id) REFERENCES encounters (encounter_id, patient_id),
  CONSTRAINT fk_sfe_employee FOREIGN KEY (reported_by_employee_id) REFERENCES employees (employee_id)
);

CREATE TABLE IF NOT EXISTS chart_access_logs (
  chart_access_id BIGINT NOT NULL AUTO_INCREMENT,
  user_id INT NOT NULL,
  patient_id INT NOT NULL,
  accessed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  section_viewed VARCHAR(100) DEFAULT NULL,
  is_emergency_access TINYINT(1) NOT NULL DEFAULT 0 COMMENT 'Opened without the usual permission',
  reason VARCHAR(255) DEFAULT NULL,
  PRIMARY KEY (chart_access_id),
  KEY idx_ca_patient (patient_id, accessed_at),
  KEY idx_ca_user (user_id, accessed_at),
  CONSTRAINT chk_ca_reason CHECK (is_emergency_access = 0 OR reason IS NOT NULL),
  CONSTRAINT fk_ca_user FOREIGN KEY (user_id) REFERENCES users (user_id),
  CONSTRAINT fk_ca_patient FOREIGN KEY (patient_id) REFERENCES patients (patient_id)
);

-- --------------------------------------------------------- Reference data

UPDATE lab_tests t JOIN (
  SELECT 'White Blood Cell Count' AS n, '6690-2' AS c UNION ALL SELECT 'Red Blood Cell Count','789-8'
  UNION ALL SELECT 'Complete Blood Count','58410-2' UNION ALL SELECT 'Hemoglobin','718-7'
  UNION ALL SELECT 'Hematocrit','4544-3' UNION ALL SELECT 'Platelet Count','777-3'
  UNION ALL SELECT 'Mean Corpuscular Volume','787-2' UNION ALL SELECT 'Mean Corpuscular Hemoglobin','785-6'
  UNION ALL SELECT 'Mean Corpuscular Hemoglobin Concentration','786-4' UNION ALL SELECT 'Red Cell Distribution Width','788-0'
  UNION ALL SELECT 'Neutrophils','770-8' UNION ALL SELECT 'Lymphocytes','736-9' UNION ALL SELECT 'Monocytes','5905-5'
  UNION ALL SELECT 'Eosinophils','713-8' UNION ALL SELECT 'Basophils','706-2'
  UNION ALL SELECT 'Glucose','2345-7' UNION ALL SELECT 'Hemoglobin A1C','4548-4' UNION ALL SELECT 'Blood Urea Nitrogen','3094-0'
  UNION ALL SELECT 'Creatinine','2160-0' UNION ALL SELECT 'Sodium','2951-2' UNION ALL SELECT 'Potassium','2823-3'
  UNION ALL SELECT 'Chloride','2075-0' UNION ALL SELECT 'Carbon Dioxide','2028-9' UNION ALL SELECT 'Calcium','17861-6'
  UNION ALL SELECT 'Albumin','1751-7' UNION ALL SELECT 'Total Protein','2885-2' UNION ALL SELECT 'AST','1920-8'
  UNION ALL SELECT 'ALT','1742-6' UNION ALL SELECT 'Alkaline Phosphatase','6768-6' UNION ALL SELECT 'Total Bilirubin','1975-2'
  UNION ALL SELECT 'Prothrombin Time','5902-2' UNION ALL SELECT 'INR','6301-6'
  UNION ALL SELECT 'Total Cholesterol','2093-3' UNION ALL SELECT 'HDL Cholesterol','2085-9' UNION ALL SELECT 'LDL Cholesterol','13457-7'
  UNION ALL SELECT 'Triglycerides','2571-8' UNION ALL SELECT 'TSH','3016-3' UNION ALL SELECT 'Troponin I','10839-9'
  UNION ALL SELECT 'C-Reactive Protein','1988-5'
) x ON x.n = t.test_name
SET t.loinc_code = x.c WHERE t.loinc_code IS NULL;

UPDATE medications m JOIN (
  SELECT 'Acetaminophen' AS n, '161' AS c UNION ALL SELECT 'Ibuprofen','5640' UNION ALL SELECT 'Naproxen','7258'
  UNION ALL SELECT 'Morphine','7052' UNION ALL SELECT 'Hydromorphone','3423' UNION ALL SELECT 'Oxycodone','7804'
  UNION ALL SELECT 'Aspirin','1191' UNION ALL SELECT 'Lisinopril','29046' UNION ALL SELECT 'Losartan','52175'
  UNION ALL SELECT 'Amlodipine','17767' UNION ALL SELECT 'Metoprolol','6918' UNION ALL SELECT 'Atorvastatin','83367'
  UNION ALL SELECT 'Nitroglycerin','4917' UNION ALL SELECT 'Metformin','6809' UNION ALL SELECT 'Insulin Glargine','274783'
  UNION ALL SELECT 'Insulin Lispro','86009' UNION ALL SELECT 'Glipizide','4821' UNION ALL SELECT 'Albuterol','435'
  UNION ALL SELECT 'Prednisone','8640' UNION ALL SELECT 'Omeprazole','7646' UNION ALL SELECT 'Pantoprazole','40790'
  UNION ALL SELECT 'Ondansetron','26225' UNION ALL SELECT 'Amoxicillin','723' UNION ALL SELECT 'Azithromycin','18631'
  UNION ALL SELECT 'Ciprofloxacin','2551' UNION ALL SELECT 'Ceftriaxone','2193' UNION ALL SELECT 'Vancomycin','11124'
  UNION ALL SELECT 'Doxycycline','3640' UNION ALL SELECT 'Sertraline','36437' UNION ALL SELECT 'Fluoxetine','4493'
  UNION ALL SELECT 'Diazepam','3322' UNION ALL SELECT 'Lorazepam','6470' UNION ALL SELECT 'Gabapentin','25480'
  UNION ALL SELECT 'Levothyroxine','10582' UNION ALL SELECT 'Heparin','5224' UNION ALL SELECT 'Warfarin','11289'
  UNION ALL SELECT 'Enoxaparin','67108' UNION ALL SELECT 'Potassium Chloride','8591' UNION ALL SELECT 'Epinephrine','3992'
  UNION ALL SELECT 'Naloxone','7242' UNION ALL SELECT 'Furosemide','4603' UNION ALL SELECT 'Spironolactone','9997'
  UNION ALL SELECT 'Allopurinol','519' UNION ALL SELECT 'Tamsulosin','77492' UNION ALL SELECT 'Sildenafil','136411'
  UNION ALL SELECT 'Sumatriptan','37418' UNION ALL SELECT 'Clopidogrel','32968' UNION ALL SELECT 'Meclizine','6676'
  UNION ALL SELECT 'Levetiracetam','114477'
) x ON x.n = m.med_name
SET m.rxnorm_code = x.c WHERE m.rxnorm_code IS NULL;

UPDATE medications SET is_controlled = 1
WHERE med_name IN ('Morphine','Hydromorphone','Oxycodone','Diazepam','Lorazepam');
UPDATE medications SET requires_witness = 1
WHERE med_name IN ('Morphine','Hydromorphone','Insulin Glargine','Insulin Lispro','Heparin','Potassium Chloride');

INSERT IGNORE INTO drug_interactions (medication_a_id, medication_b_id, severity, effect)
SELECT LEAST(a.medication_id, b.medication_id), GREATEST(a.medication_id, b.medication_id), x.severity, x.effect
FROM (
  SELECT 'Sildenafil' AS a, 'Nitroglycerin' AS b, 'Contraindicated' AS severity, 'Dangerous drop in blood pressure' AS effect
  UNION ALL SELECT 'Warfarin','Aspirin','Major','Higher risk of serious bleeding'
  UNION ALL SELECT 'Warfarin','Ibuprofen','Major','Higher risk of serious bleeding'
  UNION ALL SELECT 'Warfarin','Naproxen','Major','Higher risk of serious bleeding'
  UNION ALL SELECT 'Warfarin','Ciprofloxacin','Major','Raises warfarin effect; check INR closely'
  UNION ALL SELECT 'Warfarin','Heparin','Major','Two blood thinners; use together only when planned'
  UNION ALL SELECT 'Warfarin','Enoxaparin','Major','Two blood thinners; use together only when planned'
  UNION ALL SELECT 'Warfarin','Azithromycin','Moderate','May raise warfarin effect; check INR'
  UNION ALL SELECT 'Heparin','Enoxaparin','Major','Two blood thinners; higher risk of serious bleeding'
  UNION ALL SELECT 'Morphine','Lorazepam','Major','Can cause dangerous slowing of breathing'
  UNION ALL SELECT 'Morphine','Diazepam','Major','Can cause dangerous slowing of breathing'
  UNION ALL SELECT 'Hydromorphone','Lorazepam','Major','Can cause dangerous slowing of breathing'
  UNION ALL SELECT 'Hydromorphone','Diazepam','Major','Can cause dangerous slowing of breathing'
  UNION ALL SELECT 'Oxycodone','Lorazepam','Major','Can cause dangerous slowing of breathing'
  UNION ALL SELECT 'Oxycodone','Diazepam','Major','Can cause dangerous slowing of breathing'
  UNION ALL SELECT 'Spironolactone','Potassium Chloride','Major','Can raise potassium to a dangerous level'
  UNION ALL SELECT 'Spironolactone','Lisinopril','Major','Can raise potassium to a dangerous level'
  UNION ALL SELECT 'Lisinopril','Losartan','Major','Kidney injury and high potassium'
  UNION ALL SELECT 'Lisinopril','Potassium Chloride','Moderate','May raise potassium; monitor'
  UNION ALL SELECT 'Losartan','Potassium Chloride','Moderate','May raise potassium; monitor'
  UNION ALL SELECT 'Sertraline','Fluoxetine','Major','Risk of serotonin syndrome'
  UNION ALL SELECT 'Aspirin','Ibuprofen','Moderate','Ibuprofen can weaken the heart protection of aspirin'
) x JOIN medications a ON a.med_name = x.a JOIN medications b ON b.med_name = x.b;

INSERT IGNORE INTO allergy_medication_rules (allergy_id, medication_id, match_type, severity)
SELECT a.allergy_id, m.medication_id, x.match_type, x.severity
FROM (
  SELECT 'Penicillin' AS a, 'Amoxicillin' AS m, 'Same class' AS match_type, 'Contraindicated' AS severity
  UNION ALL SELECT 'Amoxicillin','Amoxicillin','Same drug','Contraindicated'
  UNION ALL SELECT 'Penicillin','Ceftriaxone','Possible cross-reaction','Moderate'
  UNION ALL SELECT 'Amoxicillin','Ceftriaxone','Possible cross-reaction','Moderate'
  UNION ALL SELECT 'Aspirin','Aspirin','Same drug','Contraindicated'
  UNION ALL SELECT 'Aspirin','Ibuprofen','Same class','Major'
  UNION ALL SELECT 'Aspirin','Naproxen','Same class','Major'
  UNION ALL SELECT 'Ibuprofen','Ibuprofen','Same drug','Contraindicated'
  UNION ALL SELECT 'Ibuprofen','Naproxen','Same class','Major'
  UNION ALL SELECT 'Ibuprofen','Aspirin','Same class','Major'
  UNION ALL SELECT 'Morphine','Morphine','Same drug','Contraindicated'
  UNION ALL SELECT 'Morphine','Hydromorphone','Same class','Major'
  UNION ALL SELECT 'Morphine','Oxycodone','Same class','Major'
  UNION ALL SELECT 'Codeine','Morphine','Same class','Major'
  UNION ALL SELECT 'Codeine','Hydromorphone','Same class','Major'
  UNION ALL SELECT 'Codeine','Oxycodone','Same class','Major'
  UNION ALL SELECT 'Insulin','Insulin Glargine','Same class','Contraindicated'
  UNION ALL SELECT 'Insulin','Insulin Lispro','Same class','Contraindicated'
) x JOIN allergies a ON a.allergen_name = x.a JOIN medications m ON m.med_name = x.m;

INSERT IGNORE INTO drug_gene_rules (gene, phenotype, medication_id, severity, recommendation)
SELECT x.gene, x.phenotype, m.medication_id, x.severity, x.recommendation
FROM (
  SELECT 'HLA-B*58:01' AS gene, 'Positive' AS phenotype, 'Allopurinol' AS m, 'Contraindicated' AS severity,
         'High risk of a severe skin reaction. Choose another drug.' AS recommendation
  UNION ALL SELECT 'CYP2C9','Poor metabolizer','Warfarin','Major','Clears warfarin slowly. Use a much lower dose or another drug.'
  UNION ALL SELECT 'CYP2C9','Poor metabolizer','Ibuprofen','Moderate','Clears ibuprofen slowly. Start with a lower dose.'
  UNION ALL SELECT 'SLCO1B1','Poor function','Atorvastatin','Moderate','Higher risk of muscle damage. Start with a low dose.'
  UNION ALL SELECT 'CYP2C19','Poor metabolizer','Sertraline','Moderate','Clears sertraline slowly. Consider a lower dose or another drug.'
  UNION ALL SELECT 'CYP2C19','Ultrarapid metabolizer','Omeprazole','Moderate','Drug may not work well. Consider a higher dose.'
  UNION ALL SELECT 'CYP2C19','Ultrarapid metabolizer','Pantoprazole','Moderate','Drug may not work well. Consider a higher dose.'
  UNION ALL SELECT 'CYP2D6','Ultrarapid metabolizer','Ondansetron','Moderate','Drug may not work. Consider another anti-nausea drug.'
  UNION ALL SELECT 'CYP2D6','Poor metabolizer','Metoprolol','Moderate','Clears metoprolol slowly. Watch for a slow heart rate.'
) x JOIN medications m ON m.med_name = x.m;

INSERT IGNORE INTO vaccines (cvx_code, vaccine_name) VALUES
('03','MMR (measles, mumps, rubella)'),('08','Hepatitis B, child'),('10','Polio, inactivated'),
('20','DTaP (diphtheria, tetanus, pertussis), child'),('21','Varicella (chickenpox)'),
('43','Hepatitis B, adult'),('115','Tdap (tetanus, diphtheria, pertussis)'),
('140','Influenza, injectable, preservative free'),('165','HPV, 9-valent'),
('187','Zoster (shingles), recombinant'),('216','Pneumococcal conjugate, 20-valent');

INSERT IGNORE INTO imaging_procedures (cpt_code, procedure_name, modality, uses_contrast) VALUES
('71045','Chest X-ray, one view','X-ray',0),('73562','Knee X-ray, three views','X-ray',0),
('72100','Lower back X-ray','X-ray',0),('70450','CT head without contrast','CT',0),
('71250','CT chest without contrast','CT',0),('71260','CT chest with contrast','CT',1),
('74177','CT abdomen and pelvis with contrast','CT',1),('70496','CT angiography, head','CT',1),
('70551','MRI brain without contrast','MRI',0),('70553','MRI brain without and with contrast','MRI',1),
('72148','MRI lower back without contrast','MRI',0),('76700','Ultrasound, abdomen','Ultrasound',0),
('93306','Echocardiogram','Ultrasound',0),('77067','Screening mammogram, both sides','Mammography',0);

INSERT IGNORE INTO note_types (note_type_name) VALUES ('Pathology'),('Anesthesia'),('Research');

INSERT IGNORE INTO permissions (permission_name) VALUES
('administer_medications'),('override_clinical_alerts'),('order_imaging'),('perform_imaging'),('read_imaging'),
('manage_surgery_schedule'),('assign_beds'),('manage_inventory'),('manage_blood_bank'),('manage_facilities'),
('order_genetic_tests'),('view_genetic_results'),('manage_research'),('manage_prior_authorizations'),
('manage_fee_schedules'),('report_safety_events'),('review_safety_events'),('view_chart_access_logs'),
('send_patient_messages');

INSERT IGNORE INTO role_permissions (role_id, permission_id)
SELECT r.role_id, p.permission_id
FROM (
  SELECT 'Nurse' AS r, 'administer_medications' AS p UNION ALL SELECT 'Nurse','assign_beds'
  UNION ALL SELECT 'Nurse','report_safety_events' UNION ALL SELECT 'Nurse','send_patient_messages'
  UNION ALL SELECT 'Physician','override_clinical_alerts' UNION ALL SELECT 'Physician','order_imaging'
  UNION ALL SELECT 'Physician','order_genetic_tests' UNION ALL SELECT 'Physician','view_genetic_results'
  UNION ALL SELECT 'Physician','report_safety_events' UNION ALL SELECT 'Physician','send_patient_messages'
  UNION ALL SELECT 'Nurse Practitioner','administer_medications' UNION ALL SELECT 'Nurse Practitioner','override_clinical_alerts'
  UNION ALL SELECT 'Nurse Practitioner','order_imaging' UNION ALL SELECT 'Nurse Practitioner','send_patient_messages'
  UNION ALL SELECT 'Physician Assistant','order_imaging' UNION ALL SELECT 'Physician Assistant','override_clinical_alerts'
  UNION ALL SELECT 'Surgeon','manage_surgery_schedule' UNION ALL SELECT 'Surgeon','override_clinical_alerts'
  UNION ALL SELECT 'Surgeon','order_imaging' UNION ALL SELECT 'Surgeon','report_safety_events'
  UNION ALL SELECT 'Radiology Technician','perform_imaging' UNION ALL SELECT 'Pharmacist','manage_inventory'
  UNION ALL SELECT 'Pharmacist','report_safety_events' UNION ALL SELECT 'Lab Technician','manage_blood_bank'
  UNION ALL SELECT 'Research Staff','manage_research' UNION ALL SELECT 'Insurance Coordinator','manage_prior_authorizations'
  UNION ALL SELECT 'Billing Specialist','manage_fee_schedules' UNION ALL SELECT 'Compliance Officer','view_chart_access_logs'
  UNION ALL SELECT 'Compliance Officer','review_safety_events' UNION ALL SELECT 'Hospital Administrator','manage_facilities'
  UNION ALL SELECT 'Hospital Administrator','review_safety_events'
) x JOIN roles r ON r.role_name = x.r JOIN permissions p ON p.permission_name = x.p;
INSERT IGNORE INTO role_permissions (role_id, permission_id)
SELECT r.role_id, p.permission_id FROM roles r CROSS JOIN permissions p
WHERE r.role_name = 'Super Admin' AND p.permission_name IN
('administer_medications','override_clinical_alerts','order_imaging','perform_imaging','read_imaging',
 'manage_surgery_schedule','assign_beds','manage_inventory','manage_blood_bank','manage_facilities',
 'order_genetic_tests','view_genetic_results','manage_research','manage_prior_authorizations',
 'manage_fee_schedules','report_safety_events','review_safety_events','view_chart_access_logs','send_patient_messages');

-- ------------------------------------------------- Views used by the rules

-- Everything a patient is taking now: hospital orders, prescriptions and home medicines.
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_patient_active_medications AS
SELECT e.patient_id, 'Order' AS source, mo.med_order_id AS source_id, mo.medication_id, m.med_name, mo.dose, mo.frequency
FROM medication_orders mo
JOIN encounters e ON e.encounter_id = mo.encounter_id
JOIN medications m ON m.medication_id = mo.medication_id
WHERE mo.status = 'Active' AND e.deleted_at IS NULL AND (mo.end_datetime IS NULL OR mo.end_datetime >= NOW())
UNION ALL
SELECT p.patient_id, 'Prescription', p.prescription_id, p.medication_id, m.med_name, p.dose, p.frequency
FROM prescriptions p JOIN medications m ON m.medication_id = p.medication_id
WHERE p.status = 'Active' AND (p.end_date IS NULL OR p.end_date >= CURDATE())
UNION ALL
SELECT h.patient_id, 'Home', h.home_medication_id, h.medication_id, m.med_name, h.dose, h.frequency
FROM patient_home_medications h JOIN medications m ON m.medication_id = h.medication_id
WHERE h.stopped_on IS NULL OR h.stopped_on > CURDATE();

-- ------------------------------------------------ Functions and procedures

DROP FUNCTION IF EXISTS fn_blood_compatible;
DROP FUNCTION IF EXISTS fn_contract_price;
DROP PROCEDURE IF EXISTS sp_check_medication_safety;
DROP PROCEDURE IF EXISTS sp_check_imaging_safety;
DROP PROCEDURE IF EXISTS sp_recheck_patient_medications;
DROP PROCEDURE IF EXISTS sp_recheck_all_medications;
DROP PROCEDURE IF EXISTS sp_require_no_blocking_alerts;
DROP PROCEDURE IF EXISTS sp_check_dose;
DROP PROCEDURE IF EXISTS sp_check_surgical_case;
DROP PROCEDURE IF EXISTS sp_build_claim_lines;
DROP PROCEDURE IF EXISTS sp_override_alert;
DROP PROCEDURE IF EXISTS sp_assign_bed;
DROP PROCEDURE IF EXISTS sp_receive_purchase_item;
DROP PROCEDURE IF EXISTS sp_find_compatible_blood;

DELIMITER ;;
-- Basic ABO and Rh matching. Antibodies and crossmatching are not covered.
CREATE FUNCTION fn_blood_compatible(p_component VARCHAR(20), p_donor_abo VARCHAR(2), p_donor_rh VARCHAR(10),
                                    p_patient_abo VARCHAR(2), p_patient_rh VARCHAR(10))
RETURNS TINYINT DETERMINISTIC NO SQL
RETURN CASE p_component
    WHEN 'Red cells' THEN (p_donor_abo = 'O' OR p_patient_abo = 'AB' OR p_donor_abo = p_patient_abo)
                          AND (p_donor_rh = 'Negative' OR p_patient_rh = 'Positive')
    WHEN 'Plasma' THEN (p_donor_abo = 'AB' OR p_patient_abo = 'O' OR p_donor_abo = p_patient_abo)
    WHEN 'Platelets' THEN (p_donor_rh = 'Negative' OR p_patient_rh = 'Positive')
    ELSE 0 END;;

-- The price agreed with an insurer for a service, or NULL when there is none.
CREATE FUNCTION fn_contract_price(p_insurance_id INT, p_code VARCHAR(50), p_date DATE)
RETURNS DECIMAL(10,2) READS SQL DATA
RETURN (SELECT i.price FROM fee_schedules s JOIN fee_schedule_items i ON i.fee_schedule_id = s.fee_schedule_id
        WHERE s.insurance_id = p_insurance_id AND i.code = p_code
          AND s.effective_from <= p_date AND (s.effective_to IS NULL OR s.effective_to >= p_date)
        ORDER BY s.effective_from DESC, s.fee_schedule_id DESC LIMIT 1);;

-- Raises alerts for one order or one prescription. Pass the other as NULL.
CREATE PROCEDURE sp_check_medication_safety(IN p_med_order_id INT, IN p_prescription_id INT)
BEGIN
    DECLARE v_patient_id, v_medication_id INT;
    IF p_med_order_id IS NOT NULL THEN
        SELECT e.patient_id, mo.medication_id INTO v_patient_id, v_medication_id
        FROM medication_orders mo JOIN encounters e ON e.encounter_id = mo.encounter_id
        WHERE mo.med_order_id = p_med_order_id;
    ELSE
        SELECT patient_id, medication_id INTO v_patient_id, v_medication_id
        FROM prescriptions WHERE prescription_id = p_prescription_id;
    END IF;

    INSERT INTO clinical_alerts (patient_id, med_order_id, prescription_id, alert_type, alert_key, severity, message)
    SELECT v_patient_id, p_med_order_id, p_prescription_id, w.alert_type, w.alert_key, w.severity, w.message
    FROM (
        SELECT 'Allergy' AS alert_type, CONCAT('ALLERGY:', pa.allergy_id) AS alert_key, r.severity,
               CONCAT('Patient is allergic to ', a.allergen_name, ' (', COALESCE(pa.reaction, 'reaction not recorded'), '). ',
                      m.med_name, ': ', LOWER(r.match_type), '.') AS message
        FROM patient_allergies pa
        JOIN allergy_medication_rules r ON r.allergy_id = pa.allergy_id AND r.medication_id = v_medication_id
        JOIN allergies a ON a.allergy_id = pa.allergy_id
        JOIN medications m ON m.medication_id = v_medication_id
        WHERE pa.patient_id = v_patient_id AND pa.status = 'Active'
        UNION ALL
        SELECT 'Drug interaction', CONCAT('DDI:', am.source, ':', am.source_id), i.severity,
               CONCAT(m.med_name, ' with ', am.med_name, ': ', i.effect, '.')
        FROM v_patient_active_medications am
        JOIN drug_interactions i ON i.medication_a_id = LEAST(am.medication_id, v_medication_id)
                                AND i.medication_b_id = GREATEST(am.medication_id, v_medication_id)
        JOIN medications m ON m.medication_id = v_medication_id
        WHERE am.patient_id = v_patient_id
        UNION ALL
        SELECT 'Duplicate drug', CONCAT('DUP:', am.source, ':', am.source_id), 'Moderate',
               CONCAT('Patient already takes ', am.med_name, ' (', LOWER(am.source), ').')
        FROM v_patient_active_medications am
        -- A hospital order and a take-home prescription for the same drug are normal.
        WHERE am.patient_id = v_patient_id AND am.medication_id = v_medication_id
          AND ((am.source = 'Order' AND am.source_id <> p_med_order_id)
               OR (am.source = 'Prescription' AND am.source_id <> p_prescription_id))
        UNION ALL
        SELECT 'Drug-gene', CONCAT('GENE:', g.gene, ':', g.phenotype), r.severity,
               CONCAT(g.gene, ' ', LOWER(g.phenotype), ', ', m.med_name, ': ', r.recommendation)
        FROM patient_genetic_results g
        JOIN drug_gene_rules r ON r.gene = g.gene AND r.phenotype = g.phenotype AND r.medication_id = v_medication_id
        JOIN medications m ON m.medication_id = v_medication_id
        WHERE g.patient_id = v_patient_id
    ) w
    ON DUPLICATE KEY UPDATE patient_id = v_patient_id, severity = w.severity, message = w.message,
        status = IF(clinical_alerts.status = 'Resolved', 'Open', clinical_alerts.status);
END;;

-- Raises contrast allergy alerts for one imaging order, or for all of a patient's
-- waiting orders when p_imaging_order_id is NULL.
CREATE PROCEDURE sp_check_imaging_safety(IN p_patient_id INT, IN p_imaging_order_id INT)
INSERT INTO clinical_alerts (patient_id, imaging_order_id, alert_type, alert_key, severity, message)
SELECT w.patient_id, w.imaging_order_id, 'Contrast allergy', w.alert_key, 'Major', w.message
FROM (
    SELECT e.patient_id, io.imaging_order_id, CONCAT('CONTRAST:', pa.allergy_id) AS alert_key,
           CONCAT('Patient is allergic to contrast dye (', COALESCE(pa.reaction, 'reaction not recorded'), '). This scan uses contrast.') AS message
    FROM imaging_orders io
    JOIN encounters e ON e.encounter_id = io.encounter_id
    JOIN imaging_procedures p ON p.imaging_procedure_id = io.imaging_procedure_id AND p.uses_contrast = 1
    JOIN patient_allergies pa ON pa.patient_id = e.patient_id AND pa.status = 'Active'
    JOIN allergies a ON a.allergy_id = pa.allergy_id AND a.allergen_name = 'Contrast Dye'
    WHERE io.status IN ('Ordered', 'Scheduled')
      AND (io.imaging_order_id = p_imaging_order_id OR (p_imaging_order_id IS NULL AND e.patient_id = p_patient_id))
) w
ON DUPLICATE KEY UPDATE patient_id = w.patient_id, message = w.message,
    status = IF(clinical_alerts.status = 'Resolved', 'Open', clinical_alerts.status);;

-- Checks everything a patient is taking and any scans waiting, such as after a new allergy is recorded.
CREATE PROCEDURE sp_recheck_patient_medications(IN p_patient_id INT)
BEGIN
    DECLARE v_done INT DEFAULT 0;
    DECLARE v_source VARCHAR(20);
    DECLARE v_id INT;
    DECLARE c CURSOR FOR SELECT source, source_id FROM v_patient_active_medications
                         WHERE patient_id = p_patient_id AND source IN ('Order', 'Prescription');
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;
    OPEN c;
    r: LOOP
        FETCH c INTO v_source, v_id;
        IF v_done THEN LEAVE r; END IF;
        IF v_source = 'Order' THEN CALL sp_check_medication_safety(v_id, NULL);
        ELSE CALL sp_check_medication_safety(NULL, v_id); END IF;
        SET v_done = 0;
    END LOOP;
    CLOSE c;
    CALL sp_check_imaging_safety(p_patient_id, NULL);
END;;

CREATE PROCEDURE sp_recheck_all_medications()
BEGIN
    DECLARE v_done INT DEFAULT 0;
    DECLARE v_id INT;
    DECLARE c CURSOR FOR SELECT patient_id FROM patients WHERE deleted_at IS NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;
    OPEN c;
    r: LOOP
        FETCH c INTO v_id;
        IF v_done THEN LEAVE r; END IF;
        CALL sp_recheck_patient_medications(v_id);
        SET v_done = 0;
    END LOOP;
    CLOSE c;
END;;

CREATE PROCEDURE sp_require_no_blocking_alerts(IN p_med_order_id INT, IN p_prescription_id INT, IN p_imaging_order_id INT)
BEGIN
    IF EXISTS (SELECT 1 FROM clinical_alerts
               WHERE status = 'Open' AND severity IN ('Contraindicated', 'Major')
                 AND (med_order_id = p_med_order_id OR prescription_id = p_prescription_id
                      OR imaging_order_id = p_imaging_order_id)) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Blocked by an open safety alert. A provider must review it first';
    END IF;
END;;

CREATE PROCEDURE sp_check_dose(IN p_med_order_id INT, IN p_given_at DATETIME, IN p_witness_id INT)
BEGIN
    DECLARE v_order_status, v_encounter_status VARCHAR(20);
    DECLARE v_start, v_end DATETIME;
    DECLARE v_needs_witness TINYINT;
    SELECT mo.status, mo.start_datetime, mo.end_datetime, e.status, m.requires_witness
    INTO v_order_status, v_start, v_end, v_encounter_status, v_needs_witness
    FROM medication_orders mo JOIN encounters e ON e.encounter_id = mo.encounter_id
    JOIN medications m ON m.medication_id = mo.medication_id
    WHERE mo.med_order_id = p_med_order_id;
    IF NOT (v_order_status <=> 'Active') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This medication order is not active';
    END IF;
    IF NOT (v_encounter_status <=> 'Open') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This visit is closed';
    END IF;
    IF p_given_at < v_start OR p_given_at > v_end THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The dose is outside the dates of the order';
    END IF;
    IF v_needs_witness = 1 AND p_witness_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A second person must check this medication';
    END IF;
    CALL sp_require_no_blocking_alerts(p_med_order_id, NULL, NULL);
END;;

-- Records why a provider is going ahead despite a warning.
CREATE PROCEDURE sp_override_alert(IN p_alert_id INT, IN p_provider_id INT, IN p_reason VARCHAR(255))
BEGIN
    UPDATE clinical_alerts
    SET status = 'Overridden', reviewed_by_provider_id = p_provider_id, reviewed_at = NOW(), override_reason = p_reason
    WHERE alert_id = p_alert_id AND status = 'Open';
    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'No open alert with this ID';
    END IF;
END;;

CREATE PROCEDURE sp_check_surgical_case(IN p_case_id INT, IN p_room_id INT, IN p_surgeon_id INT,
                                        IN p_start DATETIME, IN p_end DATETIME)
BEGIN
    DECLARE v_room_type, v_room_status VARCHAR(20);
    SELECT room_type, status INTO v_room_type, v_room_status FROM rooms WHERE room_id = p_room_id FOR UPDATE;
    IF NOT (v_room_type <=> 'OR') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Surgery can only be booked in an operating room';
    END IF;
    IF v_room_status = 'Maintenance' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This operating room is under maintenance';
    END IF;
    DO (SELECT provider_id FROM providers WHERE provider_id = p_surgeon_id FOR UPDATE);
    IF EXISTS (SELECT 1 FROM surgical_cases WHERE room_id = p_room_id AND status <> 'Cancelled'
               AND NOT (surgical_case_id <=> p_case_id)
               AND scheduled_start < p_end AND scheduled_end > p_start FOR SHARE) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The operating room is already booked at this time';
    END IF;
    IF EXISTS (SELECT 1 FROM surgical_cases WHERE primary_surgeon_id = p_surgeon_id AND status <> 'Cancelled'
               AND NOT (surgical_case_id <=> p_case_id)
               AND scheduled_start < p_end AND scheduled_end > p_start FOR SHARE) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The surgeon is already booked at this time';
    END IF;
END;;

-- Puts a patient in a bed, or moves them. Frees the old bed and updates the visit's room.
CREATE PROCEDURE sp_assign_bed(IN p_encounter_id INT, IN p_bed_id INT, IN p_move_reason VARCHAR(255))
BEGIN
    DECLARE v_encounter_status, v_bed_status VARCHAR(20);
    DECLARE v_room_id INT;
    DECLARE v_now DATETIME DEFAULT NOW();
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT status INTO v_encounter_status FROM encounters
    WHERE encounter_id = p_encounter_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT (v_encounter_status <=> 'Open') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'No open visit with this ID';
    END IF;
    SELECT status, room_id INTO v_bed_status, v_room_id FROM beds
    WHERE bed_id = p_bed_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT (v_bed_status <=> 'Available') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This bed is not available';
    END IF;
    IF (SELECT status FROM rooms WHERE room_id = v_room_id) = 'Maintenance' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This room is under maintenance';
    END IF;
    UPDATE bed_assignments SET released_at = v_now WHERE encounter_id = p_encounter_id AND released_at IS NULL;
    INSERT INTO bed_assignments (encounter_id, bed_id, assigned_at, assigned_by_user_id, move_reason)
    VALUES (p_encounter_id, p_bed_id, v_now, @app_user_id, p_move_reason);
    UPDATE encounters SET room_id = v_room_id WHERE encounter_id = p_encounter_id;
    COMMIT;
END;;

-- Adds one claim line for each charge on the visit, with the insurer's agreed price.
CREATE PROCEDURE sp_build_claim_lines(IN p_claim_id INT)
BEGIN
    IF EXISTS (SELECT 1 FROM claim_lines WHERE claim_id = p_claim_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This claim already has lines';
    END IF;
    INSERT INTO claim_lines (claim_id, line_number, charge_id, code, description, service_date, billed_amount, expected_amount)
    SELECT c.claim_id, ROW_NUMBER() OVER (ORDER BY ch.charge_id), ch.charge_id, ch.code, ch.description,
           DATE(ch.charge_datetime), ch.amount, fn_contract_price(c.insurance_id, ch.code, DATE(ch.charge_datetime))
    FROM claims c JOIN charges ch ON ch.encounter_id = c.encounter_id
    WHERE c.claim_id = p_claim_id;
END;;

-- Receives goods against a purchase order and adds them to stock.
CREATE PROCEDURE sp_receive_purchase_item(IN p_po_item_id INT, IN p_quantity INT, IN p_lot VARCHAR(50),
                                          IN p_expires DATE, IN p_employee_id INT)
BEGIN
    DECLARE v_po, v_item, v_facility, v_stock INT;
    DECLARE v_status VARCHAR(20);
    DECLARE v_lot VARCHAR(50) DEFAULT COALESCE(p_lot, 'NONE');
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The quantity must be more than zero';
    END IF;
    START TRANSACTION;
    SELECT i.purchase_order_id, i.item_id, o.facility_id, o.status INTO v_po, v_item, v_facility, v_status
    FROM purchase_order_items i JOIN purchase_orders o ON o.purchase_order_id = i.purchase_order_id
    WHERE i.po_item_id = p_po_item_id FOR UPDATE;
    IF v_status IS NULL OR v_status NOT IN ('Ordered', 'Partly Received') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This purchase order is not waiting for goods';
    END IF;
    UPDATE purchase_order_items SET quantity_received = quantity_received + p_quantity WHERE po_item_id = p_po_item_id;
    INSERT INTO inventory_stock (facility_id, item_id, lot_number, expiration_date) VALUES (v_facility, v_item, v_lot, p_expires)
    ON DUPLICATE KEY UPDATE stock_id = LAST_INSERT_ID(stock_id);
    SET v_stock = LAST_INSERT_ID();
    IF NOT ((SELECT expiration_date FROM inventory_stock WHERE stock_id = v_stock) <=> p_expires) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This lot is already in stock with a different expiration date';
    END IF;
    INSERT INTO inventory_transactions (stock_id, transaction_type, quantity_change, po_item_id, performed_by_employee_id)
    VALUES (v_stock, 'Receipt', p_quantity, p_po_item_id, p_employee_id);
    UPDATE purchase_orders SET status = IF(EXISTS (SELECT 1 FROM purchase_order_items
        WHERE purchase_order_id = v_po AND quantity_received < quantity_ordered), 'Partly Received', 'Received')
    WHERE purchase_order_id = v_po;
    COMMIT;
END;;

CREATE PROCEDURE sp_find_compatible_blood(IN p_patient_id INT, IN p_component VARCHAR(20))
SELECT u.blood_unit_id, u.unit_number, u.abo_group, u.rh_factor, u.expires_at, f.facility_name
FROM patient_blood_types t
JOIN blood_units u ON u.component = p_component AND u.status = 'Available' AND u.expires_at > NOW()
JOIN facilities f ON f.facility_id = u.facility_id
WHERE t.patient_id = p_patient_id
  AND fn_blood_compatible(u.component, u.abo_group, u.rh_factor, t.abo_group, t.rh_factor)
ORDER BY (u.abo_group = t.abo_group AND u.rh_factor = t.rh_factor) DESC, u.expires_at;;
DELIMITER ;

-- --------------------------------------------------------- Safety triggers

DROP TRIGGER IF EXISTS med_order_safety_insert;
DROP TRIGGER IF EXISTS med_order_safety_update;
DROP TRIGGER IF EXISTS prescription_safety_insert;
DROP TRIGGER IF EXISTS prescription_safety_update;
DROP TRIGGER IF EXISTS allergy_safety_insert;
DROP TRIGGER IF EXISTS allergy_safety_delete;
DROP TRIGGER IF EXISTS allergy_safety_update;
DROP TRIGGER IF EXISTS home_medication_safety_insert;
DROP TRIGGER IF EXISTS home_medication_safety_update;
DROP TRIGGER IF EXISTS home_medication_safety_delete;
DROP TRIGGER IF EXISTS genetic_result_safety_insert;
DROP TRIGGER IF EXISTS genetic_result_safety_update;
DROP TRIGGER IF EXISTS genetic_result_safety_delete;
DROP TRIGGER IF EXISTS dose_check_insert;
DROP TRIGGER IF EXISTS dose_check_update;
DROP TRIGGER IF EXISTS dispense_check_insert;
DROP TRIGGER IF EXISTS dispense_stock_insert;
DROP TRIGGER IF EXISTS dispense_no_update;
DROP TRIGGER IF EXISTS imaging_order_safety_insert;
DROP TRIGGER IF EXISTS imaging_order_safety_update;
DROP TRIGGER IF EXISTS imaging_study_check_insert;
DROP TRIGGER IF EXISTS imaging_study_complete_insert;
DROP TRIGGER IF EXISTS surgical_case_check_insert;
DROP TRIGGER IF EXISTS surgical_case_check_update;
DROP TRIGGER IF EXISTS bed_assignment_insert;
DROP TRIGGER IF EXISTS bed_assignment_update;
DROP TRIGGER IF EXISTS encounter_bed_release;
DROP TRIGGER IF EXISTS claim_lines_insert;
DROP TRIGGER IF EXISTS inventory_transaction_check;
DROP TRIGGER IF EXISTS inventory_transaction_apply;
DROP TRIGGER IF EXISTS inventory_transactions_no_update;
DROP TRIGGER IF EXISTS inventory_transactions_no_delete;
DROP TRIGGER IF EXISTS transfusion_check_insert;
DROP TRIGGER IF EXISTS transfusion_unit_insert;
DROP TRIGGER IF EXISTS enrollment_check_insert;
DROP TRIGGER IF EXISTS chart_access_no_update;
DROP TRIGGER IF EXISTS chart_access_no_delete;

DELIMITER ;;
CREATE TRIGGER med_order_safety_insert AFTER INSERT ON medication_orders FOR EACH ROW
IF NEW.status = 'Active' THEN CALL sp_check_medication_safety(NEW.med_order_id, NULL); END IF;;

-- Stopping an order clears its alerts and the interaction warnings it caused elsewhere.
CREATE TRIGGER med_order_safety_update AFTER UPDATE ON medication_orders FOR EACH ROW
BEGIN
    IF OLD.medication_id <> NEW.medication_id OR OLD.encounter_id <> NEW.encounter_id
       OR (OLD.status = 'Active' AND NEW.status <> 'Active') THEN
        UPDATE clinical_alerts SET status = 'Resolved'
        WHERE status <> 'Resolved' AND (med_order_id = NEW.med_order_id
              OR alert_key IN (CONCAT('DDI:Order:', NEW.med_order_id), CONCAT('DUP:Order:', NEW.med_order_id)));
    END IF;
    IF NEW.status = 'Active' AND (OLD.status <> 'Active' OR OLD.medication_id <> NEW.medication_id
                                  OR OLD.encounter_id <> NEW.encounter_id) THEN
        CALL sp_check_medication_safety(NEW.med_order_id, NULL);
    END IF;
END;;

CREATE TRIGGER prescription_safety_insert AFTER INSERT ON prescriptions FOR EACH ROW
IF NEW.status = 'Active' THEN CALL sp_check_medication_safety(NULL, NEW.prescription_id); END IF;;

CREATE TRIGGER prescription_safety_update AFTER UPDATE ON prescriptions FOR EACH ROW
BEGIN
    IF OLD.medication_id <> NEW.medication_id OR OLD.patient_id <> NEW.patient_id
       OR (OLD.status <=> 'Active' AND NOT (NEW.status <=> 'Active')) THEN
        UPDATE clinical_alerts SET status = 'Resolved'
        WHERE status <> 'Resolved' AND (prescription_id = NEW.prescription_id
              OR alert_key IN (CONCAT('DDI:Prescription:', NEW.prescription_id), CONCAT('DUP:Prescription:', NEW.prescription_id)));
    END IF;
    IF NEW.status = 'Active' AND (NOT (OLD.status <=> 'Active') OR OLD.medication_id <> NEW.medication_id
                                  OR OLD.patient_id <> NEW.patient_id) THEN
        CALL sp_check_medication_safety(NULL, NEW.prescription_id);
    END IF;
END;;

CREATE TRIGGER allergy_safety_insert AFTER INSERT ON patient_allergies FOR EACH ROW
CALL sp_recheck_patient_medications(NEW.patient_id);;

CREATE TRIGGER allergy_safety_update AFTER UPDATE ON patient_allergies FOR EACH ROW
BEGIN
    IF NOT (OLD.status <=> NEW.status AND OLD.allergy_id = NEW.allergy_id AND OLD.patient_id = NEW.patient_id) THEN
        UPDATE clinical_alerts SET status = 'Resolved'
        WHERE status <> 'Resolved' AND patient_id = OLD.patient_id
          AND alert_key IN (CONCAT('ALLERGY:', OLD.allergy_id), CONCAT('CONTRAST:', OLD.allergy_id));
        CALL sp_recheck_patient_medications(NEW.patient_id);
    END IF;
END;;

CREATE TRIGGER allergy_safety_delete AFTER DELETE ON patient_allergies FOR EACH ROW
UPDATE clinical_alerts SET status = 'Resolved'
WHERE status <> 'Resolved' AND patient_id = OLD.patient_id
  AND alert_key IN (CONCAT('ALLERGY:', OLD.allergy_id), CONCAT('CONTRAST:', OLD.allergy_id));;

CREATE TRIGGER home_medication_safety_insert AFTER INSERT ON patient_home_medications FOR EACH ROW
CALL sp_recheck_patient_medications(NEW.patient_id);;

-- Changing or stopping a home medication clears the warnings it caused, then checks again.
CREATE TRIGGER home_medication_safety_update AFTER UPDATE ON patient_home_medications FOR EACH ROW
BEGIN
    DECLARE v_was_taking TINYINT DEFAULT OLD.stopped_on IS NULL OR OLD.stopped_on > CURDATE();
    DECLARE v_is_taking TINYINT DEFAULT NEW.stopped_on IS NULL OR NEW.stopped_on > CURDATE();
    IF OLD.medication_id <> NEW.medication_id OR OLD.patient_id <> NEW.patient_id OR v_was_taking <> v_is_taking THEN
        UPDATE clinical_alerts SET status = 'Resolved'
        WHERE status <> 'Resolved' AND patient_id = OLD.patient_id
          AND alert_key = CONCAT('DDI:Home:', OLD.home_medication_id);
        IF v_is_taking THEN CALL sp_recheck_patient_medications(NEW.patient_id); END IF;
    END IF;
END;;

CREATE TRIGGER home_medication_safety_delete AFTER DELETE ON patient_home_medications FOR EACH ROW
UPDATE clinical_alerts SET status = 'Resolved'
WHERE status <> 'Resolved' AND patient_id = OLD.patient_id
  AND alert_key = CONCAT('DDI:Home:', OLD.home_medication_id);;

CREATE TRIGGER genetic_result_safety_insert AFTER INSERT ON patient_genetic_results FOR EACH ROW
CALL sp_recheck_patient_medications(NEW.patient_id);;

CREATE TRIGGER genetic_result_safety_update AFTER UPDATE ON patient_genetic_results FOR EACH ROW
BEGIN
    UPDATE clinical_alerts SET status = 'Resolved'
    WHERE status <> 'Resolved' AND patient_id = OLD.patient_id
      AND alert_key = CONCAT('GENE:', OLD.gene, ':', OLD.phenotype)
      AND NOT (OLD.gene = NEW.gene AND OLD.phenotype = NEW.phenotype AND OLD.patient_id = NEW.patient_id);
    CALL sp_recheck_patient_medications(NEW.patient_id);
END;;

CREATE TRIGGER genetic_result_safety_delete AFTER DELETE ON patient_genetic_results FOR EACH ROW
UPDATE clinical_alerts SET status = 'Resolved'
WHERE status <> 'Resolved' AND patient_id = OLD.patient_id
  AND alert_key = CONCAT('GENE:', OLD.gene, ':', OLD.phenotype);;

CREATE TRIGGER dose_check_insert BEFORE INSERT ON medication_administrations FOR EACH ROW
IF NEW.status = 'Given' THEN CALL sp_check_dose(NEW.med_order_id, NEW.administered_at, NEW.witness_employee_id); END IF;;

CREATE TRIGGER dose_check_update BEFORE UPDATE ON medication_administrations FOR EACH ROW
BEGIN
    IF OLD.status = 'Given' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A dose recorded as given cannot be changed';
    END IF;
    IF NEW.status = 'Given' THEN CALL sp_check_dose(NEW.med_order_id, NEW.administered_at, NEW.witness_employee_id); END IF;
END;;

CREATE TRIGGER dispense_check_insert BEFORE INSERT ON medication_dispenses FOR EACH ROW
BEGIN
    DECLARE v_medication_id, v_refills, v_fills INT;
    DECLARE v_status VARCHAR(20);
    IF NEW.med_order_id IS NOT NULL THEN
        SELECT medication_id, status INTO v_medication_id, v_status
        FROM medication_orders WHERE med_order_id = NEW.med_order_id;
        SET NEW.refill_number = 0;
    ELSE
        SELECT medication_id, IF(end_date < DATE(NEW.dispensed_at), 'Expired', status), COALESCE(refills, 0)
        INTO v_medication_id, v_status, v_refills
        FROM prescriptions WHERE prescription_id = NEW.prescription_id FOR UPDATE;
        SELECT COUNT(*) INTO v_fills FROM medication_dispenses WHERE prescription_id = NEW.prescription_id;
        IF v_fills > v_refills THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This prescription has no refills left';
        END IF;
        SET NEW.refill_number = v_fills;
    END IF;
    IF NOT (v_status <=> 'Active') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This order or prescription is not active';
    END IF;
    IF NEW.stock_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM inventory_stock s JOIN inventory_items i ON i.item_id = s.item_id
        WHERE s.stock_id = NEW.stock_id AND i.medication_id = v_medication_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This stock is a different medication';
    END IF;
    CALL sp_require_no_blocking_alerts(NEW.med_order_id, NEW.prescription_id, NULL);
END;;

CREATE TRIGGER dispense_stock_insert AFTER INSERT ON medication_dispenses FOR EACH ROW
IF NEW.stock_id IS NOT NULL THEN
    INSERT INTO inventory_transactions (stock_id, transaction_type, quantity_change, dispense_id, performed_by_employee_id, performed_at)
    VALUES (NEW.stock_id, 'Dispense', -NEW.quantity, NEW.dispense_id, NEW.dispensed_by_employee_id, NEW.dispensed_at);
END IF;;

CREATE TRIGGER dispense_no_update BEFORE UPDATE ON medication_dispenses FOR EACH ROW
SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Dispensing records cannot be changed';;

CREATE TRIGGER imaging_order_safety_insert AFTER INSERT ON imaging_orders FOR EACH ROW
CALL sp_check_imaging_safety(NULL, NEW.imaging_order_id);;

CREATE TRIGGER imaging_order_safety_update AFTER UPDATE ON imaging_orders FOR EACH ROW
BEGIN
    IF OLD.imaging_procedure_id <> NEW.imaging_procedure_id OR OLD.encounter_id <> NEW.encounter_id
       OR (OLD.status <> 'Cancelled' AND NEW.status = 'Cancelled') THEN
        UPDATE clinical_alerts SET status = 'Resolved'
        WHERE status <> 'Resolved' AND imaging_order_id = NEW.imaging_order_id;
    END IF;
    IF OLD.imaging_procedure_id <> NEW.imaging_procedure_id OR OLD.encounter_id <> NEW.encounter_id
       OR (OLD.status IN ('Completed', 'Cancelled') AND NEW.status IN ('Ordered', 'Scheduled')) THEN
        CALL sp_check_imaging_safety(NULL, NEW.imaging_order_id);
    END IF;
END;;

CREATE TRIGGER imaging_study_check_insert BEFORE INSERT ON imaging_studies FOR EACH ROW
BEGIN
    IF (SELECT status FROM imaging_orders WHERE imaging_order_id = NEW.imaging_order_id) = 'Cancelled' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This imaging order was cancelled';
    END IF;
    CALL sp_require_no_blocking_alerts(NULL, NULL, NEW.imaging_order_id);
END;;

CREATE TRIGGER imaging_study_complete_insert AFTER INSERT ON imaging_studies FOR EACH ROW
UPDATE imaging_orders SET status = 'Completed' WHERE imaging_order_id = NEW.imaging_order_id;;

CREATE TRIGGER surgical_case_check_insert BEFORE INSERT ON surgical_cases FOR EACH ROW
BEGIN
    IF NEW.status IN ('In Progress', 'Completed') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Book the surgery first, then complete its safety checklist';
    END IF;
    IF NEW.status <> 'Cancelled' THEN
        CALL sp_check_surgical_case(NULL, NEW.room_id, NEW.primary_surgeon_id, NEW.scheduled_start, NEW.scheduled_end);
    END IF;
END;;

CREATE TRIGGER surgical_case_check_update BEFORE UPDATE ON surgical_cases FOR EACH ROW
BEGIN
    IF NEW.status <> 'Cancelled' AND (OLD.status = 'Cancelled' OR OLD.room_id <> NEW.room_id
        OR OLD.primary_surgeon_id <> NEW.primary_surgeon_id OR OLD.scheduled_start <> NEW.scheduled_start
        OR OLD.scheduled_end <> NEW.scheduled_end) THEN
        CALL sp_check_surgical_case(NEW.surgical_case_id, NEW.room_id, NEW.primary_surgeon_id, NEW.scheduled_start, NEW.scheduled_end);
    END IF;
    IF NEW.status IN ('In Progress', 'Completed') AND OLD.status <> NEW.status AND NOT EXISTS (
        SELECT 1 FROM surgical_checklists WHERE surgical_case_id = NEW.surgical_case_id AND time_out_at IS NOT NULL) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The surgical time-out must be recorded first';
    END IF;
    IF NEW.status = 'Completed' AND OLD.status <> 'Completed' AND NOT EXISTS (
        SELECT 1 FROM surgical_checklists WHERE surgical_case_id = NEW.surgical_case_id AND sign_out_at IS NOT NULL) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The surgical sign-out must be recorded first';
    END IF;
END;;

CREATE TRIGGER bed_assignment_insert AFTER INSERT ON bed_assignments FOR EACH ROW
IF NEW.released_at IS NULL THEN UPDATE beds SET status = 'Occupied' WHERE bed_id = NEW.bed_id; END IF;;

CREATE TRIGGER bed_assignment_update AFTER UPDATE ON bed_assignments FOR EACH ROW
BEGIN
    IF OLD.released_at IS NULL AND (NEW.released_at IS NOT NULL OR OLD.bed_id <> NEW.bed_id) THEN
        UPDATE beds SET status = 'Available' WHERE bed_id = OLD.bed_id AND status = 'Occupied';
    END IF;
    IF NEW.released_at IS NULL THEN UPDATE beds SET status = 'Occupied' WHERE bed_id = NEW.bed_id; END IF;
END;;

-- Closing a visit frees its bed.
CREATE TRIGGER encounter_bed_release AFTER UPDATE ON encounters FOR EACH ROW
IF (NEW.status = 'Closed' AND NOT (OLD.status <=> 'Closed')) OR (NEW.deleted_at IS NOT NULL AND OLD.deleted_at IS NULL) THEN
    UPDATE bed_assignments SET released_at = GREATEST(assigned_at, COALESCE(NEW.discharge_datetime, NOW()))
    WHERE encounter_id = NEW.encounter_id AND released_at IS NULL;
END IF;;

-- Itemizes a new claim when its total matches the visit's charges.
CREATE TRIGGER claim_lines_insert AFTER INSERT ON claims FOR EACH ROW
IF NEW.total_amount = (SELECT SUM(amount) FROM charges WHERE encounter_id = NEW.encounter_id) THEN
    CALL sp_build_claim_lines(NEW.claim_id);
END IF;;

CREATE TRIGGER inventory_transaction_check BEFORE INSERT ON inventory_transactions FOR EACH ROW
BEGIN
    DECLARE v_quantity INT;
    DECLARE v_expires DATE;
    SELECT quantity_on_hand, expiration_date INTO v_quantity, v_expires
    FROM inventory_stock WHERE stock_id = NEW.stock_id FOR UPDATE;
    IF v_quantity + NEW.quantity_change < 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Not enough stock';
    END IF;
    IF NEW.transaction_type IN ('Use', 'Dispense') AND v_expires < DATE(NEW.performed_at) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This lot has expired';
    END IF;
END;;

CREATE TRIGGER inventory_transaction_apply AFTER INSERT ON inventory_transactions FOR EACH ROW
UPDATE inventory_stock SET quantity_on_hand = quantity_on_hand + NEW.quantity_change WHERE stock_id = NEW.stock_id;;

CREATE TRIGGER inventory_transactions_no_update BEFORE UPDATE ON inventory_transactions FOR EACH ROW
SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Stock records cannot be changed. Add an adjustment instead';;
CREATE TRIGGER inventory_transactions_no_delete BEFORE DELETE ON inventory_transactions FOR EACH ROW
SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Stock records cannot be deleted. Add an adjustment instead';;

CREATE TRIGGER transfusion_check_insert BEFORE INSERT ON transfusions FOR EACH ROW
BEGIN
    DECLARE v_component, v_status, v_unit_abo, v_unit_rh, v_abo, v_rh VARCHAR(20);
    DECLARE v_expires DATETIME;
    SELECT component, status, abo_group, rh_factor, expires_at
    INTO v_component, v_status, v_unit_abo, v_unit_rh, v_expires
    FROM blood_units WHERE blood_unit_id = NEW.blood_unit_id FOR UPDATE;
    SELECT t.abo_group, t.rh_factor INTO v_abo, v_rh
    FROM encounters e JOIN patient_blood_types t ON t.patient_id = e.patient_id WHERE e.encounter_id = NEW.encounter_id;
    IF NOT (v_status <=> 'Available') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This blood unit is not available';
    END IF;
    IF v_expires <= NEW.started_at THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This blood unit has expired';
    END IF;
    IF v_component = 'Red cells' AND NEW.crossmatch_result = 'Not required' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Red cells need a crossmatch or an emergency release';
    END IF;
    IF v_abo IS NULL THEN
        -- Only universal donor blood may be given before the patient's type is known.
        IF NEW.crossmatch_result <> 'Emergency release' OR NOT (
            (v_component = 'Red cells' AND v_unit_abo = 'O' AND v_unit_rh = 'Negative')
            OR (v_component = 'Plasma' AND v_unit_abo = 'AB')) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The patient has no confirmed blood type';
        END IF;
    ELSEIF NOT fn_blood_compatible(v_component, v_unit_abo, v_unit_rh, v_abo, v_rh) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This blood is not compatible with the patient';
    END IF;
END;;

CREATE TRIGGER transfusion_unit_insert AFTER INSERT ON transfusions FOR EACH ROW
UPDATE blood_units SET status = 'Transfused' WHERE blood_unit_id = NEW.blood_unit_id;;

CREATE TRIGGER enrollment_check_insert BEFORE INSERT ON study_enrollments FOR EACH ROW
BEGIN
    DECLARE v_status VARCHAR(30);
    DECLARE v_target, v_enrolled INT;
    DECLARE v_from, v_to DATE;
    SELECT status, target_enrollment, irb_approved_on, irb_expires_on INTO v_status, v_target, v_from, v_to
    FROM research_studies WHERE study_id = NEW.study_id FOR UPDATE;
    IF NOT (v_status <=> 'Recruiting') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This study is not recruiting';
    END IF;
    IF NEW.enrolled_on NOT BETWEEN v_from AND v_to THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The study has no ethics approval on this date';
    END IF;
    SELECT COUNT(*) INTO v_enrolled FROM study_enrollments WHERE study_id = NEW.study_id AND status <> 'Withdrawn';
    IF v_enrolled >= v_target THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This study is full';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM patient_consents WHERE consent_id = NEW.consent_id AND patient_id = NEW.patient_id
                   AND consent_type = 'Research' AND is_withdrawn = 0 AND DATE(consented_at) <= NEW.enrolled_on) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The patient has no valid research consent';
    END IF;
END;;

CREATE TRIGGER chart_access_no_update BEFORE UPDATE ON chart_access_logs FOR EACH ROW
SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Chart access records cannot be changed';;
CREATE TRIGGER chart_access_no_delete BEFORE DELETE ON chart_access_logs FOR EACH ROW
SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Chart access records cannot be deleted';;
DELIMITER ;

-- Bring bed status in line with who is actually in each bed.
UPDATE beds b
SET b.status = IF(EXISTS (SELECT 1 FROM bed_assignments a WHERE a.bed_id = b.bed_id AND a.released_at IS NULL),
                  'Occupied', 'Available')
WHERE b.status <> 'Maintenance';

-- Check the medications that were already on file.
CALL sp_recheck_all_medications();

-- ------------------------------------------------------------------- Views

-- Each visit's hospital comes from its room, or from its department.
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_encounter_facility AS
SELECT e.encounter_id, e.patient_id, e.encounter_type, e.status, e.admit_datetime, e.discharge_datetime,
       f.facility_id, f.facility_name
FROM encounters e
LEFT JOIN rooms r ON r.room_id = e.room_id
LEFT JOIN departments d ON d.department_id = e.department_id
LEFT JOIN facilities f ON f.facility_id = COALESCE(r.facility_id, d.facility_id)
WHERE e.deleted_at IS NULL;

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_open_alerts AS
SELECT a.alert_id, a.patient_id, p.mrn, CONCAT(p.first_name, ' ', p.last_name) AS patient_name,
       a.alert_type, a.severity, a.severity IN ('Contraindicated', 'Major') AS is_blocking, a.message,
       a.med_order_id, a.prescription_id, a.imaging_order_id, a.created_at
FROM clinical_alerts a JOIN patients p ON p.patient_id = a.patient_id
WHERE a.status = 'Open';

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_medication_administration_record AS
SELECT e.patient_id, e.encounter_id, mo.med_order_id, m.med_name, mo.dose AS ordered_dose, mo.frequency,
       ma.scheduled_at, ma.status, ma.administered_at, ma.dose_given,
       CONCAT(g.first_name, ' ', g.last_name) AS recorded_by, CONCAT(w.first_name, ' ', w.last_name) AS witnessed_by, ma.reason
FROM medication_administrations ma
JOIN medication_orders mo ON mo.med_order_id = ma.med_order_id
JOIN medications m ON m.medication_id = mo.medication_id
JOIN encounters e ON e.encounter_id = mo.encounter_id
JOIN employees g ON g.employee_id = ma.administered_by_employee_id
LEFT JOIN employees w ON w.employee_id = ma.witness_employee_id;

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_bed_board AS
SELECT f.facility_name, r.room_number, r.room_type, b.bed_id, b.bed_label, b.status AS bed_status,
       e.encounter_id, p.mrn, CONCAT(p.first_name, ' ', p.last_name) AS patient_name, a.assigned_at
FROM beds b
JOIN rooms r ON r.room_id = b.room_id
JOIN facilities f ON f.facility_id = r.facility_id
LEFT JOIN bed_assignments a ON a.current_bed_id = b.bed_id
LEFT JOIN encounters e ON e.encounter_id = a.encounter_id
LEFT JOIN patients p ON p.patient_id = e.patient_id
WHERE b.deleted_at IS NULL;

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_patients_awaiting_bed AS
SELECT e.encounter_id, e.patient_id, p.mrn, CONCAT(p.first_name, ' ', p.last_name) AS patient_name,
       d.department_name, e.admit_datetime
FROM encounters e JOIN patients p ON p.patient_id = e.patient_id
LEFT JOIN departments d ON d.department_id = e.department_id
LEFT JOIN bed_assignments a ON a.current_encounter_id = e.encounter_id
WHERE e.encounter_type = 'Inpatient' AND e.status = 'Open' AND e.deleted_at IS NULL AND a.bed_assignment_id IS NULL;

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_imaging_worklist AS
SELECT o.imaging_order_id, o.priority, o.status, e.patient_id, CONCAT(p.first_name, ' ', p.last_name) AS patient_name,
       ip.modality, ip.procedure_name, o.reason, o.ordered_at, s.accession_number, s.performed_at,
       r.status AS report_status, r.impression, r.is_critical
FROM imaging_orders o
JOIN imaging_procedures ip ON ip.imaging_procedure_id = o.imaging_procedure_id
JOIN encounters e ON e.encounter_id = o.encounter_id
JOIN patients p ON p.patient_id = e.patient_id
LEFT JOIN imaging_studies s ON s.imaging_order_id = o.imaging_order_id
LEFT JOIN imaging_reports r ON r.imaging_report_id = (SELECT MAX(x.imaging_report_id) FROM imaging_reports x
                                                      WHERE x.imaging_study_id = s.imaging_study_id);

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_surgery_schedule AS
SELECT c.surgical_case_id, f.facility_name, r.room_number, c.scheduled_start, c.scheduled_end, c.status, c.priority,
       c.procedure_name, c.body_side, CONCAT(p.first_name, ' ', p.last_name) AS patient_name,
       CONCAT(em.first_name, ' ', em.last_name) AS surgeon_name,
       k.time_out_at IS NOT NULL AS time_out_done
FROM surgical_cases c
JOIN rooms r ON r.room_id = c.room_id
JOIN facilities f ON f.facility_id = r.facility_id
JOIN encounters e ON e.encounter_id = c.encounter_id
JOIN patients p ON p.patient_id = e.patient_id
JOIN providers pr ON pr.provider_id = c.primary_surgeon_id
JOIN employees em ON em.employee_id = pr.employee_id
LEFT JOIN surgical_checklists k ON k.surgical_case_id = c.surgical_case_id;

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_low_stock AS
SELECT f.facility_id, f.facility_name, i.item_id, i.sku, i.item_name, i.reorder_level,
       COALESCE(SUM(s.quantity_on_hand), 0) AS usable_quantity
FROM facilities f CROSS JOIN inventory_items i
LEFT JOIN inventory_stock s ON s.facility_id = f.facility_id AND s.item_id = i.item_id
                           AND (s.expiration_date IS NULL OR s.expiration_date >= CURDATE())
WHERE f.is_active = 1
  AND EXISTS (SELECT 1 FROM inventory_stock x WHERE x.facility_id = f.facility_id AND x.item_id = i.item_id)
GROUP BY f.facility_id, f.facility_name, i.item_id, i.sku, i.item_name, i.reorder_level
HAVING usable_quantity <= i.reorder_level;

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_claim_line_detail AS
SELECT l.claim_id, c.claim_status, ip.payer_name, ip.plan_name, l.line_number, l.code, l.description, l.billed_amount,
       l.expected_amount, l.paid_amount, l.patient_owes, l.status, l.denial_code,
       l.expected_amount - l.paid_amount AS underpaid_by
FROM claim_lines l JOIN claims c ON c.claim_id = l.claim_id
LEFT JOIN insurance_plans ip ON ip.insurance_id = c.insurance_id;

-- Charges the patient's insurer must approve first, with no approval on file.
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_missing_authorizations AS
SELECT DISTINCT ch.charge_id, e.encounter_id, e.patient_id, pi.insurance_id, ch.code, ch.description, ch.amount
FROM charges ch
JOIN encounters e ON e.encounter_id = ch.encounter_id
JOIN patient_insurance pi ON pi.patient_id = e.patient_id AND pi.deleted_at IS NULL
JOIN fee_schedules s ON s.insurance_id = pi.insurance_id AND s.effective_from <= DATE(ch.charge_datetime)
                    AND (s.effective_to IS NULL OR s.effective_to >= DATE(ch.charge_datetime))
JOIN fee_schedule_items i ON i.fee_schedule_id = s.fee_schedule_id AND i.code = ch.code AND i.requires_authorization = 1
WHERE NOT EXISTS (SELECT 1 FROM prior_authorizations a WHERE a.patient_id = e.patient_id
                  AND a.insurance_id = pi.insurance_id AND a.code = ch.code AND a.status = 'Approved'
                  AND DATE(ch.charge_datetime) BETWEEN a.valid_from AND a.valid_to);

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_study_recruitment AS
SELECT s.study_id, s.protocol_number, s.title, s.phase, s.status, s.target_enrollment,
       COUNT(e.enrollment_id) AS enrolled, ROUND(100 * COUNT(e.enrollment_id) / s.target_enrollment, 1) AS percent_of_target,
       s.irb_expires_on
FROM research_studies s
LEFT JOIN study_enrollments e ON e.study_id = s.study_id AND e.status <> 'Withdrawn'
GROUP BY s.study_id, s.protocol_number, s.title, s.phase, s.status, s.target_enrollment, s.irb_expires_on;

-- One row per patient with the facts a clinician checks first.
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_patient_chart_summary AS
SELECT p.patient_id, p.mrn, CONCAT(p.first_name, ' ', p.last_name) AS patient_name,
       TIMESTAMPDIFF(YEAR, p.dob, CURDATE()) AS age, p.sex,
       CONCAT(bt.abo_group, IF(bt.rh_factor = 'Positive', '+', '-')) AS blood_type,
       (SELECT GROUP_CONCAT(a.allergen_name ORDER BY a.allergen_name SEPARATOR ', ') FROM patient_allergies pa
        JOIN allergies a ON a.allergy_id = pa.allergy_id WHERE pa.patient_id = p.patient_id AND pa.status = 'Active') AS allergies,
       (SELECT GROUP_CONCAT(pp.problem_name ORDER BY pp.problem_name SEPARATOR ', ') FROM patient_problems pp
        WHERE pp.patient_id = p.patient_id AND pp.status = 'Active') AS active_problems,
       (SELECT GROUP_CONCAT(DISTINCT am.med_name ORDER BY am.med_name SEPARATOR ', ') FROM v_patient_active_medications am
        WHERE am.patient_id = p.patient_id) AS current_medications,
       (SELECT GROUP_CONCAT(d.device_type SEPARATOR ', ') FROM patient_devices d
        WHERE d.patient_id = p.patient_id AND d.removed_on IS NULL) AS implanted_devices,
       (SELECT COUNT(*) FROM clinical_alerts ca WHERE ca.patient_id = p.patient_id AND ca.status = 'Open') AS open_alerts
FROM patients p LEFT JOIN patient_blood_types bt ON bt.patient_id = p.patient_id
WHERE p.deleted_at IS NULL;

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_hospital_dashboard AS
SELECT f.facility_id, f.facility_name, f.facility_type,
       (SELECT COUNT(*) FROM v_encounter_facility e WHERE e.facility_id = f.facility_id AND e.status = 'Open') AS open_visits,
       (SELECT COUNT(*) FROM beds b JOIN rooms r ON r.room_id = b.room_id
        WHERE r.facility_id = f.facility_id AND b.deleted_at IS NULL) AS total_beds,
       (SELECT COUNT(*) FROM beds b JOIN rooms r ON r.room_id = b.room_id
        WHERE r.facility_id = f.facility_id AND b.deleted_at IS NULL AND b.status = 'Occupied') AS occupied_beds,
       (SELECT COUNT(*) FROM surgical_cases c JOIN rooms r ON r.room_id = c.room_id
        WHERE r.facility_id = f.facility_id AND c.status = 'Scheduled') AS surgeries_scheduled,
       (SELECT COUNT(*) FROM v_low_stock l WHERE l.facility_id = f.facility_id) AS low_stock_items,
       (SELECT COUNT(*) FROM safety_events s WHERE s.facility_id = f.facility_id AND s.status <> 'Closed') AS open_safety_events
FROM facilities f WHERE f.is_active = 1;

-- Patients and lab results as HL7 FHIR R4 JSON, the format hospitals use to share records.
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_fhir_patient AS
SELECT p.patient_id, JSON_OBJECT(
    'resourceType', 'Patient', 'id', CAST(p.patient_id AS CHAR),
    'identifier', JSON_ARRAY(JSON_OBJECT('type', JSON_OBJECT('text', 'MRN'), 'value', p.mrn)),
    'name', JSON_ARRAY(JSON_OBJECT('family', p.last_name, 'given', JSON_ARRAY(p.first_name))),
    'gender', CASE p.sex WHEN 'M' THEN 'male' WHEN 'F' THEN 'female' WHEN 'Other' THEN 'other' ELSE 'unknown' END,
    'birthDate', DATE_FORMAT(p.dob, '%Y-%m-%d')) AS resource
FROM patients p WHERE p.deleted_at IS NULL;

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_fhir_lab_observation AS
SELECT lr.lab_result_id, e.patient_id, JSON_MERGE_PATCH(JSON_OBJECT(
    'resourceType', 'Observation', 'id', CAST(lr.lab_result_id AS CHAR), 'status', 'final',
    'code', IF(lt.loinc_code IS NULL, JSON_OBJECT('text', lt.test_name),
               JSON_OBJECT('coding', JSON_ARRAY(JSON_OBJECT('system', 'http://loinc.org', 'code', lt.loinc_code)), 'text', lt.test_name)),
    'subject', JSON_OBJECT('reference', CONCAT('Patient/', e.patient_id))),
    IF(lr.result_value REGEXP '^-?[0-9]+([.][0-9]+)?$',
       JSON_OBJECT('valueQuantity', JSON_OBJECT('value', lr.result_value + 0.0, 'unit', COALESCE(lt.unit, ''))),
       JSON_OBJECT('valueString', COALESCE(lr.result_value, 'Not recorded')))) AS resource
FROM lab_results lr
JOIN lab_tests lt ON lt.lab_test_id = lr.lab_test_id
JOIN lab_orders lo ON lo.lab_order_id = lr.lab_order_id
JOIN encounters e ON e.encounter_id = lo.encounter_id;

-- ------------------------------------------------------- Audit logging
-- Same format as his_features.sql, for 21 of the new tables.

DROP TRIGGER IF EXISTS audit_medication_administrations_insert;
DROP TRIGGER IF EXISTS audit_medication_administrations_update;
DROP TRIGGER IF EXISTS audit_medication_administrations_delete;
DROP TRIGGER IF EXISTS audit_medication_dispenses_insert;
DROP TRIGGER IF EXISTS audit_medication_dispenses_update;
DROP TRIGGER IF EXISTS audit_medication_dispenses_delete;
DROP TRIGGER IF EXISTS audit_clinical_alerts_insert;
DROP TRIGGER IF EXISTS audit_clinical_alerts_update;
DROP TRIGGER IF EXISTS audit_clinical_alerts_delete;
DROP TRIGGER IF EXISTS audit_patient_problems_insert;
DROP TRIGGER IF EXISTS audit_patient_problems_update;
DROP TRIGGER IF EXISTS audit_patient_problems_delete;
DROP TRIGGER IF EXISTS audit_patient_immunizations_insert;
DROP TRIGGER IF EXISTS audit_patient_immunizations_update;
DROP TRIGGER IF EXISTS audit_patient_immunizations_delete;
DROP TRIGGER IF EXISTS audit_patient_home_medications_insert;
DROP TRIGGER IF EXISTS audit_patient_home_medications_update;
DROP TRIGGER IF EXISTS audit_patient_home_medications_delete;
DROP TRIGGER IF EXISTS audit_patient_devices_insert;
DROP TRIGGER IF EXISTS audit_patient_devices_update;
DROP TRIGGER IF EXISTS audit_patient_devices_delete;
DROP TRIGGER IF EXISTS audit_imaging_orders_insert;
DROP TRIGGER IF EXISTS audit_imaging_orders_update;
DROP TRIGGER IF EXISTS audit_imaging_orders_delete;
DROP TRIGGER IF EXISTS audit_imaging_reports_insert;
DROP TRIGGER IF EXISTS audit_imaging_reports_update;
DROP TRIGGER IF EXISTS audit_imaging_reports_delete;
DROP TRIGGER IF EXISTS audit_pathology_reports_insert;
DROP TRIGGER IF EXISTS audit_pathology_reports_update;
DROP TRIGGER IF EXISTS audit_pathology_reports_delete;
DROP TRIGGER IF EXISTS audit_surgical_cases_insert;
DROP TRIGGER IF EXISTS audit_surgical_cases_update;
DROP TRIGGER IF EXISTS audit_surgical_cases_delete;
DROP TRIGGER IF EXISTS audit_bed_assignments_insert;
DROP TRIGGER IF EXISTS audit_bed_assignments_update;
DROP TRIGGER IF EXISTS audit_bed_assignments_delete;
DROP TRIGGER IF EXISTS audit_prior_authorizations_insert;
DROP TRIGGER IF EXISTS audit_prior_authorizations_update;
DROP TRIGGER IF EXISTS audit_prior_authorizations_delete;
DROP TRIGGER IF EXISTS audit_claim_lines_insert;
DROP TRIGGER IF EXISTS audit_claim_lines_update;
DROP TRIGGER IF EXISTS audit_claim_lines_delete;
DROP TRIGGER IF EXISTS audit_blood_units_insert;
DROP TRIGGER IF EXISTS audit_blood_units_update;
DROP TRIGGER IF EXISTS audit_blood_units_delete;
DROP TRIGGER IF EXISTS audit_transfusions_insert;
DROP TRIGGER IF EXISTS audit_transfusions_update;
DROP TRIGGER IF EXISTS audit_transfusions_delete;
DROP TRIGGER IF EXISTS audit_patient_blood_types_insert;
DROP TRIGGER IF EXISTS audit_patient_blood_types_update;
DROP TRIGGER IF EXISTS audit_patient_blood_types_delete;
DROP TRIGGER IF EXISTS audit_patient_genetic_results_insert;
DROP TRIGGER IF EXISTS audit_patient_genetic_results_update;
DROP TRIGGER IF EXISTS audit_patient_genetic_results_delete;
DROP TRIGGER IF EXISTS audit_study_enrollments_insert;
DROP TRIGGER IF EXISTS audit_study_enrollments_update;
DROP TRIGGER IF EXISTS audit_study_enrollments_delete;
DROP TRIGGER IF EXISTS audit_safety_events_insert;
DROP TRIGGER IF EXISTS audit_safety_events_update;
DROP TRIGGER IF EXISTS audit_safety_events_delete;
DROP TRIGGER IF EXISTS audit_fee_schedule_items_insert;
DROP TRIGGER IF EXISTS audit_fee_schedule_items_update;
DROP TRIGGER IF EXISTS audit_fee_schedule_items_delete;

DELIMITER ;;
CREATE TRIGGER audit_medication_administrations_insert AFTER INSERT ON medication_administrations FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'medication_administrations', NEW.administration_id, LEFT('administration_id,med_order_id,scheduled_at,status,administered_at,dose_given,route,administered_by_employee_id,witness_employee_id,reason', 255),
    NULL, JSON_OBJECT('administration_id', NEW.administration_id, 'med_order_id', NEW.med_order_id, 'scheduled_at', NEW.scheduled_at, 'status', NEW.status, 'administered_at', NEW.administered_at, 'dose_given', NEW.dose_given, 'route', NEW.route, 'administered_by_employee_id', NEW.administered_by_employee_id, 'witness_employee_id', NEW.witness_employee_id, 'reason', NEW.reason), 'SUCCESS');;

CREATE TRIGGER audit_medication_administrations_update AFTER UPDATE ON medication_administrations FOR EACH ROW
IF NOT (OLD.administration_id <=> NEW.administration_id AND OLD.med_order_id <=> NEW.med_order_id AND OLD.scheduled_at <=> NEW.scheduled_at AND OLD.status <=> NEW.status AND OLD.administered_at <=> NEW.administered_at AND OLD.dose_given <=> NEW.dose_given AND OLD.route <=> NEW.route AND OLD.administered_by_employee_id <=> NEW.administered_by_employee_id AND OLD.witness_employee_id <=> NEW.witness_employee_id AND OLD.reason <=> NEW.reason) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'medication_administrations', NEW.administration_id,
    LEFT(CONCAT_WS(',', IF(OLD.administration_id <=> NEW.administration_id, NULL, 'administration_id'), IF(OLD.med_order_id <=> NEW.med_order_id, NULL, 'med_order_id'), IF(OLD.scheduled_at <=> NEW.scheduled_at, NULL, 'scheduled_at'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.administered_at <=> NEW.administered_at, NULL, 'administered_at'), IF(OLD.dose_given <=> NEW.dose_given, NULL, 'dose_given'), IF(OLD.route <=> NEW.route, NULL, 'route'), IF(OLD.administered_by_employee_id <=> NEW.administered_by_employee_id, NULL, 'administered_by_employee_id'), IF(OLD.witness_employee_id <=> NEW.witness_employee_id, NULL, 'witness_employee_id'), IF(OLD.reason <=> NEW.reason, NULL, 'reason')), 255),
    JSON_OBJECT('administration_id', OLD.administration_id, 'med_order_id', OLD.med_order_id, 'scheduled_at', OLD.scheduled_at, 'status', OLD.status, 'administered_at', OLD.administered_at, 'dose_given', OLD.dose_given, 'route', OLD.route, 'administered_by_employee_id', OLD.administered_by_employee_id, 'witness_employee_id', OLD.witness_employee_id, 'reason', OLD.reason),
    JSON_OBJECT('administration_id', NEW.administration_id, 'med_order_id', NEW.med_order_id, 'scheduled_at', NEW.scheduled_at, 'status', NEW.status, 'administered_at', NEW.administered_at, 'dose_given', NEW.dose_given, 'route', NEW.route, 'administered_by_employee_id', NEW.administered_by_employee_id, 'witness_employee_id', NEW.witness_employee_id, 'reason', NEW.reason), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_medication_administrations_delete AFTER DELETE ON medication_administrations FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'medication_administrations', OLD.administration_id, LEFT('administration_id,med_order_id,scheduled_at,status,administered_at,dose_given,route,administered_by_employee_id,witness_employee_id,reason', 255),
    JSON_OBJECT('administration_id', OLD.administration_id, 'med_order_id', OLD.med_order_id, 'scheduled_at', OLD.scheduled_at, 'status', OLD.status, 'administered_at', OLD.administered_at, 'dose_given', OLD.dose_given, 'route', OLD.route, 'administered_by_employee_id', OLD.administered_by_employee_id, 'witness_employee_id', OLD.witness_employee_id, 'reason', OLD.reason), NULL, 'SUCCESS');;

CREATE TRIGGER audit_medication_dispenses_insert AFTER INSERT ON medication_dispenses FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'medication_dispenses', NEW.dispense_id, LEFT('dispense_id,med_order_id,prescription_id,stock_id,quantity,refill_number,dispensed_by_employee_id', 255),
    NULL, JSON_OBJECT('dispense_id', NEW.dispense_id, 'med_order_id', NEW.med_order_id, 'prescription_id', NEW.prescription_id, 'stock_id', NEW.stock_id, 'quantity', NEW.quantity, 'refill_number', NEW.refill_number, 'dispensed_by_employee_id', NEW.dispensed_by_employee_id), 'SUCCESS');;

CREATE TRIGGER audit_medication_dispenses_update AFTER UPDATE ON medication_dispenses FOR EACH ROW
IF NOT (OLD.dispense_id <=> NEW.dispense_id AND OLD.med_order_id <=> NEW.med_order_id AND OLD.prescription_id <=> NEW.prescription_id AND OLD.stock_id <=> NEW.stock_id AND OLD.quantity <=> NEW.quantity AND OLD.refill_number <=> NEW.refill_number AND OLD.dispensed_by_employee_id <=> NEW.dispensed_by_employee_id) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'medication_dispenses', NEW.dispense_id,
    LEFT(CONCAT_WS(',', IF(OLD.dispense_id <=> NEW.dispense_id, NULL, 'dispense_id'), IF(OLD.med_order_id <=> NEW.med_order_id, NULL, 'med_order_id'), IF(OLD.prescription_id <=> NEW.prescription_id, NULL, 'prescription_id'), IF(OLD.stock_id <=> NEW.stock_id, NULL, 'stock_id'), IF(OLD.quantity <=> NEW.quantity, NULL, 'quantity'), IF(OLD.refill_number <=> NEW.refill_number, NULL, 'refill_number'), IF(OLD.dispensed_by_employee_id <=> NEW.dispensed_by_employee_id, NULL, 'dispensed_by_employee_id')), 255),
    JSON_OBJECT('dispense_id', OLD.dispense_id, 'med_order_id', OLD.med_order_id, 'prescription_id', OLD.prescription_id, 'stock_id', OLD.stock_id, 'quantity', OLD.quantity, 'refill_number', OLD.refill_number, 'dispensed_by_employee_id', OLD.dispensed_by_employee_id),
    JSON_OBJECT('dispense_id', NEW.dispense_id, 'med_order_id', NEW.med_order_id, 'prescription_id', NEW.prescription_id, 'stock_id', NEW.stock_id, 'quantity', NEW.quantity, 'refill_number', NEW.refill_number, 'dispensed_by_employee_id', NEW.dispensed_by_employee_id), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_medication_dispenses_delete AFTER DELETE ON medication_dispenses FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'medication_dispenses', OLD.dispense_id, LEFT('dispense_id,med_order_id,prescription_id,stock_id,quantity,refill_number,dispensed_by_employee_id', 255),
    JSON_OBJECT('dispense_id', OLD.dispense_id, 'med_order_id', OLD.med_order_id, 'prescription_id', OLD.prescription_id, 'stock_id', OLD.stock_id, 'quantity', OLD.quantity, 'refill_number', OLD.refill_number, 'dispensed_by_employee_id', OLD.dispensed_by_employee_id), NULL, 'SUCCESS');;

CREATE TRIGGER audit_clinical_alerts_insert AFTER INSERT ON clinical_alerts FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'clinical_alerts', NEW.alert_id, LEFT('alert_id,patient_id,med_order_id,prescription_id,imaging_order_id,alert_type,alert_key,severity,message,status,reviewed_by_provider_id,reviewed_at,override_reason', 255),
    NULL, JSON_OBJECT('alert_id', NEW.alert_id, 'patient_id', NEW.patient_id, 'med_order_id', NEW.med_order_id, 'prescription_id', NEW.prescription_id, 'imaging_order_id', NEW.imaging_order_id, 'alert_type', NEW.alert_type, 'alert_key', NEW.alert_key, 'severity', NEW.severity, 'message', NEW.message, 'status', NEW.status, 'reviewed_by_provider_id', NEW.reviewed_by_provider_id, 'reviewed_at', NEW.reviewed_at, 'override_reason', NEW.override_reason), 'SUCCESS');;

CREATE TRIGGER audit_clinical_alerts_update AFTER UPDATE ON clinical_alerts FOR EACH ROW
IF NOT (OLD.alert_id <=> NEW.alert_id AND OLD.patient_id <=> NEW.patient_id AND OLD.med_order_id <=> NEW.med_order_id AND OLD.prescription_id <=> NEW.prescription_id AND OLD.imaging_order_id <=> NEW.imaging_order_id AND OLD.alert_type <=> NEW.alert_type AND OLD.alert_key <=> NEW.alert_key AND OLD.severity <=> NEW.severity AND OLD.message <=> NEW.message AND OLD.status <=> NEW.status AND OLD.reviewed_by_provider_id <=> NEW.reviewed_by_provider_id AND OLD.reviewed_at <=> NEW.reviewed_at AND OLD.override_reason <=> NEW.override_reason) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'clinical_alerts', NEW.alert_id,
    LEFT(CONCAT_WS(',', IF(OLD.alert_id <=> NEW.alert_id, NULL, 'alert_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.med_order_id <=> NEW.med_order_id, NULL, 'med_order_id'), IF(OLD.prescription_id <=> NEW.prescription_id, NULL, 'prescription_id'), IF(OLD.imaging_order_id <=> NEW.imaging_order_id, NULL, 'imaging_order_id'), IF(OLD.alert_type <=> NEW.alert_type, NULL, 'alert_type'), IF(OLD.alert_key <=> NEW.alert_key, NULL, 'alert_key'), IF(OLD.severity <=> NEW.severity, NULL, 'severity'), IF(OLD.message <=> NEW.message, NULL, 'message'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.reviewed_by_provider_id <=> NEW.reviewed_by_provider_id, NULL, 'reviewed_by_provider_id'), IF(OLD.reviewed_at <=> NEW.reviewed_at, NULL, 'reviewed_at'), IF(OLD.override_reason <=> NEW.override_reason, NULL, 'override_reason')), 255),
    JSON_OBJECT('alert_id', OLD.alert_id, 'patient_id', OLD.patient_id, 'med_order_id', OLD.med_order_id, 'prescription_id', OLD.prescription_id, 'imaging_order_id', OLD.imaging_order_id, 'alert_type', OLD.alert_type, 'alert_key', OLD.alert_key, 'severity', OLD.severity, 'message', OLD.message, 'status', OLD.status, 'reviewed_by_provider_id', OLD.reviewed_by_provider_id, 'reviewed_at', OLD.reviewed_at, 'override_reason', OLD.override_reason),
    JSON_OBJECT('alert_id', NEW.alert_id, 'patient_id', NEW.patient_id, 'med_order_id', NEW.med_order_id, 'prescription_id', NEW.prescription_id, 'imaging_order_id', NEW.imaging_order_id, 'alert_type', NEW.alert_type, 'alert_key', NEW.alert_key, 'severity', NEW.severity, 'message', NEW.message, 'status', NEW.status, 'reviewed_by_provider_id', NEW.reviewed_by_provider_id, 'reviewed_at', NEW.reviewed_at, 'override_reason', NEW.override_reason), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_clinical_alerts_delete AFTER DELETE ON clinical_alerts FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'clinical_alerts', OLD.alert_id, LEFT('alert_id,patient_id,med_order_id,prescription_id,imaging_order_id,alert_type,alert_key,severity,message,status,reviewed_by_provider_id,reviewed_at,override_reason', 255),
    JSON_OBJECT('alert_id', OLD.alert_id, 'patient_id', OLD.patient_id, 'med_order_id', OLD.med_order_id, 'prescription_id', OLD.prescription_id, 'imaging_order_id', OLD.imaging_order_id, 'alert_type', OLD.alert_type, 'alert_key', OLD.alert_key, 'severity', OLD.severity, 'message', OLD.message, 'status', OLD.status, 'reviewed_by_provider_id', OLD.reviewed_by_provider_id, 'reviewed_at', OLD.reviewed_at, 'override_reason', OLD.override_reason), NULL, 'SUCCESS');;

CREATE TRIGGER audit_patient_problems_insert AFTER INSERT ON patient_problems FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'patient_problems', NEW.problem_id, LEFT('problem_id,patient_id,icd10_code,problem_name,status,onset_date,resolved_date,recorded_by_provider_id', 255),
    NULL, JSON_OBJECT('problem_id', NEW.problem_id, 'patient_id', NEW.patient_id, 'icd10_code', NEW.icd10_code, 'problem_name', NEW.problem_name, 'status', NEW.status, 'onset_date', NEW.onset_date, 'resolved_date', NEW.resolved_date, 'recorded_by_provider_id', NEW.recorded_by_provider_id), 'SUCCESS');;

CREATE TRIGGER audit_patient_problems_update AFTER UPDATE ON patient_problems FOR EACH ROW
IF NOT (OLD.problem_id <=> NEW.problem_id AND OLD.patient_id <=> NEW.patient_id AND OLD.icd10_code <=> NEW.icd10_code AND OLD.problem_name <=> NEW.problem_name AND OLD.status <=> NEW.status AND OLD.onset_date <=> NEW.onset_date AND OLD.resolved_date <=> NEW.resolved_date AND OLD.recorded_by_provider_id <=> NEW.recorded_by_provider_id) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'patient_problems', NEW.problem_id,
    LEFT(CONCAT_WS(',', IF(OLD.problem_id <=> NEW.problem_id, NULL, 'problem_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.icd10_code <=> NEW.icd10_code, NULL, 'icd10_code'), IF(OLD.problem_name <=> NEW.problem_name, NULL, 'problem_name'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.onset_date <=> NEW.onset_date, NULL, 'onset_date'), IF(OLD.resolved_date <=> NEW.resolved_date, NULL, 'resolved_date'), IF(OLD.recorded_by_provider_id <=> NEW.recorded_by_provider_id, NULL, 'recorded_by_provider_id')), 255),
    JSON_OBJECT('problem_id', OLD.problem_id, 'patient_id', OLD.patient_id, 'icd10_code', OLD.icd10_code, 'problem_name', OLD.problem_name, 'status', OLD.status, 'onset_date', OLD.onset_date, 'resolved_date', OLD.resolved_date, 'recorded_by_provider_id', OLD.recorded_by_provider_id),
    JSON_OBJECT('problem_id', NEW.problem_id, 'patient_id', NEW.patient_id, 'icd10_code', NEW.icd10_code, 'problem_name', NEW.problem_name, 'status', NEW.status, 'onset_date', NEW.onset_date, 'resolved_date', NEW.resolved_date, 'recorded_by_provider_id', NEW.recorded_by_provider_id), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_patient_problems_delete AFTER DELETE ON patient_problems FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'patient_problems', OLD.problem_id, LEFT('problem_id,patient_id,icd10_code,problem_name,status,onset_date,resolved_date,recorded_by_provider_id', 255),
    JSON_OBJECT('problem_id', OLD.problem_id, 'patient_id', OLD.patient_id, 'icd10_code', OLD.icd10_code, 'problem_name', OLD.problem_name, 'status', OLD.status, 'onset_date', OLD.onset_date, 'resolved_date', OLD.resolved_date, 'recorded_by_provider_id', OLD.recorded_by_provider_id), NULL, 'SUCCESS');;

CREATE TRIGGER audit_patient_immunizations_insert AFTER INSERT ON patient_immunizations FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'patient_immunizations', NEW.immunization_id, LEFT('immunization_id,patient_id,encounter_id,vaccine_id,dose_number,administered_on,lot_number,lot_expiration,body_site,administered_by_employee_id,information_source', 255),
    NULL, JSON_OBJECT('immunization_id', NEW.immunization_id, 'patient_id', NEW.patient_id, 'encounter_id', NEW.encounter_id, 'vaccine_id', NEW.vaccine_id, 'dose_number', NEW.dose_number, 'administered_on', NEW.administered_on, 'lot_number', NEW.lot_number, 'lot_expiration', NEW.lot_expiration, 'body_site', NEW.body_site, 'administered_by_employee_id', NEW.administered_by_employee_id, 'information_source', NEW.information_source), 'SUCCESS');;

CREATE TRIGGER audit_patient_immunizations_update AFTER UPDATE ON patient_immunizations FOR EACH ROW
IF NOT (OLD.immunization_id <=> NEW.immunization_id AND OLD.patient_id <=> NEW.patient_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.vaccine_id <=> NEW.vaccine_id AND OLD.dose_number <=> NEW.dose_number AND OLD.administered_on <=> NEW.administered_on AND OLD.lot_number <=> NEW.lot_number AND OLD.lot_expiration <=> NEW.lot_expiration AND OLD.body_site <=> NEW.body_site AND OLD.administered_by_employee_id <=> NEW.administered_by_employee_id AND OLD.information_source <=> NEW.information_source) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'patient_immunizations', NEW.immunization_id,
    LEFT(CONCAT_WS(',', IF(OLD.immunization_id <=> NEW.immunization_id, NULL, 'immunization_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.vaccine_id <=> NEW.vaccine_id, NULL, 'vaccine_id'), IF(OLD.dose_number <=> NEW.dose_number, NULL, 'dose_number'), IF(OLD.administered_on <=> NEW.administered_on, NULL, 'administered_on'), IF(OLD.lot_number <=> NEW.lot_number, NULL, 'lot_number'), IF(OLD.lot_expiration <=> NEW.lot_expiration, NULL, 'lot_expiration'), IF(OLD.body_site <=> NEW.body_site, NULL, 'body_site'), IF(OLD.administered_by_employee_id <=> NEW.administered_by_employee_id, NULL, 'administered_by_employee_id'), IF(OLD.information_source <=> NEW.information_source, NULL, 'information_source')), 255),
    JSON_OBJECT('immunization_id', OLD.immunization_id, 'patient_id', OLD.patient_id, 'encounter_id', OLD.encounter_id, 'vaccine_id', OLD.vaccine_id, 'dose_number', OLD.dose_number, 'administered_on', OLD.administered_on, 'lot_number', OLD.lot_number, 'lot_expiration', OLD.lot_expiration, 'body_site', OLD.body_site, 'administered_by_employee_id', OLD.administered_by_employee_id, 'information_source', OLD.information_source),
    JSON_OBJECT('immunization_id', NEW.immunization_id, 'patient_id', NEW.patient_id, 'encounter_id', NEW.encounter_id, 'vaccine_id', NEW.vaccine_id, 'dose_number', NEW.dose_number, 'administered_on', NEW.administered_on, 'lot_number', NEW.lot_number, 'lot_expiration', NEW.lot_expiration, 'body_site', NEW.body_site, 'administered_by_employee_id', NEW.administered_by_employee_id, 'information_source', NEW.information_source), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_patient_immunizations_delete AFTER DELETE ON patient_immunizations FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'patient_immunizations', OLD.immunization_id, LEFT('immunization_id,patient_id,encounter_id,vaccine_id,dose_number,administered_on,lot_number,lot_expiration,body_site,administered_by_employee_id,information_source', 255),
    JSON_OBJECT('immunization_id', OLD.immunization_id, 'patient_id', OLD.patient_id, 'encounter_id', OLD.encounter_id, 'vaccine_id', OLD.vaccine_id, 'dose_number', OLD.dose_number, 'administered_on', OLD.administered_on, 'lot_number', OLD.lot_number, 'lot_expiration', OLD.lot_expiration, 'body_site', OLD.body_site, 'administered_by_employee_id', OLD.administered_by_employee_id, 'information_source', OLD.information_source), NULL, 'SUCCESS');;

CREATE TRIGGER audit_patient_home_medications_insert AFTER INSERT ON patient_home_medications FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'patient_home_medications', NEW.home_medication_id, LEFT('home_medication_id,patient_id,medication_id,dose,frequency,started_on,stopped_on,information_source,reconciled_by_provider_id,reconciled_at', 255),
    NULL, JSON_OBJECT('home_medication_id', NEW.home_medication_id, 'patient_id', NEW.patient_id, 'medication_id', NEW.medication_id, 'dose', NEW.dose, 'frequency', NEW.frequency, 'started_on', NEW.started_on, 'stopped_on', NEW.stopped_on, 'information_source', NEW.information_source, 'reconciled_by_provider_id', NEW.reconciled_by_provider_id, 'reconciled_at', NEW.reconciled_at), 'SUCCESS');;

CREATE TRIGGER audit_patient_home_medications_update AFTER UPDATE ON patient_home_medications FOR EACH ROW
IF NOT (OLD.home_medication_id <=> NEW.home_medication_id AND OLD.patient_id <=> NEW.patient_id AND OLD.medication_id <=> NEW.medication_id AND OLD.dose <=> NEW.dose AND OLD.frequency <=> NEW.frequency AND OLD.started_on <=> NEW.started_on AND OLD.stopped_on <=> NEW.stopped_on AND OLD.information_source <=> NEW.information_source AND OLD.reconciled_by_provider_id <=> NEW.reconciled_by_provider_id AND OLD.reconciled_at <=> NEW.reconciled_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'patient_home_medications', NEW.home_medication_id,
    LEFT(CONCAT_WS(',', IF(OLD.home_medication_id <=> NEW.home_medication_id, NULL, 'home_medication_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.medication_id <=> NEW.medication_id, NULL, 'medication_id'), IF(OLD.dose <=> NEW.dose, NULL, 'dose'), IF(OLD.frequency <=> NEW.frequency, NULL, 'frequency'), IF(OLD.started_on <=> NEW.started_on, NULL, 'started_on'), IF(OLD.stopped_on <=> NEW.stopped_on, NULL, 'stopped_on'), IF(OLD.information_source <=> NEW.information_source, NULL, 'information_source'), IF(OLD.reconciled_by_provider_id <=> NEW.reconciled_by_provider_id, NULL, 'reconciled_by_provider_id'), IF(OLD.reconciled_at <=> NEW.reconciled_at, NULL, 'reconciled_at')), 255),
    JSON_OBJECT('home_medication_id', OLD.home_medication_id, 'patient_id', OLD.patient_id, 'medication_id', OLD.medication_id, 'dose', OLD.dose, 'frequency', OLD.frequency, 'started_on', OLD.started_on, 'stopped_on', OLD.stopped_on, 'information_source', OLD.information_source, 'reconciled_by_provider_id', OLD.reconciled_by_provider_id, 'reconciled_at', OLD.reconciled_at),
    JSON_OBJECT('home_medication_id', NEW.home_medication_id, 'patient_id', NEW.patient_id, 'medication_id', NEW.medication_id, 'dose', NEW.dose, 'frequency', NEW.frequency, 'started_on', NEW.started_on, 'stopped_on', NEW.stopped_on, 'information_source', NEW.information_source, 'reconciled_by_provider_id', NEW.reconciled_by_provider_id, 'reconciled_at', NEW.reconciled_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_patient_home_medications_delete AFTER DELETE ON patient_home_medications FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'patient_home_medications', OLD.home_medication_id, LEFT('home_medication_id,patient_id,medication_id,dose,frequency,started_on,stopped_on,information_source,reconciled_by_provider_id,reconciled_at', 255),
    JSON_OBJECT('home_medication_id', OLD.home_medication_id, 'patient_id', OLD.patient_id, 'medication_id', OLD.medication_id, 'dose', OLD.dose, 'frequency', OLD.frequency, 'started_on', OLD.started_on, 'stopped_on', OLD.stopped_on, 'information_source', OLD.information_source, 'reconciled_by_provider_id', OLD.reconciled_by_provider_id, 'reconciled_at', OLD.reconciled_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_patient_devices_insert AFTER INSERT ON patient_devices FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'patient_devices', NEW.patient_device_id, LEFT('patient_device_id,patient_id,surgical_case_id,device_type,udi,manufacturer,serial_number,implanted_on,removed_on,mri_safety', 255),
    NULL, JSON_OBJECT('patient_device_id', NEW.patient_device_id, 'patient_id', NEW.patient_id, 'surgical_case_id', NEW.surgical_case_id, 'device_type', NEW.device_type, 'udi', NEW.udi, 'manufacturer', NEW.manufacturer, 'serial_number', NEW.serial_number, 'implanted_on', NEW.implanted_on, 'removed_on', NEW.removed_on, 'mri_safety', NEW.mri_safety), 'SUCCESS');;

CREATE TRIGGER audit_patient_devices_update AFTER UPDATE ON patient_devices FOR EACH ROW
IF NOT (OLD.patient_device_id <=> NEW.patient_device_id AND OLD.patient_id <=> NEW.patient_id AND OLD.surgical_case_id <=> NEW.surgical_case_id AND OLD.device_type <=> NEW.device_type AND OLD.udi <=> NEW.udi AND OLD.manufacturer <=> NEW.manufacturer AND OLD.serial_number <=> NEW.serial_number AND OLD.implanted_on <=> NEW.implanted_on AND OLD.removed_on <=> NEW.removed_on AND OLD.mri_safety <=> NEW.mri_safety) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'patient_devices', NEW.patient_device_id,
    LEFT(CONCAT_WS(',', IF(OLD.patient_device_id <=> NEW.patient_device_id, NULL, 'patient_device_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.surgical_case_id <=> NEW.surgical_case_id, NULL, 'surgical_case_id'), IF(OLD.device_type <=> NEW.device_type, NULL, 'device_type'), IF(OLD.udi <=> NEW.udi, NULL, 'udi'), IF(OLD.manufacturer <=> NEW.manufacturer, NULL, 'manufacturer'), IF(OLD.serial_number <=> NEW.serial_number, NULL, 'serial_number'), IF(OLD.implanted_on <=> NEW.implanted_on, NULL, 'implanted_on'), IF(OLD.removed_on <=> NEW.removed_on, NULL, 'removed_on'), IF(OLD.mri_safety <=> NEW.mri_safety, NULL, 'mri_safety')), 255),
    JSON_OBJECT('patient_device_id', OLD.patient_device_id, 'patient_id', OLD.patient_id, 'surgical_case_id', OLD.surgical_case_id, 'device_type', OLD.device_type, 'udi', OLD.udi, 'manufacturer', OLD.manufacturer, 'serial_number', OLD.serial_number, 'implanted_on', OLD.implanted_on, 'removed_on', OLD.removed_on, 'mri_safety', OLD.mri_safety),
    JSON_OBJECT('patient_device_id', NEW.patient_device_id, 'patient_id', NEW.patient_id, 'surgical_case_id', NEW.surgical_case_id, 'device_type', NEW.device_type, 'udi', NEW.udi, 'manufacturer', NEW.manufacturer, 'serial_number', NEW.serial_number, 'implanted_on', NEW.implanted_on, 'removed_on', NEW.removed_on, 'mri_safety', NEW.mri_safety), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_patient_devices_delete AFTER DELETE ON patient_devices FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'patient_devices', OLD.patient_device_id, LEFT('patient_device_id,patient_id,surgical_case_id,device_type,udi,manufacturer,serial_number,implanted_on,removed_on,mri_safety', 255),
    JSON_OBJECT('patient_device_id', OLD.patient_device_id, 'patient_id', OLD.patient_id, 'surgical_case_id', OLD.surgical_case_id, 'device_type', OLD.device_type, 'udi', OLD.udi, 'manufacturer', OLD.manufacturer, 'serial_number', OLD.serial_number, 'implanted_on', OLD.implanted_on, 'removed_on', OLD.removed_on, 'mri_safety', OLD.mri_safety), NULL, 'SUCCESS');;

CREATE TRIGGER audit_imaging_orders_insert AFTER INSERT ON imaging_orders FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'imaging_orders', NEW.imaging_order_id, LEFT('imaging_order_id,encounter_id,imaging_procedure_id,ordered_by_provider_id,priority,reason,status,scheduled_at', 255),
    NULL, JSON_OBJECT('imaging_order_id', NEW.imaging_order_id, 'encounter_id', NEW.encounter_id, 'imaging_procedure_id', NEW.imaging_procedure_id, 'ordered_by_provider_id', NEW.ordered_by_provider_id, 'priority', NEW.priority, 'reason', NEW.reason, 'status', NEW.status, 'scheduled_at', NEW.scheduled_at), 'SUCCESS');;

CREATE TRIGGER audit_imaging_orders_update AFTER UPDATE ON imaging_orders FOR EACH ROW
IF NOT (OLD.imaging_order_id <=> NEW.imaging_order_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.imaging_procedure_id <=> NEW.imaging_procedure_id AND OLD.ordered_by_provider_id <=> NEW.ordered_by_provider_id AND OLD.priority <=> NEW.priority AND OLD.reason <=> NEW.reason AND OLD.status <=> NEW.status AND OLD.scheduled_at <=> NEW.scheduled_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'imaging_orders', NEW.imaging_order_id,
    LEFT(CONCAT_WS(',', IF(OLD.imaging_order_id <=> NEW.imaging_order_id, NULL, 'imaging_order_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.imaging_procedure_id <=> NEW.imaging_procedure_id, NULL, 'imaging_procedure_id'), IF(OLD.ordered_by_provider_id <=> NEW.ordered_by_provider_id, NULL, 'ordered_by_provider_id'), IF(OLD.priority <=> NEW.priority, NULL, 'priority'), IF(OLD.reason <=> NEW.reason, NULL, 'reason'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.scheduled_at <=> NEW.scheduled_at, NULL, 'scheduled_at')), 255),
    JSON_OBJECT('imaging_order_id', OLD.imaging_order_id, 'encounter_id', OLD.encounter_id, 'imaging_procedure_id', OLD.imaging_procedure_id, 'ordered_by_provider_id', OLD.ordered_by_provider_id, 'priority', OLD.priority, 'reason', OLD.reason, 'status', OLD.status, 'scheduled_at', OLD.scheduled_at),
    JSON_OBJECT('imaging_order_id', NEW.imaging_order_id, 'encounter_id', NEW.encounter_id, 'imaging_procedure_id', NEW.imaging_procedure_id, 'ordered_by_provider_id', NEW.ordered_by_provider_id, 'priority', NEW.priority, 'reason', NEW.reason, 'status', NEW.status, 'scheduled_at', NEW.scheduled_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_imaging_orders_delete AFTER DELETE ON imaging_orders FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'imaging_orders', OLD.imaging_order_id, LEFT('imaging_order_id,encounter_id,imaging_procedure_id,ordered_by_provider_id,priority,reason,status,scheduled_at', 255),
    JSON_OBJECT('imaging_order_id', OLD.imaging_order_id, 'encounter_id', OLD.encounter_id, 'imaging_procedure_id', OLD.imaging_procedure_id, 'ordered_by_provider_id', OLD.ordered_by_provider_id, 'priority', OLD.priority, 'reason', OLD.reason, 'status', OLD.status, 'scheduled_at', OLD.scheduled_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_imaging_reports_insert AFTER INSERT ON imaging_reports FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'imaging_reports', NEW.imaging_report_id, LEFT('imaging_report_id,imaging_study_id,radiologist_provider_id,findings,impression,status,is_critical,critical_notified_provider_id,critical_notified_at', 255),
    NULL, JSON_OBJECT('imaging_report_id', NEW.imaging_report_id, 'imaging_study_id', NEW.imaging_study_id, 'radiologist_provider_id', NEW.radiologist_provider_id, 'findings', NEW.findings, 'impression', NEW.impression, 'status', NEW.status, 'is_critical', NEW.is_critical, 'critical_notified_provider_id', NEW.critical_notified_provider_id, 'critical_notified_at', NEW.critical_notified_at), 'SUCCESS');;

CREATE TRIGGER audit_imaging_reports_update AFTER UPDATE ON imaging_reports FOR EACH ROW
IF NOT (OLD.imaging_report_id <=> NEW.imaging_report_id AND OLD.imaging_study_id <=> NEW.imaging_study_id AND OLD.radiologist_provider_id <=> NEW.radiologist_provider_id AND OLD.findings <=> NEW.findings AND OLD.impression <=> NEW.impression AND OLD.status <=> NEW.status AND OLD.is_critical <=> NEW.is_critical AND OLD.critical_notified_provider_id <=> NEW.critical_notified_provider_id AND OLD.critical_notified_at <=> NEW.critical_notified_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'imaging_reports', NEW.imaging_report_id,
    LEFT(CONCAT_WS(',', IF(OLD.imaging_report_id <=> NEW.imaging_report_id, NULL, 'imaging_report_id'), IF(OLD.imaging_study_id <=> NEW.imaging_study_id, NULL, 'imaging_study_id'), IF(OLD.radiologist_provider_id <=> NEW.radiologist_provider_id, NULL, 'radiologist_provider_id'), IF(OLD.findings <=> NEW.findings, NULL, 'findings'), IF(OLD.impression <=> NEW.impression, NULL, 'impression'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.is_critical <=> NEW.is_critical, NULL, 'is_critical'), IF(OLD.critical_notified_provider_id <=> NEW.critical_notified_provider_id, NULL, 'critical_notified_provider_id'), IF(OLD.critical_notified_at <=> NEW.critical_notified_at, NULL, 'critical_notified_at')), 255),
    JSON_OBJECT('imaging_report_id', OLD.imaging_report_id, 'imaging_study_id', OLD.imaging_study_id, 'radiologist_provider_id', OLD.radiologist_provider_id, 'findings', OLD.findings, 'impression', OLD.impression, 'status', OLD.status, 'is_critical', OLD.is_critical, 'critical_notified_provider_id', OLD.critical_notified_provider_id, 'critical_notified_at', OLD.critical_notified_at),
    JSON_OBJECT('imaging_report_id', NEW.imaging_report_id, 'imaging_study_id', NEW.imaging_study_id, 'radiologist_provider_id', NEW.radiologist_provider_id, 'findings', NEW.findings, 'impression', NEW.impression, 'status', NEW.status, 'is_critical', NEW.is_critical, 'critical_notified_provider_id', NEW.critical_notified_provider_id, 'critical_notified_at', NEW.critical_notified_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_imaging_reports_delete AFTER DELETE ON imaging_reports FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'imaging_reports', OLD.imaging_report_id, LEFT('imaging_report_id,imaging_study_id,radiologist_provider_id,findings,impression,status,is_critical,critical_notified_provider_id,critical_notified_at', 255),
    JSON_OBJECT('imaging_report_id', OLD.imaging_report_id, 'imaging_study_id', OLD.imaging_study_id, 'radiologist_provider_id', OLD.radiologist_provider_id, 'findings', OLD.findings, 'impression', OLD.impression, 'status', OLD.status, 'is_critical', OLD.is_critical, 'critical_notified_provider_id', OLD.critical_notified_provider_id, 'critical_notified_at', OLD.critical_notified_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_pathology_reports_insert AFTER INSERT ON pathology_reports FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'pathology_reports', NEW.pathology_report_id, LEFT('pathology_report_id,specimen_id,pathologist_provider_id,gross_description,microscopic_description,diagnosis,status', 255),
    NULL, JSON_OBJECT('pathology_report_id', NEW.pathology_report_id, 'specimen_id', NEW.specimen_id, 'pathologist_provider_id', NEW.pathologist_provider_id, 'gross_description', NEW.gross_description, 'microscopic_description', NEW.microscopic_description, 'diagnosis', NEW.diagnosis, 'status', NEW.status), 'SUCCESS');;

CREATE TRIGGER audit_pathology_reports_update AFTER UPDATE ON pathology_reports FOR EACH ROW
IF NOT (OLD.pathology_report_id <=> NEW.pathology_report_id AND OLD.specimen_id <=> NEW.specimen_id AND OLD.pathologist_provider_id <=> NEW.pathologist_provider_id AND OLD.gross_description <=> NEW.gross_description AND OLD.microscopic_description <=> NEW.microscopic_description AND OLD.diagnosis <=> NEW.diagnosis AND OLD.status <=> NEW.status) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'pathology_reports', NEW.pathology_report_id,
    LEFT(CONCAT_WS(',', IF(OLD.pathology_report_id <=> NEW.pathology_report_id, NULL, 'pathology_report_id'), IF(OLD.specimen_id <=> NEW.specimen_id, NULL, 'specimen_id'), IF(OLD.pathologist_provider_id <=> NEW.pathologist_provider_id, NULL, 'pathologist_provider_id'), IF(OLD.gross_description <=> NEW.gross_description, NULL, 'gross_description'), IF(OLD.microscopic_description <=> NEW.microscopic_description, NULL, 'microscopic_description'), IF(OLD.diagnosis <=> NEW.diagnosis, NULL, 'diagnosis'), IF(OLD.status <=> NEW.status, NULL, 'status')), 255),
    JSON_OBJECT('pathology_report_id', OLD.pathology_report_id, 'specimen_id', OLD.specimen_id, 'pathologist_provider_id', OLD.pathologist_provider_id, 'gross_description', OLD.gross_description, 'microscopic_description', OLD.microscopic_description, 'diagnosis', OLD.diagnosis, 'status', OLD.status),
    JSON_OBJECT('pathology_report_id', NEW.pathology_report_id, 'specimen_id', NEW.specimen_id, 'pathologist_provider_id', NEW.pathologist_provider_id, 'gross_description', NEW.gross_description, 'microscopic_description', NEW.microscopic_description, 'diagnosis', NEW.diagnosis, 'status', NEW.status), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_pathology_reports_delete AFTER DELETE ON pathology_reports FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'pathology_reports', OLD.pathology_report_id, LEFT('pathology_report_id,specimen_id,pathologist_provider_id,gross_description,microscopic_description,diagnosis,status', 255),
    JSON_OBJECT('pathology_report_id', OLD.pathology_report_id, 'specimen_id', OLD.specimen_id, 'pathologist_provider_id', OLD.pathologist_provider_id, 'gross_description', OLD.gross_description, 'microscopic_description', OLD.microscopic_description, 'diagnosis', OLD.diagnosis, 'status', OLD.status), NULL, 'SUCCESS');;

CREATE TRIGGER audit_surgical_cases_insert AFTER INSERT ON surgical_cases FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'surgical_cases', NEW.surgical_case_id, LEFT('surgical_case_id,encounter_id,room_id,primary_surgeon_id,cpt_code,procedure_name,body_side,priority,scheduled_start,scheduled_end,actual_start,actual_end,status,cancel_reason', 255),
    NULL, JSON_OBJECT('surgical_case_id', NEW.surgical_case_id, 'encounter_id', NEW.encounter_id, 'room_id', NEW.room_id, 'primary_surgeon_id', NEW.primary_surgeon_id, 'cpt_code', NEW.cpt_code, 'procedure_name', NEW.procedure_name, 'body_side', NEW.body_side, 'priority', NEW.priority, 'scheduled_start', NEW.scheduled_start, 'scheduled_end', NEW.scheduled_end, 'actual_start', NEW.actual_start, 'actual_end', NEW.actual_end, 'status', NEW.status, 'cancel_reason', NEW.cancel_reason), 'SUCCESS');;

CREATE TRIGGER audit_surgical_cases_update AFTER UPDATE ON surgical_cases FOR EACH ROW
IF NOT (OLD.surgical_case_id <=> NEW.surgical_case_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.room_id <=> NEW.room_id AND OLD.primary_surgeon_id <=> NEW.primary_surgeon_id AND OLD.cpt_code <=> NEW.cpt_code AND OLD.procedure_name <=> NEW.procedure_name AND OLD.body_side <=> NEW.body_side AND OLD.priority <=> NEW.priority AND OLD.scheduled_start <=> NEW.scheduled_start AND OLD.scheduled_end <=> NEW.scheduled_end AND OLD.actual_start <=> NEW.actual_start AND OLD.actual_end <=> NEW.actual_end AND OLD.status <=> NEW.status AND OLD.cancel_reason <=> NEW.cancel_reason) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'surgical_cases', NEW.surgical_case_id,
    LEFT(CONCAT_WS(',', IF(OLD.surgical_case_id <=> NEW.surgical_case_id, NULL, 'surgical_case_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.room_id <=> NEW.room_id, NULL, 'room_id'), IF(OLD.primary_surgeon_id <=> NEW.primary_surgeon_id, NULL, 'primary_surgeon_id'), IF(OLD.cpt_code <=> NEW.cpt_code, NULL, 'cpt_code'), IF(OLD.procedure_name <=> NEW.procedure_name, NULL, 'procedure_name'), IF(OLD.body_side <=> NEW.body_side, NULL, 'body_side'), IF(OLD.priority <=> NEW.priority, NULL, 'priority'), IF(OLD.scheduled_start <=> NEW.scheduled_start, NULL, 'scheduled_start'), IF(OLD.scheduled_end <=> NEW.scheduled_end, NULL, 'scheduled_end'), IF(OLD.actual_start <=> NEW.actual_start, NULL, 'actual_start'), IF(OLD.actual_end <=> NEW.actual_end, NULL, 'actual_end'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.cancel_reason <=> NEW.cancel_reason, NULL, 'cancel_reason')), 255),
    JSON_OBJECT('surgical_case_id', OLD.surgical_case_id, 'encounter_id', OLD.encounter_id, 'room_id', OLD.room_id, 'primary_surgeon_id', OLD.primary_surgeon_id, 'cpt_code', OLD.cpt_code, 'procedure_name', OLD.procedure_name, 'body_side', OLD.body_side, 'priority', OLD.priority, 'scheduled_start', OLD.scheduled_start, 'scheduled_end', OLD.scheduled_end, 'actual_start', OLD.actual_start, 'actual_end', OLD.actual_end, 'status', OLD.status, 'cancel_reason', OLD.cancel_reason),
    JSON_OBJECT('surgical_case_id', NEW.surgical_case_id, 'encounter_id', NEW.encounter_id, 'room_id', NEW.room_id, 'primary_surgeon_id', NEW.primary_surgeon_id, 'cpt_code', NEW.cpt_code, 'procedure_name', NEW.procedure_name, 'body_side', NEW.body_side, 'priority', NEW.priority, 'scheduled_start', NEW.scheduled_start, 'scheduled_end', NEW.scheduled_end, 'actual_start', NEW.actual_start, 'actual_end', NEW.actual_end, 'status', NEW.status, 'cancel_reason', NEW.cancel_reason), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_surgical_cases_delete AFTER DELETE ON surgical_cases FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'surgical_cases', OLD.surgical_case_id, LEFT('surgical_case_id,encounter_id,room_id,primary_surgeon_id,cpt_code,procedure_name,body_side,priority,scheduled_start,scheduled_end,actual_start,actual_end,status,cancel_reason', 255),
    JSON_OBJECT('surgical_case_id', OLD.surgical_case_id, 'encounter_id', OLD.encounter_id, 'room_id', OLD.room_id, 'primary_surgeon_id', OLD.primary_surgeon_id, 'cpt_code', OLD.cpt_code, 'procedure_name', OLD.procedure_name, 'body_side', OLD.body_side, 'priority', OLD.priority, 'scheduled_start', OLD.scheduled_start, 'scheduled_end', OLD.scheduled_end, 'actual_start', OLD.actual_start, 'actual_end', OLD.actual_end, 'status', OLD.status, 'cancel_reason', OLD.cancel_reason), NULL, 'SUCCESS');;

CREATE TRIGGER audit_bed_assignments_insert AFTER INSERT ON bed_assignments FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'bed_assignments', NEW.bed_assignment_id, LEFT('bed_assignment_id,encounter_id,bed_id,assigned_at,released_at,assigned_by_user_id,move_reason', 255),
    NULL, JSON_OBJECT('bed_assignment_id', NEW.bed_assignment_id, 'encounter_id', NEW.encounter_id, 'bed_id', NEW.bed_id, 'assigned_at', NEW.assigned_at, 'released_at', NEW.released_at, 'assigned_by_user_id', NEW.assigned_by_user_id, 'move_reason', NEW.move_reason), 'SUCCESS');;

CREATE TRIGGER audit_bed_assignments_update AFTER UPDATE ON bed_assignments FOR EACH ROW
IF NOT (OLD.bed_assignment_id <=> NEW.bed_assignment_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.bed_id <=> NEW.bed_id AND OLD.assigned_at <=> NEW.assigned_at AND OLD.released_at <=> NEW.released_at AND OLD.assigned_by_user_id <=> NEW.assigned_by_user_id AND OLD.move_reason <=> NEW.move_reason) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'bed_assignments', NEW.bed_assignment_id,
    LEFT(CONCAT_WS(',', IF(OLD.bed_assignment_id <=> NEW.bed_assignment_id, NULL, 'bed_assignment_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.bed_id <=> NEW.bed_id, NULL, 'bed_id'), IF(OLD.assigned_at <=> NEW.assigned_at, NULL, 'assigned_at'), IF(OLD.released_at <=> NEW.released_at, NULL, 'released_at'), IF(OLD.assigned_by_user_id <=> NEW.assigned_by_user_id, NULL, 'assigned_by_user_id'), IF(OLD.move_reason <=> NEW.move_reason, NULL, 'move_reason')), 255),
    JSON_OBJECT('bed_assignment_id', OLD.bed_assignment_id, 'encounter_id', OLD.encounter_id, 'bed_id', OLD.bed_id, 'assigned_at', OLD.assigned_at, 'released_at', OLD.released_at, 'assigned_by_user_id', OLD.assigned_by_user_id, 'move_reason', OLD.move_reason),
    JSON_OBJECT('bed_assignment_id', NEW.bed_assignment_id, 'encounter_id', NEW.encounter_id, 'bed_id', NEW.bed_id, 'assigned_at', NEW.assigned_at, 'released_at', NEW.released_at, 'assigned_by_user_id', NEW.assigned_by_user_id, 'move_reason', NEW.move_reason), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_bed_assignments_delete AFTER DELETE ON bed_assignments FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'bed_assignments', OLD.bed_assignment_id, LEFT('bed_assignment_id,encounter_id,bed_id,assigned_at,released_at,assigned_by_user_id,move_reason', 255),
    JSON_OBJECT('bed_assignment_id', OLD.bed_assignment_id, 'encounter_id', OLD.encounter_id, 'bed_id', OLD.bed_id, 'assigned_at', OLD.assigned_at, 'released_at', OLD.released_at, 'assigned_by_user_id', OLD.assigned_by_user_id, 'move_reason', OLD.move_reason), NULL, 'SUCCESS');;

CREATE TRIGGER audit_prior_authorizations_insert AFTER INSERT ON prior_authorizations FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'prior_authorizations', NEW.authorization_id, LEFT('authorization_id,patient_id,insurance_id,code,requested_by_provider_id,status,authorization_number,valid_from,valid_to,denial_reason', 255),
    NULL, JSON_OBJECT('authorization_id', NEW.authorization_id, 'patient_id', NEW.patient_id, 'insurance_id', NEW.insurance_id, 'code', NEW.code, 'requested_by_provider_id', NEW.requested_by_provider_id, 'status', NEW.status, 'authorization_number', NEW.authorization_number, 'valid_from', NEW.valid_from, 'valid_to', NEW.valid_to, 'denial_reason', NEW.denial_reason), 'SUCCESS');;

CREATE TRIGGER audit_prior_authorizations_update AFTER UPDATE ON prior_authorizations FOR EACH ROW
IF NOT (OLD.authorization_id <=> NEW.authorization_id AND OLD.patient_id <=> NEW.patient_id AND OLD.insurance_id <=> NEW.insurance_id AND OLD.code <=> NEW.code AND OLD.requested_by_provider_id <=> NEW.requested_by_provider_id AND OLD.status <=> NEW.status AND OLD.authorization_number <=> NEW.authorization_number AND OLD.valid_from <=> NEW.valid_from AND OLD.valid_to <=> NEW.valid_to AND OLD.denial_reason <=> NEW.denial_reason) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'prior_authorizations', NEW.authorization_id,
    LEFT(CONCAT_WS(',', IF(OLD.authorization_id <=> NEW.authorization_id, NULL, 'authorization_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.insurance_id <=> NEW.insurance_id, NULL, 'insurance_id'), IF(OLD.code <=> NEW.code, NULL, 'code'), IF(OLD.requested_by_provider_id <=> NEW.requested_by_provider_id, NULL, 'requested_by_provider_id'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.authorization_number <=> NEW.authorization_number, NULL, 'authorization_number'), IF(OLD.valid_from <=> NEW.valid_from, NULL, 'valid_from'), IF(OLD.valid_to <=> NEW.valid_to, NULL, 'valid_to'), IF(OLD.denial_reason <=> NEW.denial_reason, NULL, 'denial_reason')), 255),
    JSON_OBJECT('authorization_id', OLD.authorization_id, 'patient_id', OLD.patient_id, 'insurance_id', OLD.insurance_id, 'code', OLD.code, 'requested_by_provider_id', OLD.requested_by_provider_id, 'status', OLD.status, 'authorization_number', OLD.authorization_number, 'valid_from', OLD.valid_from, 'valid_to', OLD.valid_to, 'denial_reason', OLD.denial_reason),
    JSON_OBJECT('authorization_id', NEW.authorization_id, 'patient_id', NEW.patient_id, 'insurance_id', NEW.insurance_id, 'code', NEW.code, 'requested_by_provider_id', NEW.requested_by_provider_id, 'status', NEW.status, 'authorization_number', NEW.authorization_number, 'valid_from', NEW.valid_from, 'valid_to', NEW.valid_to, 'denial_reason', NEW.denial_reason), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_prior_authorizations_delete AFTER DELETE ON prior_authorizations FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'prior_authorizations', OLD.authorization_id, LEFT('authorization_id,patient_id,insurance_id,code,requested_by_provider_id,status,authorization_number,valid_from,valid_to,denial_reason', 255),
    JSON_OBJECT('authorization_id', OLD.authorization_id, 'patient_id', OLD.patient_id, 'insurance_id', OLD.insurance_id, 'code', OLD.code, 'requested_by_provider_id', OLD.requested_by_provider_id, 'status', OLD.status, 'authorization_number', OLD.authorization_number, 'valid_from', OLD.valid_from, 'valid_to', OLD.valid_to, 'denial_reason', OLD.denial_reason), NULL, 'SUCCESS');;

CREATE TRIGGER audit_claim_lines_insert AFTER INSERT ON claim_lines FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'claim_lines', NEW.claim_line_id, LEFT('claim_line_id,claim_id,line_number,charge_id,code,description,service_date,billed_amount,expected_amount,paid_amount,patient_owes,status,denial_code', 255),
    NULL, JSON_OBJECT('claim_line_id', NEW.claim_line_id, 'claim_id', NEW.claim_id, 'line_number', NEW.line_number, 'charge_id', NEW.charge_id, 'code', NEW.code, 'description', NEW.description, 'service_date', NEW.service_date, 'billed_amount', NEW.billed_amount, 'expected_amount', NEW.expected_amount, 'paid_amount', NEW.paid_amount, 'patient_owes', NEW.patient_owes, 'status', NEW.status, 'denial_code', NEW.denial_code), 'SUCCESS');;

CREATE TRIGGER audit_claim_lines_update AFTER UPDATE ON claim_lines FOR EACH ROW
IF NOT (OLD.claim_line_id <=> NEW.claim_line_id AND OLD.claim_id <=> NEW.claim_id AND OLD.line_number <=> NEW.line_number AND OLD.charge_id <=> NEW.charge_id AND OLD.code <=> NEW.code AND OLD.description <=> NEW.description AND OLD.service_date <=> NEW.service_date AND OLD.billed_amount <=> NEW.billed_amount AND OLD.expected_amount <=> NEW.expected_amount AND OLD.paid_amount <=> NEW.paid_amount AND OLD.patient_owes <=> NEW.patient_owes AND OLD.status <=> NEW.status AND OLD.denial_code <=> NEW.denial_code) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'claim_lines', NEW.claim_line_id,
    LEFT(CONCAT_WS(',', IF(OLD.claim_line_id <=> NEW.claim_line_id, NULL, 'claim_line_id'), IF(OLD.claim_id <=> NEW.claim_id, NULL, 'claim_id'), IF(OLD.line_number <=> NEW.line_number, NULL, 'line_number'), IF(OLD.charge_id <=> NEW.charge_id, NULL, 'charge_id'), IF(OLD.code <=> NEW.code, NULL, 'code'), IF(OLD.description <=> NEW.description, NULL, 'description'), IF(OLD.service_date <=> NEW.service_date, NULL, 'service_date'), IF(OLD.billed_amount <=> NEW.billed_amount, NULL, 'billed_amount'), IF(OLD.expected_amount <=> NEW.expected_amount, NULL, 'expected_amount'), IF(OLD.paid_amount <=> NEW.paid_amount, NULL, 'paid_amount'), IF(OLD.patient_owes <=> NEW.patient_owes, NULL, 'patient_owes'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.denial_code <=> NEW.denial_code, NULL, 'denial_code')), 255),
    JSON_OBJECT('claim_line_id', OLD.claim_line_id, 'claim_id', OLD.claim_id, 'line_number', OLD.line_number, 'charge_id', OLD.charge_id, 'code', OLD.code, 'description', OLD.description, 'service_date', OLD.service_date, 'billed_amount', OLD.billed_amount, 'expected_amount', OLD.expected_amount, 'paid_amount', OLD.paid_amount, 'patient_owes', OLD.patient_owes, 'status', OLD.status, 'denial_code', OLD.denial_code),
    JSON_OBJECT('claim_line_id', NEW.claim_line_id, 'claim_id', NEW.claim_id, 'line_number', NEW.line_number, 'charge_id', NEW.charge_id, 'code', NEW.code, 'description', NEW.description, 'service_date', NEW.service_date, 'billed_amount', NEW.billed_amount, 'expected_amount', NEW.expected_amount, 'paid_amount', NEW.paid_amount, 'patient_owes', NEW.patient_owes, 'status', NEW.status, 'denial_code', NEW.denial_code), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_claim_lines_delete AFTER DELETE ON claim_lines FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'claim_lines', OLD.claim_line_id, LEFT('claim_line_id,claim_id,line_number,charge_id,code,description,service_date,billed_amount,expected_amount,paid_amount,patient_owes,status,denial_code', 255),
    JSON_OBJECT('claim_line_id', OLD.claim_line_id, 'claim_id', OLD.claim_id, 'line_number', OLD.line_number, 'charge_id', OLD.charge_id, 'code', OLD.code, 'description', OLD.description, 'service_date', OLD.service_date, 'billed_amount', OLD.billed_amount, 'expected_amount', OLD.expected_amount, 'paid_amount', OLD.paid_amount, 'patient_owes', OLD.patient_owes, 'status', OLD.status, 'denial_code', OLD.denial_code), NULL, 'SUCCESS');;

CREATE TRIGGER audit_blood_units_insert AFTER INSERT ON blood_units FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'blood_units', NEW.blood_unit_id, LEFT('blood_unit_id,unit_number,facility_id,component,abo_group,rh_factor,collected_on,expires_at,status', 255),
    NULL, JSON_OBJECT('blood_unit_id', NEW.blood_unit_id, 'unit_number', NEW.unit_number, 'facility_id', NEW.facility_id, 'component', NEW.component, 'abo_group', NEW.abo_group, 'rh_factor', NEW.rh_factor, 'collected_on', NEW.collected_on, 'expires_at', NEW.expires_at, 'status', NEW.status), 'SUCCESS');;

CREATE TRIGGER audit_blood_units_update AFTER UPDATE ON blood_units FOR EACH ROW
IF NOT (OLD.blood_unit_id <=> NEW.blood_unit_id AND OLD.unit_number <=> NEW.unit_number AND OLD.facility_id <=> NEW.facility_id AND OLD.component <=> NEW.component AND OLD.abo_group <=> NEW.abo_group AND OLD.rh_factor <=> NEW.rh_factor AND OLD.collected_on <=> NEW.collected_on AND OLD.expires_at <=> NEW.expires_at AND OLD.status <=> NEW.status) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'blood_units', NEW.blood_unit_id,
    LEFT(CONCAT_WS(',', IF(OLD.blood_unit_id <=> NEW.blood_unit_id, NULL, 'blood_unit_id'), IF(OLD.unit_number <=> NEW.unit_number, NULL, 'unit_number'), IF(OLD.facility_id <=> NEW.facility_id, NULL, 'facility_id'), IF(OLD.component <=> NEW.component, NULL, 'component'), IF(OLD.abo_group <=> NEW.abo_group, NULL, 'abo_group'), IF(OLD.rh_factor <=> NEW.rh_factor, NULL, 'rh_factor'), IF(OLD.collected_on <=> NEW.collected_on, NULL, 'collected_on'), IF(OLD.expires_at <=> NEW.expires_at, NULL, 'expires_at'), IF(OLD.status <=> NEW.status, NULL, 'status')), 255),
    JSON_OBJECT('blood_unit_id', OLD.blood_unit_id, 'unit_number', OLD.unit_number, 'facility_id', OLD.facility_id, 'component', OLD.component, 'abo_group', OLD.abo_group, 'rh_factor', OLD.rh_factor, 'collected_on', OLD.collected_on, 'expires_at', OLD.expires_at, 'status', OLD.status),
    JSON_OBJECT('blood_unit_id', NEW.blood_unit_id, 'unit_number', NEW.unit_number, 'facility_id', NEW.facility_id, 'component', NEW.component, 'abo_group', NEW.abo_group, 'rh_factor', NEW.rh_factor, 'collected_on', NEW.collected_on, 'expires_at', NEW.expires_at, 'status', NEW.status), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_blood_units_delete AFTER DELETE ON blood_units FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'blood_units', OLD.blood_unit_id, LEFT('blood_unit_id,unit_number,facility_id,component,abo_group,rh_factor,collected_on,expires_at,status', 255),
    JSON_OBJECT('blood_unit_id', OLD.blood_unit_id, 'unit_number', OLD.unit_number, 'facility_id', OLD.facility_id, 'component', OLD.component, 'abo_group', OLD.abo_group, 'rh_factor', OLD.rh_factor, 'collected_on', OLD.collected_on, 'expires_at', OLD.expires_at, 'status', OLD.status), NULL, 'SUCCESS');;

CREATE TRIGGER audit_transfusions_insert AFTER INSERT ON transfusions FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'transfusions', NEW.transfusion_id, LEFT('transfusion_id,encounter_id,blood_unit_id,ordered_by_provider_id,crossmatch_result,administered_by_employee_id,verified_by_employee_id,started_at,ended_at,reaction', 255),
    NULL, JSON_OBJECT('transfusion_id', NEW.transfusion_id, 'encounter_id', NEW.encounter_id, 'blood_unit_id', NEW.blood_unit_id, 'ordered_by_provider_id', NEW.ordered_by_provider_id, 'crossmatch_result', NEW.crossmatch_result, 'administered_by_employee_id', NEW.administered_by_employee_id, 'verified_by_employee_id', NEW.verified_by_employee_id, 'started_at', NEW.started_at, 'ended_at', NEW.ended_at, 'reaction', NEW.reaction), 'SUCCESS');;

CREATE TRIGGER audit_transfusions_update AFTER UPDATE ON transfusions FOR EACH ROW
IF NOT (OLD.transfusion_id <=> NEW.transfusion_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.blood_unit_id <=> NEW.blood_unit_id AND OLD.ordered_by_provider_id <=> NEW.ordered_by_provider_id AND OLD.crossmatch_result <=> NEW.crossmatch_result AND OLD.administered_by_employee_id <=> NEW.administered_by_employee_id AND OLD.verified_by_employee_id <=> NEW.verified_by_employee_id AND OLD.started_at <=> NEW.started_at AND OLD.ended_at <=> NEW.ended_at AND OLD.reaction <=> NEW.reaction) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'transfusions', NEW.transfusion_id,
    LEFT(CONCAT_WS(',', IF(OLD.transfusion_id <=> NEW.transfusion_id, NULL, 'transfusion_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.blood_unit_id <=> NEW.blood_unit_id, NULL, 'blood_unit_id'), IF(OLD.ordered_by_provider_id <=> NEW.ordered_by_provider_id, NULL, 'ordered_by_provider_id'), IF(OLD.crossmatch_result <=> NEW.crossmatch_result, NULL, 'crossmatch_result'), IF(OLD.administered_by_employee_id <=> NEW.administered_by_employee_id, NULL, 'administered_by_employee_id'), IF(OLD.verified_by_employee_id <=> NEW.verified_by_employee_id, NULL, 'verified_by_employee_id'), IF(OLD.started_at <=> NEW.started_at, NULL, 'started_at'), IF(OLD.ended_at <=> NEW.ended_at, NULL, 'ended_at'), IF(OLD.reaction <=> NEW.reaction, NULL, 'reaction')), 255),
    JSON_OBJECT('transfusion_id', OLD.transfusion_id, 'encounter_id', OLD.encounter_id, 'blood_unit_id', OLD.blood_unit_id, 'ordered_by_provider_id', OLD.ordered_by_provider_id, 'crossmatch_result', OLD.crossmatch_result, 'administered_by_employee_id', OLD.administered_by_employee_id, 'verified_by_employee_id', OLD.verified_by_employee_id, 'started_at', OLD.started_at, 'ended_at', OLD.ended_at, 'reaction', OLD.reaction),
    JSON_OBJECT('transfusion_id', NEW.transfusion_id, 'encounter_id', NEW.encounter_id, 'blood_unit_id', NEW.blood_unit_id, 'ordered_by_provider_id', NEW.ordered_by_provider_id, 'crossmatch_result', NEW.crossmatch_result, 'administered_by_employee_id', NEW.administered_by_employee_id, 'verified_by_employee_id', NEW.verified_by_employee_id, 'started_at', NEW.started_at, 'ended_at', NEW.ended_at, 'reaction', NEW.reaction), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_transfusions_delete AFTER DELETE ON transfusions FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'transfusions', OLD.transfusion_id, LEFT('transfusion_id,encounter_id,blood_unit_id,ordered_by_provider_id,crossmatch_result,administered_by_employee_id,verified_by_employee_id,started_at,ended_at,reaction', 255),
    JSON_OBJECT('transfusion_id', OLD.transfusion_id, 'encounter_id', OLD.encounter_id, 'blood_unit_id', OLD.blood_unit_id, 'ordered_by_provider_id', OLD.ordered_by_provider_id, 'crossmatch_result', OLD.crossmatch_result, 'administered_by_employee_id', OLD.administered_by_employee_id, 'verified_by_employee_id', OLD.verified_by_employee_id, 'started_at', OLD.started_at, 'ended_at', OLD.ended_at, 'reaction', OLD.reaction), NULL, 'SUCCESS');;

CREATE TRIGGER audit_patient_blood_types_insert AFTER INSERT ON patient_blood_types FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'patient_blood_types', NEW.patient_id, LEFT('patient_id,abo_group,rh_factor,antibodies,confirmed_at', 255),
    NULL, JSON_OBJECT('patient_id', NEW.patient_id, 'abo_group', NEW.abo_group, 'rh_factor', NEW.rh_factor, 'antibodies', NEW.antibodies, 'confirmed_at', NEW.confirmed_at), 'SUCCESS');;

CREATE TRIGGER audit_patient_blood_types_update AFTER UPDATE ON patient_blood_types FOR EACH ROW
IF NOT (OLD.patient_id <=> NEW.patient_id AND OLD.abo_group <=> NEW.abo_group AND OLD.rh_factor <=> NEW.rh_factor AND OLD.antibodies <=> NEW.antibodies AND OLD.confirmed_at <=> NEW.confirmed_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'patient_blood_types', NEW.patient_id,
    LEFT(CONCAT_WS(',', IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.abo_group <=> NEW.abo_group, NULL, 'abo_group'), IF(OLD.rh_factor <=> NEW.rh_factor, NULL, 'rh_factor'), IF(OLD.antibodies <=> NEW.antibodies, NULL, 'antibodies'), IF(OLD.confirmed_at <=> NEW.confirmed_at, NULL, 'confirmed_at')), 255),
    JSON_OBJECT('patient_id', OLD.patient_id, 'abo_group', OLD.abo_group, 'rh_factor', OLD.rh_factor, 'antibodies', OLD.antibodies, 'confirmed_at', OLD.confirmed_at),
    JSON_OBJECT('patient_id', NEW.patient_id, 'abo_group', NEW.abo_group, 'rh_factor', NEW.rh_factor, 'antibodies', NEW.antibodies, 'confirmed_at', NEW.confirmed_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_patient_blood_types_delete AFTER DELETE ON patient_blood_types FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'patient_blood_types', OLD.patient_id, LEFT('patient_id,abo_group,rh_factor,antibodies,confirmed_at', 255),
    JSON_OBJECT('patient_id', OLD.patient_id, 'abo_group', OLD.abo_group, 'rh_factor', OLD.rh_factor, 'antibodies', OLD.antibodies, 'confirmed_at', OLD.confirmed_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_patient_genetic_results_insert AFTER INSERT ON patient_genetic_results FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'patient_genetic_results', NEW.genetic_result_id, LEFT('genetic_result_id,patient_id,genetic_order_id,gene,genotype,phenotype,reported_on', 255),
    NULL, JSON_OBJECT('genetic_result_id', NEW.genetic_result_id, 'patient_id', NEW.patient_id, 'genetic_order_id', NEW.genetic_order_id, 'gene', NEW.gene, 'genotype', NEW.genotype, 'phenotype', NEW.phenotype, 'reported_on', NEW.reported_on), 'SUCCESS');;

CREATE TRIGGER audit_patient_genetic_results_update AFTER UPDATE ON patient_genetic_results FOR EACH ROW
IF NOT (OLD.genetic_result_id <=> NEW.genetic_result_id AND OLD.patient_id <=> NEW.patient_id AND OLD.genetic_order_id <=> NEW.genetic_order_id AND OLD.gene <=> NEW.gene AND OLD.genotype <=> NEW.genotype AND OLD.phenotype <=> NEW.phenotype AND OLD.reported_on <=> NEW.reported_on) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'patient_genetic_results', NEW.genetic_result_id,
    LEFT(CONCAT_WS(',', IF(OLD.genetic_result_id <=> NEW.genetic_result_id, NULL, 'genetic_result_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.genetic_order_id <=> NEW.genetic_order_id, NULL, 'genetic_order_id'), IF(OLD.gene <=> NEW.gene, NULL, 'gene'), IF(OLD.genotype <=> NEW.genotype, NULL, 'genotype'), IF(OLD.phenotype <=> NEW.phenotype, NULL, 'phenotype'), IF(OLD.reported_on <=> NEW.reported_on, NULL, 'reported_on')), 255),
    JSON_OBJECT('genetic_result_id', OLD.genetic_result_id, 'patient_id', OLD.patient_id, 'genetic_order_id', OLD.genetic_order_id, 'gene', OLD.gene, 'genotype', OLD.genotype, 'phenotype', OLD.phenotype, 'reported_on', OLD.reported_on),
    JSON_OBJECT('genetic_result_id', NEW.genetic_result_id, 'patient_id', NEW.patient_id, 'genetic_order_id', NEW.genetic_order_id, 'gene', NEW.gene, 'genotype', NEW.genotype, 'phenotype', NEW.phenotype, 'reported_on', NEW.reported_on), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_patient_genetic_results_delete AFTER DELETE ON patient_genetic_results FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'patient_genetic_results', OLD.genetic_result_id, LEFT('genetic_result_id,patient_id,genetic_order_id,gene,genotype,phenotype,reported_on', 255),
    JSON_OBJECT('genetic_result_id', OLD.genetic_result_id, 'patient_id', OLD.patient_id, 'genetic_order_id', OLD.genetic_order_id, 'gene', OLD.gene, 'genotype', OLD.genotype, 'phenotype', OLD.phenotype, 'reported_on', OLD.reported_on), NULL, 'SUCCESS');;

CREATE TRIGGER audit_study_enrollments_insert AFTER INSERT ON study_enrollments FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'study_enrollments', NEW.enrollment_id, LEFT('enrollment_id,study_id,patient_id,consent_id,subject_code,study_arm,enrolled_on,status,ended_on,withdrawal_reason', 255),
    NULL, JSON_OBJECT('enrollment_id', NEW.enrollment_id, 'study_id', NEW.study_id, 'patient_id', NEW.patient_id, 'consent_id', NEW.consent_id, 'subject_code', NEW.subject_code, 'study_arm', NEW.study_arm, 'enrolled_on', NEW.enrolled_on, 'status', NEW.status, 'ended_on', NEW.ended_on, 'withdrawal_reason', NEW.withdrawal_reason), 'SUCCESS');;

CREATE TRIGGER audit_study_enrollments_update AFTER UPDATE ON study_enrollments FOR EACH ROW
IF NOT (OLD.enrollment_id <=> NEW.enrollment_id AND OLD.study_id <=> NEW.study_id AND OLD.patient_id <=> NEW.patient_id AND OLD.consent_id <=> NEW.consent_id AND OLD.subject_code <=> NEW.subject_code AND OLD.study_arm <=> NEW.study_arm AND OLD.enrolled_on <=> NEW.enrolled_on AND OLD.status <=> NEW.status AND OLD.ended_on <=> NEW.ended_on AND OLD.withdrawal_reason <=> NEW.withdrawal_reason) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'study_enrollments', NEW.enrollment_id,
    LEFT(CONCAT_WS(',', IF(OLD.enrollment_id <=> NEW.enrollment_id, NULL, 'enrollment_id'), IF(OLD.study_id <=> NEW.study_id, NULL, 'study_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.consent_id <=> NEW.consent_id, NULL, 'consent_id'), IF(OLD.subject_code <=> NEW.subject_code, NULL, 'subject_code'), IF(OLD.study_arm <=> NEW.study_arm, NULL, 'study_arm'), IF(OLD.enrolled_on <=> NEW.enrolled_on, NULL, 'enrolled_on'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.ended_on <=> NEW.ended_on, NULL, 'ended_on'), IF(OLD.withdrawal_reason <=> NEW.withdrawal_reason, NULL, 'withdrawal_reason')), 255),
    JSON_OBJECT('enrollment_id', OLD.enrollment_id, 'study_id', OLD.study_id, 'patient_id', OLD.patient_id, 'consent_id', OLD.consent_id, 'subject_code', OLD.subject_code, 'study_arm', OLD.study_arm, 'enrolled_on', OLD.enrolled_on, 'status', OLD.status, 'ended_on', OLD.ended_on, 'withdrawal_reason', OLD.withdrawal_reason),
    JSON_OBJECT('enrollment_id', NEW.enrollment_id, 'study_id', NEW.study_id, 'patient_id', NEW.patient_id, 'consent_id', NEW.consent_id, 'subject_code', NEW.subject_code, 'study_arm', NEW.study_arm, 'enrolled_on', NEW.enrolled_on, 'status', NEW.status, 'ended_on', NEW.ended_on, 'withdrawal_reason', NEW.withdrawal_reason), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_study_enrollments_delete AFTER DELETE ON study_enrollments FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'study_enrollments', OLD.enrollment_id, LEFT('enrollment_id,study_id,patient_id,consent_id,subject_code,study_arm,enrolled_on,status,ended_on,withdrawal_reason', 255),
    JSON_OBJECT('enrollment_id', OLD.enrollment_id, 'study_id', OLD.study_id, 'patient_id', OLD.patient_id, 'consent_id', OLD.consent_id, 'subject_code', OLD.subject_code, 'study_arm', OLD.study_arm, 'enrolled_on', OLD.enrolled_on, 'status', OLD.status, 'ended_on', OLD.ended_on, 'withdrawal_reason', OLD.withdrawal_reason), NULL, 'SUCCESS');;

CREATE TRIGGER audit_safety_events_insert AFTER INSERT ON safety_events FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'safety_events', NEW.safety_event_id, LEFT('safety_event_id,facility_id,patient_id,encounter_id,event_type,harm_level,description,occurred_at,reported_by_employee_id,status,corrective_action', 255),
    NULL, JSON_OBJECT('safety_event_id', NEW.safety_event_id, 'facility_id', NEW.facility_id, 'patient_id', NEW.patient_id, 'encounter_id', NEW.encounter_id, 'event_type', NEW.event_type, 'harm_level', NEW.harm_level, 'description', NEW.description, 'occurred_at', NEW.occurred_at, 'reported_by_employee_id', NEW.reported_by_employee_id, 'status', NEW.status, 'corrective_action', NEW.corrective_action), 'SUCCESS');;

CREATE TRIGGER audit_safety_events_update AFTER UPDATE ON safety_events FOR EACH ROW
IF NOT (OLD.safety_event_id <=> NEW.safety_event_id AND OLD.facility_id <=> NEW.facility_id AND OLD.patient_id <=> NEW.patient_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.event_type <=> NEW.event_type AND OLD.harm_level <=> NEW.harm_level AND OLD.description <=> NEW.description AND OLD.occurred_at <=> NEW.occurred_at AND OLD.reported_by_employee_id <=> NEW.reported_by_employee_id AND OLD.status <=> NEW.status AND OLD.corrective_action <=> NEW.corrective_action) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'safety_events', NEW.safety_event_id,
    LEFT(CONCAT_WS(',', IF(OLD.safety_event_id <=> NEW.safety_event_id, NULL, 'safety_event_id'), IF(OLD.facility_id <=> NEW.facility_id, NULL, 'facility_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.event_type <=> NEW.event_type, NULL, 'event_type'), IF(OLD.harm_level <=> NEW.harm_level, NULL, 'harm_level'), IF(OLD.description <=> NEW.description, NULL, 'description'), IF(OLD.occurred_at <=> NEW.occurred_at, NULL, 'occurred_at'), IF(OLD.reported_by_employee_id <=> NEW.reported_by_employee_id, NULL, 'reported_by_employee_id'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.corrective_action <=> NEW.corrective_action, NULL, 'corrective_action')), 255),
    JSON_OBJECT('safety_event_id', OLD.safety_event_id, 'facility_id', OLD.facility_id, 'patient_id', OLD.patient_id, 'encounter_id', OLD.encounter_id, 'event_type', OLD.event_type, 'harm_level', OLD.harm_level, 'description', OLD.description, 'occurred_at', OLD.occurred_at, 'reported_by_employee_id', OLD.reported_by_employee_id, 'status', OLD.status, 'corrective_action', OLD.corrective_action),
    JSON_OBJECT('safety_event_id', NEW.safety_event_id, 'facility_id', NEW.facility_id, 'patient_id', NEW.patient_id, 'encounter_id', NEW.encounter_id, 'event_type', NEW.event_type, 'harm_level', NEW.harm_level, 'description', NEW.description, 'occurred_at', NEW.occurred_at, 'reported_by_employee_id', NEW.reported_by_employee_id, 'status', NEW.status, 'corrective_action', NEW.corrective_action), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_safety_events_delete AFTER DELETE ON safety_events FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'safety_events', OLD.safety_event_id, LEFT('safety_event_id,facility_id,patient_id,encounter_id,event_type,harm_level,description,occurred_at,reported_by_employee_id,status,corrective_action', 255),
    JSON_OBJECT('safety_event_id', OLD.safety_event_id, 'facility_id', OLD.facility_id, 'patient_id', OLD.patient_id, 'encounter_id', OLD.encounter_id, 'event_type', OLD.event_type, 'harm_level', OLD.harm_level, 'description', OLD.description, 'occurred_at', OLD.occurred_at, 'reported_by_employee_id', OLD.reported_by_employee_id, 'status', OLD.status, 'corrective_action', OLD.corrective_action), NULL, 'SUCCESS');;

CREATE TRIGGER audit_fee_schedule_items_insert AFTER INSERT ON fee_schedule_items FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'fee_schedule_items', NEW.fee_schedule_id, LEFT('fee_schedule_id,code,description,price,requires_authorization', 255),
    NULL, JSON_OBJECT('fee_schedule_id', NEW.fee_schedule_id, 'code', NEW.code, 'description', NEW.description, 'price', NEW.price, 'requires_authorization', NEW.requires_authorization), 'SUCCESS');;

CREATE TRIGGER audit_fee_schedule_items_update AFTER UPDATE ON fee_schedule_items FOR EACH ROW
IF NOT (OLD.fee_schedule_id <=> NEW.fee_schedule_id AND OLD.code <=> NEW.code AND OLD.description <=> NEW.description AND OLD.price <=> NEW.price AND OLD.requires_authorization <=> NEW.requires_authorization) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'fee_schedule_items', NEW.fee_schedule_id,
    LEFT(CONCAT_WS(',', IF(OLD.fee_schedule_id <=> NEW.fee_schedule_id, NULL, 'fee_schedule_id'), IF(OLD.code <=> NEW.code, NULL, 'code'), IF(OLD.description <=> NEW.description, NULL, 'description'), IF(OLD.price <=> NEW.price, NULL, 'price'), IF(OLD.requires_authorization <=> NEW.requires_authorization, NULL, 'requires_authorization')), 255),
    JSON_OBJECT('fee_schedule_id', OLD.fee_schedule_id, 'code', OLD.code, 'description', OLD.description, 'price', OLD.price, 'requires_authorization', OLD.requires_authorization),
    JSON_OBJECT('fee_schedule_id', NEW.fee_schedule_id, 'code', NEW.code, 'description', NEW.description, 'price', NEW.price, 'requires_authorization', NEW.requires_authorization), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_fee_schedule_items_delete AFTER DELETE ON fee_schedule_items FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'fee_schedule_items', OLD.fee_schedule_id, LEFT('fee_schedule_id,code,description,price,requires_authorization', 255),
    JSON_OBJECT('fee_schedule_id', OLD.fee_schedule_id, 'code', OLD.code, 'description', OLD.description, 'price', OLD.price, 'requires_authorization', OLD.requires_authorization), NULL, 'SUCCESS');;
DELIMITER ;

-- The helpers are only needed while this file runs.
DROP PROCEDURE sp_add_column;
DROP PROCEDURE sp_add_index;
DROP PROCEDURE sp_drop_index;
DROP PROCEDURE sp_add_fk;
