-- Made-up sample data for his_expansion.sql. Optional.
--
--   mysql -u root -p < his_expansion_sample_data.sql
--
-- Run once, after his_sample_data_corrections.sql and his_expansion.sql, on a database
-- that holds only the sample data from dump.sql. It stops
-- without changing anything if it was already loaded. Dates are relative to today.

USE `hospital_information_system`;

DROP PROCEDURE IF EXISTS sp_sample_guard;
DELIMITER ;;
CREATE PROCEDURE sp_sample_guard()
IF EXISTS (SELECT 1 FROM facilities WHERE facility_id > 1) OR (SELECT COUNT(*) FROM patients) <> 100 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sample data is already loaded, or this is not the sample database';
END IF;;
DELIMITER ;
CALL sp_sample_guard();
DROP PROCEDURE sp_sample_guard;

-- ----------------------------------------------------- Hospitals and beds
INSERT INTO facilities (facility_id, facility_code, facility_name, facility_type, parent_facility_id, city, state) VALUES
(2, 'NORTH', 'North Hospital', 'Hospital', NULL, 'Carmel', 'IN'),
(3, 'RIVER', 'Riverside Clinic', 'Clinic', 1, 'Indianapolis', 'IN'),
(4, 'NSURG', 'North Surgery Center', 'Surgery Center', 2, 'Carmel', 'IN');

INSERT INTO departments (facility_id, department_name) VALUES
(2, 'General Surgery'), (2, 'Inpatient Services'), (3, 'Outpatient Clinic'), (4, 'General Surgery');
INSERT INTO rooms (facility_id, department_id, room_number, room_type)
SELECT d.facility_id, d.department_id, x.room_number, x.room_type
FROM (SELECT 2 AS f, 'Inpatient Services' AS d, 'N-201' AS room_number, 'Inpatient' AS room_type
      UNION ALL SELECT 2, 'Inpatient Services', 'N-202', 'Inpatient' UNION ALL SELECT 2, 'Inpatient Services', 'N-ICU1', 'ICU'
      UNION ALL SELECT 2, 'General Surgery', 'N-OR1', 'OR' UNION ALL SELECT 4, 'General Surgery', 'S-OR1', 'OR'
      UNION ALL SELECT 3, 'Outpatient Clinic', 'R-101', 'Exam') x
JOIN departments d ON d.facility_id = x.f AND d.department_name = x.d;
INSERT INTO beds (room_id, bed_label)
SELECT r.room_id, l.label FROM rooms r CROSS JOIN (SELECT 'A' AS label UNION ALL SELECT 'B') l
WHERE r.room_number IN ('N-201', 'N-202') UNION ALL SELECT room_id, 'A' FROM rooms WHERE room_number = 'N-ICU1';

INSERT INTO employee_facilities (employee_id, facility_id, is_primary, start_date)
SELECT employee_id, 1, 1, hire_date FROM employees;
INSERT INTO employee_facilities (employee_id, facility_id, start_date) VALUES
(8, 2, CURDATE() - INTERVAL 200 DAY), (9, 2, CURDATE() - INTERVAL 200 DAY), (8, 4, CURDATE() - INTERVAL 90 DAY),
(12, 2, CURDATE() - INTERVAL 100 DAY), (1, 3, CURDATE() - INTERVAL 300 DAY);
INSERT INTO patient_identifiers (patient_id, facility_id, identifier_system, identifier_value) VALUES
(3, 2, 'North Hospital MRN', 'N-000301'), (7, 2, 'North Hospital MRN', 'N-000302'), (24, NULL, 'Partner hospital MRN', 'PH-88120');

-- The dump lists several open inpatients in the same room. The earliest gets the
-- bed; the others show up in v_patients_awaiting_bed.
CREATE TEMPORARY TABLE sample_beds AS
SELECT e.encounter_id, b.bed_id, e.admit_datetime
FROM (SELECT encounter_id, room_id, admit_datetime, ROW_NUMBER() OVER (PARTITION BY room_id ORDER BY admit_datetime, encounter_id) AS n
      FROM encounters WHERE status = 'Open' AND encounter_type = 'Inpatient' AND deleted_at IS NULL) e
JOIN (SELECT bed_id, room_id, ROW_NUMBER() OVER (PARTITION BY room_id ORDER BY bed_label) AS n
      FROM beds WHERE deleted_at IS NULL) b ON b.room_id = e.room_id AND b.n = e.n;
