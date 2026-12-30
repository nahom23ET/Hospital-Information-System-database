-- Corrects mistakes in the made-up sample data from dump.sql.
--
-- Run after his_features.sql:
--   mysql -u root -p < his_sample_data_corrections.sql
--
-- Safe to run again. It only changes a sample row that still holds the original
-- mistake, so rows you have edited are left alone. If his_expansion.sql is already
-- installed, run it once more afterwards so that the added drugs get their codes.

USE `hospital_information_system`;

-- ------------------------------------------------------------ Departments
-- Departments 1 to 14 had the wrong names. For example, the ER rooms and staff
-- were listed under Anesthesiology. Every room, employee, visit and appointment
-- already points to the right number, so only the names change. The specialties
-- that were there move to new numbers.

CREATE TEMPORARY TABLE fix_departments (department_id INT PRIMARY KEY, wrong_name VARCHAR(100), right_name VARCHAR(100));
INSERT INTO fix_departments VALUES
(1, 'Anesthesiology', 'Emergency'), (2, 'Dermatology', 'Cardiology'), (3, 'Gastroenterology', 'Radiology'),
(4, 'Endocrinology', 'Laboratory'), (5, 'Nephrology', 'Oncology'), (6, 'Urology', 'Pediatrics'),
(7, 'Pulmonology', 'Orthopedics'), (8, 'Infectious Diseases', 'Neurology'), (9, 'Rheumatology', 'Intensive Care'),
(10, 'Hematology', 'Pharmacy'), (11, 'Psychiatry', 'Billing'), (12, 'Behavioral Health', 'Human Resources'),
(13, 'Rehabilitation', 'Administration'), (14, 'Physical Therapy', 'Patient Access');
UPDATE departments d JOIN fix_departments f ON f.department_id = d.department_id AND f.wrong_name = d.department_name
SET d.department_name = f.right_name;
INSERT INTO departments (department_name)
SELECT f.wrong_name FROM fix_departments f
WHERE NOT EXISTS (SELECT 1 FROM departments d WHERE d.department_name = f.wrong_name)
ORDER BY f.department_id;
DROP TEMPORARY TABLE fix_departments;

-- ------------------------------------------------------ Missing medicines
-- The discharge notes name the first three. Clopidogrel replaces aspirin for
-- two patients who cannot take it.

INSERT INTO medications (med_name, strength, form)
SELECT x.med_name, x.strength, x.form
FROM (SELECT 'Sumatriptan' AS med_name, '50 mg' AS strength, 'Tablet' AS form UNION ALL SELECT 'Meclizine', '25 mg', 'Tablet'
      UNION ALL SELECT 'Levetiracetam', '500 mg', 'Tablet' UNION ALL SELECT 'Clopidogrel', '75 mg', 'Tablet') x
WHERE NOT EXISTS (SELECT 1 FROM medications m WHERE m.med_name = x.med_name);

-- ------------------------------------------------- Wrong drugs and doses
-- Most rows pointed to the wrong drug while the dose, instructions and discharge
-- note described the right one, such as "Heparin 10 mg by mouth for allergies".
-- only_id limits a rule to one visit; order and prescription numbers match.

CREATE TEMPORARY TABLE fix_medications (
    only_id INT, wrong_med VARCHAR(100), wrong_dose VARCHAR(50), right_med VARCHAR(100),
    order_dose VARCHAR(50), order_route VARCHAR(50), order_frequency VARCHAR(50),
    rx_dose VARCHAR(50), rx_frequency VARCHAR(50), rx_quantity VARCHAR(50), rx_instructions VARCHAR(255));