INSERT INTO bed_assignments (encounter_id, bed_id, assigned_at, move_reason)
SELECT encounter_id, bed_id, admit_datetime, 'Admission' FROM sample_beds;
DROP TEMPORARY TABLE sample_beds;
-- Two waiting patients are placed at North Hospital.
SET @icu_bed = (SELECT b.bed_id FROM beds b JOIN rooms r USING (room_id) WHERE r.room_number = 'N-ICU1');
SET @ward_bed = (SELECT b.bed_id FROM beds b JOIN rooms r USING (room_id) WHERE r.room_number = 'N-201' AND b.bed_label = 'A');
CALL sp_assign_bed(28, @icu_bed, 'Main Hospital ICU is full');
CALL sp_assign_bed(31, @ward_bed, 'Main Hospital ward is full');

-- -------------------------------------------------- Long-term health record
INSERT INTO patient_problems (patient_id, icd10_code, problem_name, onset_date, recorded_by_provider_id)
SELECT e.patient_id, d.icd10_code, MIN(i.description), DATE(MIN(d.diagnosed_datetime)), MIN(d.diagnosed_by_provider_id)
FROM diagnoses d JOIN encounters e ON e.encounter_id = d.encounter_id JOIN icd10_codes i ON i.icd10_code = d.icd10_code
WHERE d.icd10_code IN ('I10','E11.9','I25.10','G40.909','C50.919','C34.90','K21.9','M16.9','I49.9')
GROUP BY e.patient_id, d.icd10_code;

INSERT INTO patient_immunizations (patient_id, vaccine_id, dose_number, administered_on, lot_number, lot_expiration, body_site, administered_by_employee_id, information_source)
SELECT x.patient_id, v.vaccine_id, x.dose, CURDATE() - INTERVAL x.days DAY, x.lot, IF(x.lot IS NULL, NULL, CURDATE() + INTERVAL 180 DAY), x.site, x.emp, x.src
FROM (SELECT 1 AS patient_id, '140' AS cvx, 1 AS dose, 60 AS days, 'FLU-2201' AS lot, 'Left arm' AS site, 10 AS emp, 'Given here' AS src
      UNION ALL SELECT 2,'140',1,55,'FLU-2201','Right arm',11,'Given here' UNION ALL SELECT 12,'216',1,120,'PCV-0091','Left arm',10,'Given here'
      UNION ALL SELECT 16,'187',1,200,'ZOS-1180','Left arm',12,'Given here' UNION ALL SELECT 16,'187',2,110,'ZOS-1192','Left arm',12,'Given here'
      UNION ALL SELECT 4,'115',1,1500,NULL,NULL,NULL,'State registry' UNION ALL SELECT 24,'43',3,2400,NULL,NULL,NULL,'Patient report') x
JOIN vaccines v ON v.cvx_code = x.cvx;

INSERT INTO patient_family_history (patient_id, relationship, icd10_code, condition_name, age_at_onset) VALUES
(24, 'Mother', 'C50.919', 'Breast cancer', 48), (24, 'Sister', 'C50.919', 'Breast cancer', 44),
(7, 'Father', 'I25.10', 'Coronary artery disease', 55), (12, 'Mother', 'E11.9', 'Type 2 diabetes', 50);
INSERT INTO patient_social_history (patient_id, recorded_on, smoking_status, alcohol_use, housing_need, food_need, transport_need, occupation) VALUES
(3, CURDATE() - INTERVAL 30 DAY, 'Former', 'Occasional', 0, 0, 0, 'Teacher'), (7, CURDATE() - INTERVAL 30 DAY, 'Current every day', 'Moderate', 0, 0, 1, 'Truck driver'),
(12, CURDATE() - INTERVAL 20 DAY, 'Never', 'None', 0, 1, 1, 'Retired'), (31, CURDATE() - INTERVAL 15 DAY, 'Former', 'None', 0, 0, 0, 'Electrician');
INSERT INTO patient_assessments (patient_id, encounter_id, assessment_name, score, interpretation, assessed_by_employee_id, assessed_at) VALUES
(3, 3, 'Morse Fall Scale', 55, 'High fall risk', 10, NOW() - INTERVAL 2 DAY), (7, 7, 'Pain scale 0-10', 6, 'Moderate pain', 11, NOW() - INTERVAL 1 DAY),
(12, NULL, 'PHQ-9', 4, 'Minimal symptoms', 19, NOW() - INTERVAL 20 DAY);
INSERT INTO patient_goals (patient_id, problem_id, goal_text, target_date, status, created_by_provider_id)
SELECT patient_id, problem_id, 'Lower hemoglobin A1C to below 7%', CURDATE() + INTERVAL 90 DAY, 'In Progress', 1
FROM patient_problems WHERE icd10_code = 'E11.9' ORDER BY problem_id LIMIT 3;
INSERT INTO patient_care_team (patient_id, employee_id, care_role, start_date) VALUES
(3, 4, 'Oncologist', CURDATE() - INTERVAL 40 DAY), (3, 57, 'Case manager', CURDATE() - INTERVAL 40 DAY),
(7, 3, 'Cardiologist', CURDATE() - INTERVAL 40 DAY), (12, 1, 'Primary care physician', CURDATE() - INTERVAL 400 DAY);

-- ----------------------------------------- Supplies (before dispensing)
INSERT INTO suppliers (supplier_id, supplier_name, phone) VALUES (1, 'Sample Medical Supply Co.', '555-0101'), (2, 'Sample Pharma Wholesale', '555-0102');
INSERT INTO inventory_items (item_id, sku, item_name, category, medication_id, unit_of_measure, reorder_level)
SELECT 1, 'MED-APAP500', 'Acetaminophen 500 mg', 'Medication', medication_id, 'tablet', 200 FROM medications WHERE med_name = 'Acetaminophen'
UNION ALL SELECT 2, 'MED-WARF5', 'Warfarin 5 mg', 'Medication', medication_id, 'tablet', 100 FROM medications WHERE med_name = 'Warfarin'
UNION ALL SELECT 3, 'MED-MORPH', 'Morphine 2 mg/mL', 'Medication', medication_id, 'vial', 20 FROM medications WHERE med_name = 'Morphine'
UNION ALL SELECT 4, 'SUP-GLOVE-M', 'Exam gloves, medium', 'Protective equipment', NULL, 'box', 50
UNION ALL SELECT 5, 'SUR-DRAPE', 'Surgical drape, sterile', 'Surgical', NULL, 'each', 30
UNION ALL SELECT 6, 'IMP-HIP', 'Hip implant set', 'Implant', NULL, 'each', 2;
INSERT INTO purchase_orders (purchase_order_id, po_number, supplier_id, facility_id, ordered_by_employee_id, ordered_on, status) VALUES
(1, 'PO-1001', 2, 1, 49, CURDATE() - INTERVAL 20 DAY, 'Ordered'), (2, 'PO-1002', 1, 1, 68, CURDATE() - INTERVAL 15 DAY, 'Ordered'),
(3, 'PO-1003', 1, 2, 68, CURDATE() - INTERVAL 5 DAY, 'Ordered');
INSERT INTO purchase_order_items (po_item_id, purchase_order_id, item_id, quantity_ordered, unit_cost) VALUES
(1, 1, 1, 1000, 0.05), (2, 1, 2, 500, 0.12), (3, 1, 3, 40, 3.50), (4, 2, 4, 100, 8.25), (5, 2, 5, 60, 4.10), (6, 2, 6, 3, 2400.00), (7, 3, 4, 80, 8.25);
CALL sp_receive_purchase_item(1, 1000, 'APAP-77', CURDATE() + INTERVAL 500 DAY, 51);
CALL sp_receive_purchase_item(2, 500, 'WARF-12', CURDATE() + INTERVAL 400 DAY, 51);
CALL sp_receive_purchase_item(3, 40, 'MOR-09', CURDATE() + INTERVAL 300 DAY, 49);
CALL sp_receive_purchase_item(4, 45, 'GLV-31', NULL, 51);
CALL sp_receive_purchase_item(5, 60, 'DRP-18', CURDATE() + INTERVAL 700 DAY, 51);
CALL sp_receive_purchase_item(6, 3, 'HIP-04', CURDATE() + INTERVAL 900 DAY, 51);