-- NULL keeps the value already recorded.
INSERT INTO fix_medications VALUES
-- Patients with an allergy to the drug they were given
(2,  'Aspirin', '81 mg', 'Clopidogrel', '75 mg', NULL, NULL, '75 mg', NULL, NULL, 'Take once daily.'),
(30, 'Aspirin', '81 mg', 'Clopidogrel', '75 mg', NULL, NULL, '75 mg', NULL, NULL, 'Take once daily.'),
(47, 'Ibuprofen', '400 mg', 'Acetaminophen', '500 mg', NULL, 'Q6H PRN', '500 mg', 'Q6H PRN', '20 tablets', 'Take as needed for pain.'),
(82, 'Ibuprofen', '400 mg', 'Acetaminophen', '500 mg', NULL, 'Q6H PRN', '500 mg', 'Q6H PRN', '20 tablets', 'Take as needed for pain.'),
-- Drug does not match the dose, instructions or discharge note
(NULL, 'Ceftriaxone', '4 mg', 'Ondansetron', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(NULL, 'Morphine', '50 mg', 'Sumatriptan', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(NULL, 'Atorvastatin', '50 mg', 'Metoprolol', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(NULL, 'Pantoprazole', '20 mg', 'Omeprazole', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(NULL, 'Ondansetron', '40 mg', 'Pantoprazole', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(NULL, 'Amoxicillin', '250 mg', 'Azithromycin', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(NULL, 'Vancomycin', '10 mg', 'Meclizine', '25 mg', NULL, 'Q8H PRN', '25 mg', 'Q8H PRN', '20 tablets', 'Take as needed for dizziness.'),
(NULL, 'Fluoxetine', '1 mg', 'Lorazepam', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(NULL, 'Heparin', '10 mg', 'Loratadine', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
(13, 'Diazepam', '5 mg', 'Levetiracetam', '500 mg', NULL, NULL, '500 mg', NULL, NULL, 'Take twice daily to prevent seizures.'),
(41, 'Diazepam', '5 mg', 'Gabapentin', '300 mg', NULL, NULL, '300 mg', NULL, '60 capsules', 'Take twice daily for nerve pain.'),
(55, 'Diazepam', '5 mg', 'Gabapentin', '300 mg', NULL, NULL, '300 mg', NULL, '60 capsules', 'Take twice daily for nerve pain.'),
(69, 'Diazepam', '5 mg', 'Gabapentin', '300 mg', NULL, NULL, '300 mg', NULL, '60 capsules', 'Take twice daily for nerve pain.'),
(83, 'Diazepam', '5 mg', 'Gabapentin', '300 mg', NULL, NULL, '300 mg', NULL, '60 capsules', 'Take twice daily for nerve pain.'),
-- 1 g by vein is ceftriaxone in hospital. At home the patient takes ciprofloxacin tablets.
(24, 'Ciprofloxacin', '1 g', 'Ciprofloxacin', '500 mg', 'PO', 'BID', '500 mg', 'BID', '14 tablets', NULL),
(31, 'Ciprofloxacin', '1 g', 'Ciprofloxacin', '500 mg', 'PO', 'BID', '500 mg', 'BID', '14 tablets', NULL),
(94, 'Ciprofloxacin', '1 g', 'Ciprofloxacin', '500 mg', 'PO', 'BID', '500 mg', 'BID', '14 tablets', NULL);

UPDATE medication_orders o
JOIN medications w ON w.medication_id = o.medication_id
JOIN fix_medications f ON f.wrong_med = w.med_name AND f.wrong_dose = o.dose AND COALESCE(f.only_id, o.med_order_id) = o.med_order_id
JOIN medications r ON r.med_name = f.right_med
SET o.medication_id = r.medication_id, o.dose = COALESCE(f.order_dose, o.dose),
    o.route = COALESCE(f.order_route, o.route), o.frequency = COALESCE(f.order_frequency, o.frequency)
WHERE o.med_order_id <= 100;

-- Patients 24, 31 and 94 are allergic to penicillin drugs, so they stay on ciprofloxacin above.
UPDATE medication_orders o JOIN medications w ON w.medication_id = o.medication_id AND w.med_name = 'Ciprofloxacin'
JOIN medications r ON r.med_name = 'Ceftriaxone'
SET o.medication_id = r.medication_id
WHERE o.med_order_id <= 100 AND o.dose = '1 g' AND o.route = 'IV';

UPDATE prescriptions p
JOIN medications w ON w.medication_id = p.medication_id
JOIN fix_medications f ON f.wrong_med = w.med_name AND f.wrong_dose = p.dose AND COALESCE(f.only_id, p.prescription_id) = p.prescription_id
JOIN medications r ON r.med_name = f.right_med
SET p.medication_id = r.medication_id, p.dose = COALESCE(f.rx_dose, p.dose), p.frequency = COALESCE(f.rx_frequency, p.frequency),
    p.quantity = COALESCE(f.rx_quantity, p.quantity), p.instructions = COALESCE(f.rx_instructions, p.instructions)
WHERE p.prescription_id <= 100;

UPDATE prescriptions p JOIN medications w ON w.medication_id = p.medication_id AND w.med_name = 'Ciprofloxacin'
SET p.dose = '500 mg', p.frequency = 'BID', p.quantity = '14 tablets'
WHERE p.prescription_id <= 100 AND p.dose = '1 g';

-- Hydromorphone is only stocked as an injection, so the take-home drug is oxycodone tablets.
UPDATE prescriptions p JOIN medications w ON w.medication_id = p.medication_id AND w.med_name = 'Hydromorphone'
JOIN medications r ON r.med_name = 'Oxycodone'
SET p.medication_id = r.medication_id, p.dose = '5 mg'
WHERE p.prescription_id = 18 AND p.dose = '1 mg' AND p.route = 'PO';
DROP TEMPORARY TABLE fix_medications;

-- Charges carry the drug number in their code.
UPDATE charges c JOIN medication_orders o ON o.med_order_id = c.med_order_id
SET c.code = CONCAT('MED-', o.medication_id)
WHERE c.charge_type = 'Medication' AND o.med_order_id <= 100 AND c.code LIKE 'MED-%'
  AND c.code <> CONCAT('MED-', o.medication_id);

-- Discharge notes of the patients whose drug changed because of an allergy.
UPDATE discharge_notes SET medications_on_discharge = 'Clopidogrel 75 mg daily'
WHERE encounter_id = 2 AND medications_on_discharge = 'Aspirin 81 mg daily';
UPDATE discharge_notes SET medications_on_discharge = 'Nitroglycerin and clopidogrel as directed'
WHERE encounter_id = 30 AND medications_on_discharge = 'Nitroglycerin and aspirin as directed';
UPDATE discharge_notes SET medications_on_discharge = 'Acetaminophen 500 mg as needed'
WHERE encounter_id IN (47, 82) AND medications_on_discharge = 'NSAID as needed';