-- ------------------------------------------------------ Medication safety
INSERT INTO patient_home_medications (patient_id, medication_id, dose, frequency, started_on, information_source, reconciled_by_provider_id, reconciled_at)
SELECT 7, medication_id, '81 mg', 'Daily', CURDATE() - INTERVAL 700 DAY, 'Patient', 3, NOW() - INTERVAL 3 DAY FROM medications WHERE med_name = 'Aspirin'
UNION ALL SELECT 12, medication_id, '500 mg', 'Twice daily', CURDATE() - INTERVAL 900 DAY, 'Pharmacy', 1, NOW() - INTERVAL 20 DAY FROM medications WHERE med_name = 'Metformin';

INSERT INTO medication_orders (encounter_id, ordered_by_provider_id, medication_id, dose, route, frequency, start_datetime)
SELECT 3, 4, medication_id, '500 mg', 'PO', 'Q6H', NOW() - INTERVAL 2 DAY FROM medications WHERE med_name = 'Acetaminophen';
SET @apap = LAST_INSERT_ID();
INSERT INTO medication_orders (encounter_id, ordered_by_provider_id, medication_id, dose, route, frequency, start_datetime)
SELECT 3, 4, medication_id, '2 mg', 'IV', 'Q4H PRN', NOW() - INTERVAL 2 DAY FROM medications WHERE med_name = 'Morphine';
SET @morphine = LAST_INSERT_ID();
-- Warfarin for a patient who takes aspirin at home raises an interaction alert.
INSERT INTO medication_orders (encounter_id, ordered_by_provider_id, medication_id, dose, route, frequency, start_datetime)
SELECT 7, 3, medication_id, '5 mg', 'PO', 'Daily', NOW() - INTERVAL 1 DAY FROM medications WHERE med_name = 'Warfarin';
SET @warfarin = LAST_INSERT_ID();
SET @alert = (SELECT MIN(alert_id) FROM clinical_alerts WHERE med_order_id = @warfarin AND status = 'Open' AND severity = 'Major');
CALL sp_override_alert(@alert, 3, 'Recent stent: both drugs are intended. INR checked daily.');

SET @lot_apap = (SELECT stock_id FROM inventory_stock WHERE lot_number = 'APAP-77');
SET @lot_morphine = (SELECT stock_id FROM inventory_stock WHERE lot_number = 'MOR-09');
SET @lot_warfarin = (SELECT stock_id FROM inventory_stock WHERE lot_number = 'WARF-12');
INSERT INTO medication_dispenses (med_order_id, stock_id, quantity, dispensed_by_employee_id, dispensed_at) VALUES
(@apap, @lot_apap, 12, 49, NOW() - INTERVAL 47 HOUR),
(@morphine, @lot_morphine, 4, 49, NOW() - INTERVAL 47 HOUR),
(@warfarin, @lot_warfarin, 3, 50, NOW() - INTERVAL 23 HOUR);
INSERT INTO medication_administrations (med_order_id, scheduled_at, status, administered_at, dose_given, route, administered_by_employee_id, witness_employee_id, reason) VALUES
(@apap, NOW() - INTERVAL 40 HOUR, 'Given', NOW() - INTERVAL 40 HOUR, '500 mg', 'PO', 10, NULL, NULL),
(@apap, NOW() - INTERVAL 34 HOUR, 'Refused', NULL, NULL, NULL, 11, NULL, 'Patient was not in pain'),
(@morphine, NOW() - INTERVAL 30 HOUR, 'Given', NOW() - INTERVAL 30 HOUR, '2 mg', 'IV', 10, 12, NULL),
(@warfarin, NOW() - INTERVAL 20 HOUR, 'Given', NOW() - INTERVAL 20 HOUR, '5 mg', 'PO', 11, NULL, NULL);

-- ------------------------------------------------------ Imaging, pathology
INSERT INTO imaging_orders (imaging_order_id, encounter_id, imaging_procedure_id, ordered_by_provider_id, priority, reason, ordered_at)
SELECT 1, 21, imaging_procedure_id, 7, 'STAT', 'Shortness of breath', NOW() - INTERVAL 30 HOUR FROM imaging_procedures WHERE cpt_code = '71045'
UNION ALL SELECT 2, 31, imaging_procedure_id, 4, 'Routine', 'Lung cancer follow-up', NOW() - INTERVAL 26 HOUR FROM imaging_procedures WHERE cpt_code = '71260'
UNION ALL SELECT 3, 14, imaging_procedure_id, 7, 'Urgent', 'New confusion', NOW() - INTERVAL 3 HOUR FROM imaging_procedures WHERE cpt_code = '70450';
INSERT INTO imaging_studies (imaging_study_id, imaging_order_id, accession_number, study_instance_uid, technologist_employee_id, performed_at, image_count) VALUES
(1, 1, 'ACC-000001', '2.25.100000000000000000000000000000000001', 43, NOW() - INTERVAL 29 HOUR, 1),
(2, 2, 'ACC-000002', '2.25.100000000000000000000000000000000002', 46, NOW() - INTERVAL 20 HOUR, 240);
INSERT INTO imaging_reports (imaging_study_id, radiologist_provider_id, findings, impression, status, is_critical, critical_notified_provider_id, critical_notified_at, reported_at) VALUES
(1, 17, 'Air in the left pleural space with partial lung collapse.', 'Left pneumothorax.', 'Final', 1, 7, NOW() - INTERVAL 28 HOUR, NOW() - INTERVAL 28 HOUR),
(2, 17, 'Right upper lobe mass, 2.1 cm, unchanged.', 'Stable disease.', 'Final', 0, NULL, NULL, NOW() - INTERVAL 18 HOUR);

-- ---------------------------------------------------------------- Surgery
SET @main_or = (SELECT room_id FROM rooms WHERE facility_id = 1 AND room_number = 'ORT-703');
SET @north_or = (SELECT room_id FROM rooms WHERE facility_id = 2 AND room_number = 'N-OR1');
INSERT INTO surgical_cases (surgical_case_id, encounter_id, room_id, primary_surgeon_id, cpt_code, procedure_name, body_side, scheduled_start, scheduled_end) VALUES
(1, 24, @main_or, 9, '19301', 'Breast lumpectomy', 'Left', CURDATE() - INTERVAL 1 DAY + INTERVAL 8 HOUR, CURDATE() - INTERVAL 1 DAY + INTERVAL 10 HOUR),
(2, 45, @north_or, 8, '27130', 'Total hip replacement', 'Right', CURDATE() + INTERVAL 2 DAY + INTERVAL 9 HOUR, CURDATE() + INTERVAL 2 DAY + INTERVAL 12 HOUR);
INSERT INTO surgical_case_team (surgical_case_id, employee_id, team_role) VALUES
(1, 13, 'Circulating nurse'), (1, 76, 'Surgical technologist'), (2, 9, 'Anesthesiologist'), (2, 76, 'Surgical technologist');
INSERT INTO surgical_checklists (surgical_case_id, sign_in_at, sign_in_by_employee_id, time_out_at, time_out_by_employee_id) VALUES
(1, CURDATE() - INTERVAL 1 DAY + INTERVAL 470 MINUTE, 13, CURDATE() - INTERVAL 1 DAY + INTERVAL 485 MINUTE, 13);
UPDATE surgical_cases SET status = 'In Progress', actual_start = CURDATE() - INTERVAL 1 DAY + INTERVAL 490 MINUTE WHERE surgical_case_id = 1;
UPDATE surgical_checklists SET sign_out_at = CURDATE() - INTERVAL 1 DAY + INTERVAL 585 MINUTE, sign_out_by_employee_id = 13, counts_correct = 1 WHERE surgical_case_id = 1;
UPDATE surgical_cases SET status = 'Completed', actual_end = CURDATE() - INTERVAL 1 DAY + INTERVAL 590 MINUTE WHERE surgical_case_id = 1;
INSERT INTO anesthesia_records (surgical_case_id, anesthesia_provider_id, anesthesia_type, asa_class, started_at, ended_at, estimated_blood_loss_ml)
VALUES (1, 14, 'General', 2, CURDATE() - INTERVAL 1 DAY + INTERVAL 475 MINUTE, CURDATE() - INTERVAL 1 DAY + INTERVAL 595 MINUTE, 50);
SET @lot_drapes = (SELECT stock_id FROM inventory_stock WHERE lot_number = 'DRP-18');
INSERT INTO inventory_transactions (stock_id, transaction_type, quantity_change, surgical_case_id, performed_by_employee_id)
VALUES (@lot_drapes, 'Use', -2, 1, 76);
INSERT INTO specimens (specimen_id, barcode, encounter_id, specimen_type, body_site, collected_by_employee_id, collected_at, received_at, status)
VALUES (1, 'SPC-000001', 24, 'Tissue', 'Left breast', 13, CURDATE() - INTERVAL 1 DAY + INTERVAL 570 MINUTE, CURDATE() - INTERVAL 1 DAY + INTERVAL 630 MINUTE, 'Received');
INSERT INTO pathology_reports (specimen_id, pathologist_provider_id, gross_description, diagnosis, status)
VALUES (1, 16, 'Tissue sample, 3 cm.', 'Invasive ductal carcinoma, margins clear.', 'Preliminary');
INSERT INTO patient_devices (patient_id, device_type, manufacturer, serial_number, implanted_on, mri_safety) VALUES
(7, 'Coronary stent', 'Sample Devices Inc.', 'ST-44120', '2026-04-01', 'Conditional'), (17, 'Pacemaker', 'Sample Devices Inc.', 'PM-90311', CURDATE() - INTERVAL 800 DAY, 'Conditional');

-- ---------------------------------------------------------------- Billing
INSERT INTO fee_schedules (fee_schedule_id, insurance_id, schedule_name, effective_from) VALUES
(1, NULL, 'Standard self-pay prices', '2026-01-01'), (2, 1, 'Blue Cross Blue Shield PPO Basic 2026', '2026-01-01'), (3, 17, 'Medica Prime Solution 2026', '2026-01-01'), (4, 30, 'Tricare Select 2026', '2026-01-01');
INSERT INTO fee_schedule_items (fee_schedule_id, code, description, price, requires_authorization) VALUES
(1, '71045', 'Chest X-ray', 200.00, 0), (1, '99213', 'Clinic visit', 200.00, 0), (1, 'ROOM-INPATIENT', 'Inpatient room', 500.00, 0),
(2, '71045', 'Chest X-ray', 85.00, 0), (4, '71260', 'CT chest with contrast', 310.00, 1), (2, 'MED-1', 'Acetaminophen', 12.00, 0),
(3, '99213', 'Clinic visit', 110.00, 1);
INSERT INTO fee_schedule_items (fee_schedule_id, code, description, price)
SELECT 3, CONCAT('MED-', medication_id), med_name, 35.00 FROM medications WHERE med_name = 'Sumatriptan';
INSERT INTO prior_authorizations (patient_id, insurance_id, code, requested_by_provider_id, requested_at, status, authorization_number, valid_from, valid_to) VALUES
(4, 17, '99213', 4, '2026-04-02 12:00:00', 'Approved', 'AUTH-55012', '2026-01-01', '2027-12-31');
INSERT INTO prior_authorizations (patient_id, insurance_id, code, requested_by_provider_id) VALUES (31, 30, '71260', 4);
-- Claim 4 was denied for a missing authorization, so it is appealed and sent again.
INSERT INTO claim_appeals (claim_id, filed_on, reason) VALUES (4, CURDATE() - INTERVAL 10 DAY, 'Authorization AUTH-55012 is now on file.');
CALL sp_submit_claim(4, 17);

-- -------------------------------------------------------------- Blood bank
INSERT INTO patient_blood_types (patient_id, abo_group, rh_factor, confirmed_at) VALUES
(3, 'A', 'Positive', NOW() - INTERVAL 10 DAY), (7, 'O', 'Negative', NOW() - INTERVAL 10 DAY), (24, 'B', 'Positive', NOW() - INTERVAL 3 DAY), (45, 'AB', 'Positive', NOW() - INTERVAL 3 DAY);
INSERT INTO blood_units (blood_unit_id, unit_number, facility_id, component, abo_group, rh_factor, collected_on, expires_at) VALUES
(1, 'W0001', 1, 'Red cells', 'O', 'Negative', CURDATE() - INTERVAL 10 DAY, NOW() + INTERVAL 30 DAY),
(2, 'W0002', 1, 'Red cells', 'A', 'Positive', CURDATE() - INTERVAL 12 DAY, NOW() + INTERVAL 28 DAY),
(3, 'W0003', 1, 'Red cells', 'B', 'Positive', CURDATE() - INTERVAL 5 DAY, NOW() + INTERVAL 35 DAY),
(4, 'W0004', 2, 'Plasma', 'AB', 'Positive', CURDATE() - INTERVAL 60 DAY, NOW() + INTERVAL 300 DAY),
(5, 'W0005', 1, 'Platelets', 'O', 'Positive', CURDATE() - INTERVAL 2 DAY, NOW() + INTERVAL 3 DAY),
(6, 'W0006', 1, 'Red cells', 'A', 'Positive', CURDATE() - INTERVAL 50 DAY, NOW() - INTERVAL 8 DAY);
INSERT INTO transfusions (encounter_id, blood_unit_id, ordered_by_provider_id, crossmatch_result, administered_by_employee_id, verified_by_employee_id, started_at, ended_at)
VALUES (3, 2, 4, 'Compatible', 10, 12, NOW() - INTERVAL 26 HOUR, NOW() - INTERVAL 23 HOUR);

-- ----------------------------------------------------- Genetics, research
INSERT INTO genetic_test_orders (genetic_order_id, encounter_id, ordered_by_provider_id, test_name, performing_lab, status, ordered_at)
VALUES (1, 7, 3, 'Drug response gene panel', 'Main Hospital Genetics Lab', 'Reported', NOW() - INTERVAL 5 DAY);
INSERT INTO patient_genetic_results (patient_id, genetic_order_id, gene, genotype, phenotype, reported_on) VALUES
(7, 1, 'CYP2C9', '*3/*3', 'Poor metabolizer', CURDATE() - INTERVAL 1 DAY), (7, 1, 'CYP2D6', '*1/*1', 'Normal metabolizer', CURDATE() - INTERVAL 1 DAY);

INSERT INTO patient_consents (patient_id, consent_type, consented_by, consented_at) VALUES
(3, 'Research', 'Patient', NOW() - INTERVAL 9 DAY), (31, 'Research', 'Patient', NOW() - INTERVAL 8 DAY), (24, 'Treatment', 'Patient', NOW() - INTERVAL 7 DAY);
INSERT INTO research_studies (study_id, protocol_number, title, phase, principal_investigator_id, sponsor, irb_approved_on, irb_expires_on, target_enrollment, status) VALUES
(1, 'ONC-2026-01', 'Early nutrition support during cancer treatment', 'Phase 2', 4, 'Main Hospital', CURDATE() - INTERVAL 100 DAY, CURDATE() + INTERVAL 265 DAY, 40, 'Recruiting'),
(2, 'CAR-2026-02', 'Home blood pressure monitoring after a stent', 'Observational', 3, 'Main Hospital', NULL, NULL, 100, 'Draft');
INSERT INTO study_enrollments (enrollment_id, study_id, patient_id, consent_id, subject_code, study_arm, enrolled_on)
SELECT IF(patient_id = 3, 1, 2), 1, patient_id, consent_id, IF(patient_id = 3, 'ONC-001', 'ONC-002'), IF(patient_id = 3, 'Nutrition support', 'Usual care'), CURDATE() - INTERVAL 7 DAY
FROM patient_consents WHERE consent_type = 'Research' AND patient_id IN (3, 31);
INSERT INTO study_visits (enrollment_id, visit_name, scheduled_on, completed_on) VALUES
(1, 'Baseline', CURDATE() - INTERVAL 6 DAY, CURDATE() - INTERVAL 6 DAY), (1, 'Week 4', CURDATE() + INTERVAL 22 DAY, NULL), (2, 'Baseline', CURDATE() + INTERVAL 1 DAY, NULL);

-- --------------------------------------------- Access, privacy and quality
INSERT INTO appointment_waitlist (patient_id, provider_id, department_id, priority, earliest_date)
SELECT 40, 8, department_id, 'Urgent', CURDATE() + INTERVAL 1 DAY FROM departments WHERE facility_id = 1 AND department_name = 'General Surgery';
INSERT INTO telehealth_sessions (appointment_id, platform, patient_state) SELECT MAX(appointment_id), 'Video visit', 'IN' FROM appointments;
INSERT INTO patient_messages (message_id, patient_id, provider_id, sent_by, reply_to_message_id, subject, body) VALUES
(1, 12, 1, 'Patient', NULL, 'Metformin question', 'Should I take this with food?'), (2, 12, 1, 'Provider', 1, 'Metformin question', 'Yes, take it with a meal.');
INSERT INTO safety_events (facility_id, patient_id, encounter_id, event_type, harm_level, description, occurred_at, reported_by_employee_id)
VALUES (1, 3, 3, 'Fall', 'None', 'Slipped beside the bed. No injury found.', NOW() - INTERVAL 25 HOUR, 10);
INSERT INTO chart_access_logs (user_id, patient_id, section_viewed, is_emergency_access, reason) VALUES (1, 3, 'Medications', 0, NULL), (2, 7, 'Full chart', 1, 'Patient unconscious in ER');
