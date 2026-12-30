-- Extra made-up data so every screen of the public demo has something to show.
-- :'password_hash' is replaced by setup.mjs.

-- ---------- accounts ----------
-- In the sample file some logins, roles and permissions did not match the person's job. The app rebuilds them.
DELETE FROM user_roles; DELETE FROM role_permissions;
INSERT INTO users (user_id, employee_id, username, password_hash, account_status)
SELECT employee_id, employee_id, 'tmp' || employee_id, 'x', 'Active' FROM employees e WHERE NOT EXISTS (SELECT 1 FROM users u WHERE u.user_id = e.employee_id);
UPDATE users SET username = 'old' || user_id, email = NULL;
UPDATE users u SET username = lower(e.first_name || '.' || e.last_name), email = lower(e.first_name || '.' || e.last_name) || '@hospital.example', password_hash = '{{HASH}}'
FROM employees e WHERE e.employee_id = u.employee_id;
SELECT setval(pg_get_serial_sequence('users', 'user_id'), (SELECT max(user_id) FROM users));
UPDATE patient_accounts SET username = 'old' || patient_account_id, email = NULL;
UPDATE patient_accounts a SET username = lower(p.first_name || '.' || p.last_name), email = lower(p.first_name || '.' || p.last_name) || '@patient.example', password_hash = '{{HASH}}'
FROM patients p WHERE p.patient_id = a.patient_id;

INSERT INTO permissions (permission_name) VALUES ('view_alerts'), ('view_beds'), ('manage_rooms'), ('view_surgery'), ('manage_employees'), ('view_schedule');

INSERT INTO user_roles (user_id, role_id)
SELECT e.employee_id, r.role_id FROM employees e JOIN positions p USING (position_id)
JOIN roles r ON r.role_name = CASE
  WHEN e.employee_id = 99 THEN 'Super Admin' WHEN e.employee_id = 72 THEN 'System Admin'
  WHEN e.employee_id = 53 THEN 'Payroll Specialist' WHEN e.employee_id = 56 THEN 'Claims Processor' WHEN e.employee_id = 94 THEN 'HR Staff'
  WHEN e.employee_id = 57 THEN 'Department Manager' WHEN e.employee_id = 95 THEN 'Compliance Officer' WHEN e.employee_id = 66 THEN 'Auditor' WHEN e.employee_id = 96 THEN 'Research Staff'
  WHEN p.position_name IN ('Surgeon') THEN 'Surgeon'
  WHEN p.position_name IN ('Physician','Emergency Physician','Cardiologist','Oncologist','Neurologist','Pediatrician','Hospitalist','Anesthesiologist','Radiologist','Pathologist') THEN 'Physician'
  WHEN p.position_name LIKE '%Nurse (%' THEN 'Nurse' WHEN p.position_name LIKE 'Nurse Practitioner%' THEN 'Nurse Practitioner' WHEN p.position_name LIKE 'Physician Assistant%' THEN 'Physician Assistant'
  WHEN p.position_name IN ('Lab Technician','Lab Supervisor') THEN 'Lab Technician' WHEN p.position_name = 'Phlebotomist' THEN 'Phlebotomist'
  WHEN p.position_name IN ('Radiology Tech','CT Technologist','MRI Technologist','Ultrasound Technician') THEN 'Radiology Technician'
  WHEN p.position_name IN ('Pharmacist','Pharmacy Technician') THEN 'Pharmacist' WHEN p.position_name = 'Medical Assistant' THEN 'Medical Assistant'
  WHEN p.position_name IN ('Patient Care Technician','Surgical Technologist') THEN 'Patient Care Technician'
  WHEN p.position_name IN ('Receptionist','Unit Clerk') THEN 'Receptionist' WHEN p.position_name = 'Patient Access Representative' THEN 'Patient Access'
  WHEN p.position_name = 'Billing Specialist' THEN 'Billing Specialist' WHEN p.position_name = 'Insurance Coordinator' THEN 'Insurance Coordinator'
  WHEN p.position_name = 'Medical Coder' THEN 'Medical Coder' WHEN p.position_name LIKE '%Medical Records%' OR p.position_name LIKE 'Health Information%' THEN 'Health Information Technician'
  WHEN p.position_name = 'HR Specialist' THEN 'HR Manager' WHEN p.position_name = 'Administrator' THEN 'Hospital Administrator' WHEN p.position_name = 'Database Administrator' THEN 'Database Administrator'
  WHEN p.position_name IN ('IT Specialist','Systems Analyst') THEN 'IT Support' WHEN p.position_name = 'Security Officer' THEN 'Security'
  WHEN p.position_name = 'Housekeeping' THEN 'Housekeeping' WHEN p.position_name = 'Transporter' THEN 'Transport Staff' ELSE 'Therapist' END;

WITH grp(role_name, perms) AS (VALUES
  ('Physician', 'chart prescribe order note override surgery-view beds-view appt message reads'),
  ('Surgeon', 'chart prescribe order note override surgery-view surgery beds-view appt message'),
  ('Nurse Practitioner', 'chart prescribe order note override give beds appt message'),
  ('Physician Assistant', 'chart prescribe order note override surgery-view beds-view appt message'),
  ('Nurse', 'chart note give beds appt message blood surgery-view register'),
  ('Medical Assistant', 'chart note appt register'),
  ('Patient Care Technician', 'chart vitals beds-view'),
  ('Therapist', 'chart note appt beds-view'),
  ('Lab Technician', 'patients lab blood'),
  ('Phlebotomist', 'patients lab'),
  ('Radiology Technician', 'patients imaging alerts'),
  ('Pharmacist', 'chart pharmacy alerts'),
  ('Receptionist', 'patients register appt-manage beds-view'),
  ('Patient Access', 'patients register appt-manage beds'),
  ('Transport Staff', 'beds-view'),
  ('Housekeeping', 'beds-view rooms'),
  ('Security', 'none'),
  ('Billing Specialist', 'patients billing pay'),
  ('Insurance Coordinator', 'patients billing auth'),
  ('Claims Processor', 'patients billing pay'),
  ('Medical Coder', 'chart coding billing-view'),
  ('Health Information Technician', 'chart'),
  ('HR Manager', 'hr schedule timesheet payroll-view'),
  ('HR Staff', 'hr schedule'),
  ('Payroll Specialist', 'timesheet payroll'),
  ('Department Manager', 'schedule timesheet reports beds-view appt review'),
  ('Hospital Administrator', 'patients reports schedule hr timesheet payroll-view beds rooms surgery-view billing-view appt review pharmacy-stock'),
  ('Research Staff', 'patients research'),
  ('Auditor', 'reports audit billing-view'),
  ('Compliance Officer', 'reports audit review'),
  ('IT Support', 'users'),
  ('Database Administrator', 'users audit reports'),
  ('System Admin', 'users audit reports roles rooms'),
  ('Super Admin', 'ALL')),
bundle(b, p) AS (VALUES
  ('patients', 'view_patients'), ('chart', 'view_patients,view_encounters,view_clinical_notes,view_diagnoses,view_procedures,view_lab_results,view_medications,view_genetic_results'),
  ('register', 'create_patients,edit_patients'), ('appt', 'view_appointments'), ('appt-manage', 'view_appointments,create_appointments,edit_appointments,cancel_appointments,create_encounters'),
  ('note', 'create_clinical_notes,edit_clinical_notes,sign_clinical_notes,record_vitals'), ('vitals', 'record_vitals'),
  ('prescribe', 'prescribe_medications,add_diagnoses,add_procedures,edit_patients,create_encounters,edit_encounters,close_encounters,create_appointments,cancel_appointments'),
  ('order', 'order_labs,order_imaging,order_genetic_tests'), ('override', 'view_alerts,override_clinical_alerts'), ('alerts', 'view_alerts'), ('give', 'administer_medications,view_alerts,record_vitals'),
  ('beds-view', 'view_beds'), ('beds', 'view_beds,assign_beds'), ('rooms', 'manage_rooms'), ('message', 'send_patient_messages'),
  ('surgery-view', 'view_surgery'), ('surgery', 'view_surgery,manage_surgery_schedule'), ('blood', 'manage_blood_bank'),
  ('lab', 'view_lab_results,update_lab_results'), ('imaging', 'perform_imaging'), ('reads', 'read_imaging'), ('pharmacy', 'dispense_medications,manage_inventory'), ('pharmacy-stock', 'manage_inventory'),
  ('billing-view', 'view_claims,view_payments,view_charges'), ('billing', 'view_claims,view_payments,view_charges,submit_claims,manage_prior_authorizations'), ('pay', 'process_payments'), ('auth', 'manage_prior_authorizations'),
  ('coding', 'add_diagnoses,add_procedures'), ('hr', 'manage_employees'), ('schedule', 'manage_schedules'), ('timesheet', 'view_timesheets,approve_timesheets'),
  ('payroll-view', 'view_payroll'), ('payroll', 'view_payroll,process_payroll'), ('reports', 'view_reports'), ('audit', 'view_audit_logs,view_chart_access_logs'),
  ('review', 'review_safety_events'), ('research', 'manage_research'), ('users', 'view_users,edit_users'), ('roles', 'assign_roles')),
newp AS (INSERT INTO permissions (permission_name) VALUES ('record_vitals') RETURNING permission_id, permission_name),
allp AS (SELECT permission_id, permission_name FROM permissions UNION SELECT * FROM newp),
want AS (
  SELECT DISTINCT g.role_name, x.perm FROM grp g CROSS JOIN LATERAL unnest(string_to_array(g.perms, ' ')) w JOIN bundle b ON b.b = w CROSS JOIN LATERAL unnest(string_to_array(b.p, ',')) AS x(perm)
  UNION SELECT role_name, 'report_safety_events' FROM grp UNION SELECT role_name, 'view_schedule' FROM grp
  UNION SELECT 'Super Admin', permission_name FROM allp)
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.role_id, a.permission_id FROM want w JOIN roles r USING (role_name) JOIN allp a ON a.permission_name = w.perm;

-- ---------- patients ----------
UPDATE patients SET preferred_language = CASE patient_id % 9 WHEN 0 THEN 'Spanish' WHEN 4 THEN 'French' ELSE 'English' END WHERE preferred_language IS NULL;
UPDATE patients SET preferred_language = 'English' WHERE patient_id = 12;

-- William Jackson is the demo patient. Three earlier diabetes visits give his charts a history.
CREATE TEMP TABLE hist AS SELECT * FROM (VALUES (1, 270, '8.4', '188', 75.6, 148, 92), (2, 180, '7.8', '164', 74.4, 142, 88), (3, 90, '7.1', '139', 73.1, 134, 84)) v(n, ago, a1c, glu, kg, sys, dia);
CREATE TEMP TABLE hist_enc AS
WITH ins AS (
  INSERT INTO encounters (patient_id, department_id, attending_provider_id, encounter_type, admit_datetime, discharge_datetime, discharge_disposition, status)
  SELECT 12, 9, 1, 'Outpatient', current_date - ago + time '09:00', current_date - ago + time '09:40', 'Home', 'Closed' FROM hist ORDER BY n RETURNING encounter_id, admit_datetime)
SELECT ins.encounter_id, h.* FROM ins JOIN hist h ON ins.admit_datetime::date = current_date - h.ago;
INSERT INTO lab_orders (encounter_id, ordered_by_provider_id, order_datetime, status) SELECT encounter_id, 1, current_date - ago + time '09:10', 'Resulted' FROM hist_enc;
INSERT INTO lab_order_items SELECT lo.lab_order_id, t FROM hist_enc h JOIN lab_orders lo USING (encounter_id), unnest(ARRAY[18, 19]) t;
INSERT INTO lab_results (lab_order_id, lab_test_id, result_value, result_datetime, flag)
SELECT lo.lab_order_id, t, CASE t WHEN 19 THEN h.a1c ELSE h.glu END, current_date - ago + time '15:00', 'High' FROM hist_enc h JOIN lab_orders lo USING (encounter_id), unnest(ARRAY[18, 19]) t;
INSERT INTO vital_signs (encounter_id, recorded_by_employee_id, temperature, heart_rate, respiratory_rate, systolic_bp, diastolic_bp, oxygen_saturation, weight_kg, height_cm, bmi, recorded_at)
SELECT encounter_id, 25, 36.8, 74 + n, 16, sys, dia, 98, kg, 178, round((kg / 3.1684)::numeric, 1), current_date - ago + time '09:05' FROM hist_enc;
INSERT INTO diagnoses (encounter_id, icd10_code, description, diagnosis_type, diagnosed_by_provider_id, diagnosed_datetime) SELECT encounter_id, 'E11.9', 'Type 2 diabetes mellitus', 'Final', 1, current_date - ago + time '09:20' FROM hist_enc;
INSERT INTO clinical_notes (provider_id, encounter_id, note_type_id, note_title, note_text, note_status, created_at, signed_at)
SELECT 1, encounter_id, 7, 'Diabetes follow-up', (ARRAY['A1C is above target. Reviewed diet and home glucose checks. Continue metformin and recheck in 3 months.',
  'A1C is improving. Walking most days. Continue the current plan and recheck in 3 months.', 'Good progress. A1C is close to target and weight is down. Continue the plan.'])[n], 'Signed', current_date - ago + time '09:30', current_date - ago + time '09:45' FROM hist_enc;
INSERT INTO discharge_notes (encounter_id, patient_id, provider_id, discharge_diagnosis, instructions, medications_on_discharge, follow_up_date, follow_up_location, return_precautions, discharge_status, created_at, signed_at, delivered_at)
SELECT encounter_id, 12, 1, 'Type 2 diabetes mellitus', 'Keep checking your blood sugar each morning. Walk 30 minutes on most days.', 'Metformin 500 mg twice daily', current_date - ago + 90, 'Main Hospital, Outpatient Clinic',
  'Call us if your blood sugar is above 300 or below 70.', 'Delivered', current_date - ago + time '09:40', current_date - ago + time '09:45', current_date - ago + time '10:00' FROM hist_enc;
INSERT INTO procedures (encounter_id, performed_by_provider_id, cpt_code, description, procedure_datetime) SELECT encounter_id, 1, '99213', 'Office visit', current_date - ago + time '09:00' FROM hist_enc;
UPDATE charges c SET charge_datetime = h.admit_datetime FROM encounters h WHERE h.encounter_id = c.encounter_id AND h.patient_id = 12;
-- Two of those visits have been billed. The insurer paid part of each, so there is a bill to pay in the portal.
DO $$ DECLARE r record; c int; BEGIN
  FOR r IN SELECT encounter_id, n, ago FROM hist_enc WHERE n >= 2 ORDER BY n LOOP
    c := submit_claim(r.encounter_id, NULL);
    PERFORM decide_claim(c, CASE r.n WHEN 2 THEN 265 ELSE 280 END, NULL, NULL);
    UPDATE claims SET submitted_datetime = current_date - r.ago + time '16:00', reviewed_at = current_date - r.ago + 9 + time '11:00' WHERE claim_id = c;
    UPDATE payments SET payment_datetime = current_date - r.ago + 9 + time '11:00' WHERE claim_id = c;
  END LOOP;
END $$;
-- ---------- lab results ----------
-- Tests that are not finished have no result yet, and every result belongs to the day of its visit.
DELETE FROM lab_results r USING lab_orders o WHERE o.lab_order_id = r.lab_order_id AND o.status <> 'Resulted';
UPDATE lab_orders o SET order_datetime = e.admit_datetime + interval '10 minutes' FROM encounters e WHERE e.encounter_id = o.encounter_id AND o.encounter_id <= 100;
UPDATE lab_results r SET result_datetime = o.order_datetime + interval '50 minutes' FROM lab_orders o WHERE o.lab_order_id = r.lab_order_id AND o.encounter_id <= 100;
-- Three earlier check-ups for everyone, with the same tests, so each result has a history to compare with.
ALTER TABLE lab_results DISABLE TRIGGER USER; ALTER TABLE lab_orders DISABLE TRIGGER USER; ALTER TABLE encounters DISABLE TRIGGER USER;
CREATE TEMP TABLE past AS SELECT e.patient_id, o.lab_order_id AS now_order, k, e.department_id, e.attending_provider_id, e.admit_datetime::date - (k * 90 + e.patient_id % 11 * k) AS on_day
FROM lab_orders o JOIN encounters e USING (encounter_id), generate_series(1, 3) k WHERE e.encounter_id <= 100 AND e.patient_id <> 12;
WITH ins AS (
  INSERT INTO encounters (patient_id, department_id, attending_provider_id, encounter_type, admit_datetime, discharge_datetime, discharge_disposition, status)
  SELECT DISTINCT patient_id, department_id, attending_provider_id, 'Outpatient', on_day + time '09:00', on_day + time '09:40', 'Home', 'Closed' FROM past RETURNING encounter_id, patient_id, attending_provider_id, admit_datetime)
INSERT INTO lab_orders (encounter_id, ordered_by_provider_id, order_datetime, status) SELECT encounter_id, attending_provider_id, admit_datetime + interval '10 minutes', 'Resulted' FROM ins;
INSERT INTO lab_order_items (lab_order_id, lab_test_id)
SELECT DISTINCT o.lab_order_id, i.lab_test_id FROM past p JOIN encounters e ON e.patient_id = p.patient_id AND e.encounter_id > 100 AND e.admit_datetime::date = p.on_day JOIN lab_orders o USING (encounter_id) JOIN lab_order_items i ON i.lab_order_id = p.now_order;
-- William Jackson already has earlier visits. They get his other two tests as well.
INSERT INTO lab_order_items SELECT o.lab_order_id, t FROM hist_enc JOIN lab_orders o USING (encounter_id), unnest(ARRAY[23, 24]) t;
INSERT INTO lab_results (lab_order_id, lab_test_id, result_datetime)
SELECT i.lab_order_id, i.lab_test_id, o.order_datetime + interval '3 hours' FROM lab_order_items i JOIN lab_orders o USING (lab_order_id)
WHERE o.encounter_id > 100 AND NOT EXISTS (SELECT 1 FROM lab_results r WHERE r.lab_order_id = i.lab_order_id AND r.lab_test_id = i.lab_test_id);
-- Made-up values that fit each test. They move from visit to visit, and some end up outside the usual range.
WITH ref AS (
  SELECT lab_test_id, reference_range AS txt, m[1]::numeric AS a, m[2]::numeric AS b, l[1] AS sign, l[2]::numeric AS lim, length(coalesce(substring(reference_range FROM '\.(\d+)'), '')) AS places
  FROM lab_tests LEFT JOIN LATERAL regexp_match(reference_range, '^([\d.]+)\s*-\s*([\d.]+)$') m ON true LEFT JOIN LATERAL regexp_match(reference_range, '^([<>])=?\s*([\d.]+)$') l ON true),
bounds AS (SELECT lab_test_id, txt, places, coalesce(a, CASE sign WHEN '<' THEN lim * 0.55 ELSE lim END) AS lo, coalesce(b, CASE sign WHEN '<' THEN lim ELSE lim * 1.7 END) AS hi, sign FROM ref),
seq AS (
  SELECT r.lab_result_id, b.*, t.unit, CASE e.patient_id WHEN 12 THEN 12 ELSE (e.patient_id * 7 + r.lab_test_id * 13) % 20 END AS h, row_number() OVER (PARTITION BY e.patient_id, r.lab_test_id ORDER BY r.result_datetime) AS n
  FROM lab_results r JOIN lab_orders o USING (lab_order_id) JOIN encounters e USING (encounter_id) JOIN bounds b USING (lab_test_id) JOIN lab_tests t USING (lab_test_id) WHERE NOT (e.patient_id = 12 AND r.lab_test_id IN (18, 19))),
spot AS (SELECT *, CASE WHEN h < 4 THEN 0.55 + 0.2 * n WHEN h < 7 THEN 1.4 - 0.2 * n ELSE 0.3 + h / 50.0 END + 0.13 * sin(n * 2.1 + h)::numeric AS p FROM seq),
val AS (
  -- Some run low instead of high. No percentage goes above 100.
  SELECT *, round(least(greatest(lo + (hi - lo) * CASE WHEN lo > 0 AND (h < 7 AND h % 2 = 1 OR hi = 100 AND unit = '%') THEN 1 - p ELSE p END, lo * 0.6), CASE unit WHEN '%' THEN 100 END),
    CASE WHEN hi <= 1 THEN greatest(places, 2) WHEN hi <= 20 THEN greatest(places, 1) ELSE places END) AS v FROM spot)
UPDATE lab_results r SET result_value = coalesce(v::text, txt), flag = CASE WHEN v > hi AND sign IS DISTINCT FROM '>' OR v = hi AND sign = '<' THEN 'High' WHEN v < lo AND sign IS DISTINCT FROM '<' THEN 'Low' ELSE 'Normal' END
FROM val WHERE val.lab_result_id = r.lab_result_id;
ALTER TABLE lab_results ENABLE TRIGGER USER; ALTER TABLE lab_orders ENABLE TRIGGER USER; ALTER TABLE encounters ENABLE TRIGGER USER;
INSERT INTO prescriptions (encounter_id, patient_id, provider_id, medication_id, dose, route, frequency, quantity, refills, prescribed_date, start_date, instructions, status)
SELECT encounter_id, 12, 1, 14, '500 mg', 'PO', 'BID', '180 tablets', 2, current_date - ago + time '09:25', current_date - ago, 'Take with food.', 'Active' FROM hist_enc WHERE n = 3;
INSERT INTO patient_emergency_contacts (patient_id, contact_name, relationship_to_patient, phone, is_primary)
SELECT 12, 'Ruth Jackson', 'Spouse', '555-3112', true WHERE NOT EXISTS (SELECT 1 FROM patient_emergency_contacts WHERE patient_id = 12);
INSERT INTO patient_immunizations (patient_id, vaccine_id, dose_number, administered_on, information_source)
SELECT 12, vaccine_id, 1, current_date - 60 - 100 * vaccine_id, 'Given here' FROM vaccines WHERE vaccine_id <= 3;
UPDATE appointments SET provider_id = 1, department_id = 9, appt_datetime = current_date + 5 + time '10:30' WHERE patient_id = 12 AND status = 'Scheduled';

-- Some insurers paid 80 percent, so more patients have a bill.
UPDATE payments p SET amount = round(p.amount * 0.8, 2) FROM claims c WHERE c.claim_id = p.claim_id AND c.claim_status = 'Paid' AND c.claim_id % 3 = 1 AND c.claim_id <= 100 AND p.payment_source = 'Insurance' AND p.payment_status = 'Completed';
UPDATE claims SET claim_status = 'Partially Paid' WHERE claim_status = 'Paid' AND claim_id % 3 = 1 AND claim_id <= 100;
-- Seventeen weekend slots become weekday slots, and every provider sees someone today.
UPDATE appointments SET appt_datetime = current_date + time '08:30' + make_interval(mins => 30 * (provider_id % 13)), status = 'Scheduled'
WHERE appointment_id IN (SELECT DISTINCT ON (provider_id) appointment_id FROM appointments WHERE status = 'Scheduled' AND patient_id <> 12 ORDER BY provider_id, appointment_id);

-- ---------- today on the wards ----------
INSERT INTO vital_signs (encounter_id, recorded_by_employee_id, temperature, heart_rate, respiratory_rate, systolic_bp, diastolic_bp, oxygen_saturation, recorded_at)
SELECT e.encounter_id, 10 + (e.encounter_id + k) % 6, 36.6 + ((e.encounter_id * 7 + k * 5) % 12) / 10.0, 66 + (e.encounter_id * 5 + k * 7) % 30, 14 + (e.encounter_id + k) % 7,
       112 + (e.encounter_id * 3 + k * 11) % 34, 68 + (e.encounter_id + k * 5) % 20, 94 + (e.encounter_id + k) % 6, date_trunc('hour', localtimestamp) - make_interval(hours => 8 * k + 1)
FROM encounters e, generate_series(0, 8) k WHERE e.status = 'Open';
INSERT INTO medication_administrations (med_order_id, scheduled_at, status, administered_at, dose_given, route, administered_by_employee_id, witness_employee_id)
SELECT mo.med_order_id, date_trunc('hour', localtimestamp) - interval '9 hours', 'Given', date_trunc('hour', localtimestamp) - interval '9 hours' + interval '6 minutes', mo.dose, mo.route, 10, CASE WHEN m.requires_witness THEN 11 END
FROM medication_orders mo JOIN encounters e USING (encounter_id) JOIN medications m USING (medication_id)
WHERE e.status = 'Open' AND mo.status = 'Active' AND mo.start_datetime < localtimestamp - interval '10 hours' AND mo.med_order_id % 2 = 0
  AND NOT EXISTS (SELECT 1 FROM clinical_alerts a WHERE a.med_order_id = mo.med_order_id AND a.status = 'Open' AND a.severity IN ('Major', 'Contraindicated'));
INSERT INTO imaging_orders (encounter_id, imaging_procedure_id, ordered_by_provider_id, priority, reason, status, ordered_at) VALUES
  (38, 1, 7, 'Urgent', 'Cough and fever', 'Ordered', localtimestamp - interval '3 hours'), (17, 13, 3, 'Routine', 'Irregular heartbeat', 'Ordered', localtimestamp - interval '5 hours'),
  (45, 2, 8, 'Routine', 'Knee pain before surgery', 'Ordered', localtimestamp - interval '7 hours'), (28, 7, 7, 'Urgent', 'Abdominal pain', 'Ordered', localtimestamp - interval '2 hours');
INSERT INTO prior_authorizations (patient_id, insurance_id, code, requested_by_provider_id, requested_at, status)
SELECT pi.patient_id, pi.insurance_id, c, 8, localtimestamp - make_interval(days => pi.patient_id % 5), 'Pending' FROM patient_insurance pi JOIN (VALUES (45, '27130'), (17, '93306'), (31, '71260')) v(p, c) ON v.p = pi.patient_id;
INSERT INTO safety_events (facility_id, patient_id, event_type, harm_level, description, occurred_at, reported_by_employee_id, status, corrective_action) VALUES
  (1, 14, 'Fall', 'Mild', 'Patient slipped beside the bed at night. No fracture on examination.', localtimestamp - interval '2 days', 10, 'Reported', NULL),
  (1, NULL, 'Equipment failure', 'None', 'Infusion pump alarm did not sound during a routine check.', localtimestamp - interval '4 days', 12, 'Under Review', NULL),
  (1, 24, 'Near miss', 'None', 'Wrong strength was picked but caught by the barcode check.', localtimestamp - interval '9 days', 49, 'Closed', 'Separated the two strengths in the medication room.');
INSERT INTO patient_messages (patient_id, provider_id, sent_by, subject, body, sent_at) VALUES
  (12, 1, 'Patient', 'Blood sugar readings', 'My morning readings were 128, 131 and 124 this week. Is that okay?', localtimestamp - interval '5 hours'),
  (5, 1, 'Patient', 'Question about my visit', 'Do I need to fast before the blood test next week?', localtimestamp - interval '1 day'),
  (3, 1, 'Patient', 'Going home', 'Can someone tell my family when I might go home?', localtimestamp - interval '2 days'),
  (7, 2, 'Patient', 'Medication question', 'The new tablet makes me dizzy. Should I keep taking it?', localtimestamp - interval '3 hours');
INSERT INTO referrals (encounter_id, referring_provider_id, referred_to_provider_id, referred_to_specialty, reason, referral_date, priority, status)
SELECT encounter_id, 1, 3, 'Cardiology', 'Check heart health because of diabetes and raised blood pressure', current_date - 20, 'Routine', 'Pending' FROM hist_enc WHERE n = 3;
INSERT INTO surgical_cases (encounter_id, room_id, primary_surgeon_id, cpt_code, procedure_name, body_side, priority, scheduled_start, scheduled_end) VALUES
  (38, 26, 9, '47562', 'Gallbladder removal, keyhole', 'Not applicable', 'Urgent', current_date + time '13:00', current_date + time '14:30'),
  (31, 25, 8, '32480', 'Lung lobe removal', 'Right', 'Elective', current_date + 1 + time '08:00', current_date + 1 + time '12:00'),
  (52, 48, 9, '49505', 'Hernia repair', 'Left', 'Elective', current_date + 3 + time '10:00', current_date + 3 + time '11:30');
INSERT INTO timesheets (employee_id, work_date, clock_in, clock_out, regular_minutes, overtime_minutes, approval_status)
SELECT employee_id, current_date - 1 - employee_id % 3, current_date - 1 - employee_id % 3 + time '07:02', current_date - 1 - employee_id % 3 + time '15:32' + make_interval(mins => 15 * (employee_id % 4)), 480, 15 * (employee_id % 4), 'Pending'
FROM employees WHERE employee_id BETWEEN 10 AND 17;
INSERT INTO appointment_waitlist (patient_id, provider_id, department_id, priority, earliest_date, latest_date, status) VALUES
  (20, 3, 2, 'Urgent', current_date, current_date + 14, 'Waiting'), (33, 8, 7, 'Routine', current_date + 3, current_date + 40, 'Waiting');
INSERT INTO chart_access_logs (user_id, patient_id, accessed_at, section_viewed, is_emergency_access) SELECT 1 + g % 12, 1 + g * 7 % 60, localtimestamp - make_interval(hours => g * 3), 'Summary', false FROM generate_series(1, 24) g;
SELECT recheck_patient(patient_id) FROM patients WHERE deleted_at IS NULL;
ANALYZE;

-- Pay runs end two weeks before today, so the next one can be created in the app.
UPDATE payroll p SET date_from = date_from - x.d, date_to = date_to - x.d FROM (SELECT max(date_to) - (current_date - 15) AS d FROM payroll) x;
UPDATE payroll SET status = CASE WHEN date_to >= current_date - 31 THEN 'Processed' ELSE 'Paid' END WHERE status IN ('Draft', 'Processed', 'Paid');

-- Past shifts are done, and everyone who can sign in has shifts coming up.
UPDATE staff_schedule SET status = 'Completed' WHERE status = 'Scheduled' AND shift_date < current_date;
INSERT INTO staff_schedule (employee_id, department_id, shift_id, shift_date, status)
SELECT e.employee_id, e.department_id, CASE WHEN p.position_name ~* 'nurse|physician|surgeon|tech' THEN 1 ELSE 11 END, current_date + d, 'Scheduled'
FROM users u JOIN employees e USING (employee_id) JOIN positions p USING (position_id), generate_series(0, 13) d
WHERE e.status = 'Active' AND e.department_id IS NOT NULL AND (d + e.employee_id) % 7 NOT IN (0, 3, 6) AND NOT EXISTS (SELECT 1 FROM staff_schedule s WHERE s.employee_id = e.employee_id AND s.shift_date = current_date + d);

-- ---------- caregivers ----------
-- Mia is William Jackson's daughter. He sees her record from his own sign-in.
DO $$ DECLARE mia int; e1 int; e2 int; o int; c int; BEGIN
  INSERT INTO patients (mrn, first_name, last_name, dob, sex, pronouns, preferred_language, phone) VALUES ('MRN-MIA', 'Mia', 'Jackson', current_date - interval '8 years 4 months', 'F', 'she/her', 'English', '555-3112') RETURNING patient_id INTO mia;
  UPDATE patients SET mrn = 'MRN' || mia WHERE patient_id = mia;
  INSERT INTO patient_proxies (caregiver_account_id, patient_id, relationship, granted_at, granted_by_user_id)
  SELECT patient_account_id, mia, 'Parent', localtimestamp - interval '200 days', (SELECT user_id FROM users WHERE username = 'brianna.morris') FROM patient_accounts WHERE patient_id = 12;
  INSERT INTO patient_insurance (patient_id, insurance_id, policy_number, is_primary) VALUES (mia, 7, 'UHC-10012-02', true);
  INSERT INTO patient_emergency_contacts (patient_id, contact_name, relationship_to_patient, phone, is_primary) VALUES (mia, 'William Jackson', 'Father', '555-3111', true), (mia, 'Ruth Jackson', 'Mother', '555-3112', false);
  INSERT INTO patient_allergies (patient_id, allergy_id, recorded_by_provider_id, reaction, severity, noted_date, status) SELECT mia, allergy_id, 6, 'Hives', 'Moderate', current_date - 900, 'Active' FROM allergies WHERE allergen_name = 'Peanuts';
  INSERT INTO patient_immunizations (patient_id, vaccine_id, dose_number, administered_on, information_source)
  SELECT mia, v, d, current_date - ago, 'Given here' FROM (VALUES (2, 1, 2980), (4, 1, 2920), (3, 1, 2920), (1, 1, 2650), (5, 1, 2650), (1, 2, 1550), (4, 5, 1550), (8, 1, 60)) x(v, d, ago);
  INSERT INTO encounters (patient_id, department_id, attending_provider_id, encounter_type, admit_datetime, discharge_datetime, discharge_disposition, status)
  VALUES (mia, 6, 6, 'Outpatient', current_date - 200 + time '10:00', current_date - 200 + time '10:40', 'Home', 'Closed') RETURNING encounter_id INTO e1;
  INSERT INTO encounters (patient_id, department_id, attending_provider_id, encounter_type, admit_datetime, discharge_datetime, discharge_disposition, status)
  VALUES (mia, 6, 6, 'Outpatient', current_date - 60 + time '10:00', current_date - 60 + time '10:40', 'Home', 'Closed') RETURNING encounter_id INTO e2;
  INSERT INTO vital_signs (encounter_id, recorded_by_employee_id, temperature, heart_rate, respiratory_rate, systolic_bp, diastolic_bp, oxygen_saturation, weight_kg, height_cm, bmi, recorded_at) VALUES
    (e1, 25, 36.7, 92, 20, 98, 60, 99, 25.4, 126, 16.0, current_date - 200 + time '10:05'), (e2, 25, 36.8, 88, 20, 100, 62, 99, 26.6, 128, 16.2, current_date - 60 + time '10:05');
  INSERT INTO diagnoses (encounter_id, icd10_code, description, diagnosis_type, diagnosed_by_provider_id, diagnosed_datetime) VALUES (e2, 'Z00.129', 'Child health exam', 'Final', 6, current_date - 60 + time '10:30');
  INSERT INTO lab_orders (encounter_id, ordered_by_provider_id, order_datetime, status) VALUES (e1, 6, current_date - 200 + time '10:20', 'Resulted') RETURNING lab_order_id INTO o;
  INSERT INTO lab_order_items VALUES (o, 4), (o, 71);
  INSERT INTO lab_results (lab_order_id, lab_test_id, result_value, result_datetime, flag) VALUES (o, 4, '11.6', current_date - 200 + time '15:00', 'Low'), (o, 71, '14', current_date - 200 + time '15:00', 'Normal');
  INSERT INTO lab_orders (encounter_id, ordered_by_provider_id, order_datetime, status) VALUES (e2, 6, current_date - 60 + time '10:20', 'Resulted') RETURNING lab_order_id INTO o;
  INSERT INTO lab_order_items VALUES (o, 4), (o, 71);
  INSERT INTO lab_results (lab_order_id, lab_test_id, result_value, result_datetime, flag) VALUES (o, 4, '12.7', current_date - 60 + time '15:00', 'Normal'), (o, 71, '31', current_date - 60 + time '15:00', 'Normal');
  INSERT INTO clinical_notes (provider_id, encounter_id, note_type_id, note_title, note_text, note_status, created_at, signed_at) VALUES
    (6, e2, 7, 'Yearly check-up', 'Growing well. Iron level is back in the usual range after three months of iron-rich food. Flu shot given.', 'Signed', current_date - 60 + time '10:30', current_date - 60 + time '10:45');
  INSERT INTO discharge_notes (encounter_id, patient_id, provider_id, discharge_diagnosis, instructions, follow_up_date, follow_up_location, return_precautions, discharge_status, created_at, signed_at, delivered_at) VALUES
    (e2, mia, 6, 'Child health exam', 'Keep offering beans, eggs and leafy greens. Mia can do all sports.', current_date + 300, 'Main Hospital, Pediatrics', 'Call us for a fever above 39 C or for hives after food.', 'Delivered', current_date - 60 + time '10:40', current_date - 60 + time '10:45', current_date - 60 + time '11:00');
  INSERT INTO procedures (encounter_id, performed_by_provider_id, cpt_code, description, procedure_datetime) VALUES (e2, 6, '99393', 'Pediatric preventive visit age 5-11', current_date - 60 + time '10:00');
  c := submit_claim(e2, NULL);
  PERFORM decide_claim(c, (SELECT round(total_amount * 0.8, 2) FROM claims WHERE claim_id = c), NULL, NULL);
  UPDATE claims SET submitted_datetime = current_date - 60 + time '16:00', reviewed_at = current_date - 50 + time '11:00' WHERE claim_id = c;
  UPDATE payments SET payment_datetime = current_date - 50 + time '11:00' WHERE claim_id = c;
  INSERT INTO patient_messages (patient_id, provider_id, sent_by, subject, body, sent_at, written_by) VALUES
    (mia, 6, 'Patient', 'School form', 'Mia needs a form for sports at school. Can you sign it?', localtimestamp - interval '3 days', 'William Jackson (Parent)'),
    (mia, 6, 'Provider', 'School form', 'Yes. Bring it to the next visit and I will sign it.', localtimestamp - interval '2 days', NULL);
  INSERT INTO appointments (patient_id, provider_id, department_id, appt_datetime, duration_minutes, status) VALUES (mia, 6, 6, current_date + 12 + time '16:00', 30, 'Scheduled');
END $$;

-- ---------- payment plans ----------
INSERT INTO payment_plans (claim_id, patient_id, total, months, first_due, created_at)
SELECT claim_id, patient_id, patient_owes, CASE WHEN patient_owes > 1000 THEN 12 ELSE 6 END, current_date - 35, localtimestamp - interval '65 days' FROM v_claim_balance WHERE claim_id IN (4, 24);
SELECT pay_bill(claim_id, patient_id, sum(amount), 'Debit Card') FROM v_plan_installment WHERE n <= CASE claim_id WHEN 4 THEN 2 ELSE 1 END AND claim_id IN (4, 24) GROUP BY claim_id, patient_id;
UPDATE payments SET payment_datetime = localtimestamp - interval '36 days' WHERE claim_id IN (4, 24) AND payment_source = 'Patient' AND transaction_reference LIKE 'DEMO-%';

-- ---------- prices ----------
INSERT INTO service_prices (code, service_name, kind, price) VALUES
  ('99213', 'Doctor visit', 'Visits', 200), ('99212', 'Short follow-up visit', 'Visits', 135), ('99393', 'Child check-up, age 5 to 11', 'Visits', 185), ('99283', 'Emergency visit', 'Visits', 540),
  ('71045', 'Chest X-ray', 'Scans', 200), ('73562', 'Knee X-ray', 'Scans', 185), ('77067', 'Mammogram, both sides', 'Scans', 245), ('93306', 'Heart ultrasound', 'Scans', 620), ('70450', 'CT scan of the head', 'Scans', 690), ('71260', 'CT scan of the chest with contrast', 'Scans', 820), ('70551', 'MRI of the brain', 'Scans', 1250), ('72148', 'MRI of the lower back', 'Scans', 1180),
  ('93000', 'Heart tracing (ECG)', 'Tests', 120), ('85025', 'Complete blood count', 'Tests', 45), ('80061', 'Cholesterol test', 'Tests', 60), ('83036', 'Diabetes blood test (A1C)', 'Tests', 55), ('94010', 'Breathing test', 'Tests', 140), ('95816', 'Brain wave test (EEG)', 'Tests', 410),
  ('20610', 'Joint injection', 'Treatments', 260), ('43235', 'Upper stomach camera exam', 'Treatments', 1450), ('90471', 'Vaccine visit', 'Treatments', 85);
UPDATE service_prices SET is_preventive = code IN ('99393', '77067', '90471'), is_emergency = code = '99283';
-- All amounts are made up, except Medicare Part B, which uses its real 2026 deductible, 20 percent share and lack of a yearly limit.
INSERT INTO plan_benefits (insurance_id, covers_outpatient, hospital_in_network, visit_copay, emergency_copay, patient_percent, deductible, out_of_pocket_max, out_percent, out_deductible, out_max) VALUES
  (1, true, true, 40, 350, 20, 1500, 7000, 40, 3000, 14000), (2, true, true, 25, 250, 10, 500, 4000, 30, 1000, 8000), (3, true, true, 20, 250, 20, 1200, 6000, NULL, NULL, NULL),
  (4, true, true, 20, 200, 10, 750, 4500, NULL, NULL, NULL), (5, true, true, 30, 300, 10, 1000, 5000, 40, 2000, 10000), (6, true, true, 30, 300, 10, 800, 4500, 30, 1600, 9000),
  (7, true, true, 20, 250, 20, 1000, 5500, NULL, NULL, NULL), (8, true, true, 35, 350, 20, 2500, 8000, NULL, NULL, NULL), (9, true, true, 40, 300, 20, 1500, 6500, 40, 3000, 13000),
  (10, true, true, 30, 300, 10, 900, 4800, 30, 1800, 9600), (11, true, true, 20, 250, 20, 1500, 6500, NULL, NULL, NULL), (12, true, true, 30, 300, 10, 1200, 5500, NULL, NULL, NULL),
  (13, true, true, 30, 300, 10, 1000, 5000, 30, 2000, 10000), (14, true, false, 20, 250, 20, 1300, 6000, NULL, NULL, NULL), (15, true, true, 35, 350, 20, 2200, 7500, NULL, NULL, NULL),
  (16, true, true, 40, 400, 30, 3000, 8500, NULL, NULL, NULL), (17, true, true, 30, 250, 10, 600, 4000, 30, 1200, 8000), (18, true, true, 40, 350, 20, 2000, 7500, NULL, NULL, NULL),
  (19, false, true, NULL, NULL, 0, 0, NULL, NULL, NULL, NULL), (20, true, true, NULL, NULL, 20, 283, NULL, 20, 283, NULL), (21, true, true, 20, 120, 20, 0, 5000, NULL, NULL, NULL),
  (22, false, true, NULL, NULL, 0, 0, NULL, NULL, NULL, NULL), (23, true, true, 4, 8, 0, 0, 250, NULL, NULL, NULL), (24, true, true, 2, 5, 0, 0, 250, NULL, NULL, NULL),
  (25, true, false, 20, 250, 20, 1000, 5500, NULL, NULL, NULL), (26, true, false, 15, 200, 10, 250, 3500, NULL, NULL, NULL), (27, true, true, 20, 120, 10, 0, 4500, NULL, NULL, NULL),
  (28, true, false, 35, 300, 20, 1000, 6000, 40, 2500, 12000), (29, true, true, 25, 75, 0, 0, 3000, NULL, NULL, NULL), (30, true, true, 35, 100, 20, 350, 3500, 25, 700, 7000);
-- Each patient starts at a different point: nothing paid, part of the deductible, all of it, or the yearly limit reached.
INSERT INTO plan_year_spending (patient_id, insurance_id, plan_year, toward_deductible, copays)
SELECT patient_id, insurance_id, extract(year FROM current_date), CASE WHEN patient_id % 20 = 4 THEN coalesce(d.lim, d.ded) ELSE round(d.ded * (ARRAY[0, 0.3, 0.55, 0.8, 1])[patient_id % 5 + 1], 0) END, CASE WHEN patient_id % 5 = 0 THEN 0 ELSE 15 * (patient_id % 9) END
FROM (SELECT DISTINCT patient_id, insurance_id FROM patient_insurance WHERE deleted_at IS NULL) p JOIN plan_benefits b USING (insurance_id)
CROSS JOIN LATERAL (SELECT CASE WHEN hospital_in_network OR out_percent IS NULL THEN deductible ELSE out_deductible END AS ded, CASE WHEN hospital_in_network OR out_percent IS NULL THEN out_of_pocket_max ELSE out_max END AS lim) d;

-- ---------- video visits and requests ----------
DO $$ DECLARE a int; BEGIN
  UPDATE appointments SET appt_datetime = appt_datetime + interval '7 days' WHERE provider_id = 1 AND status = 'Scheduled' AND appt_datetime = current_date + time '16:30';
  INSERT INTO appointments (patient_id, provider_id, department_id, appt_datetime, duration_minutes, status) VALUES (12, 1, 9, current_date + time '16:30', 30, 'Scheduled') RETURNING appointment_id INTO a;
  INSERT INTO telehealth_sessions (appointment_id, platform, patient_state, outcome) VALUES (a, 'Video visit', 'IN', 'Scheduled');
END $$;
INSERT INTO appointment_requests (full_name, dob, phone, preferred_language, department_id, provider_id, reason, best_time, visit_kind, created_at) VALUES
  ('Elena Vargas', '1988-03-14', '555-7741', 'Spanish', 2, 3, 'My heart skips beats when I climb the stairs.', 'Morning', 'In person', localtimestamp - interval '2 hours'),
  ('Thomas Reid', '1961-11-02', '555-7752', 'English', 7, NULL, 'My knee has hurt for three months.', 'Any', 'In person', localtimestamp - interval '20 hours'),
  ((SELECT first_name || ' ' || last_name FROM patients WHERE patient_id = 30), (SELECT dob FROM patients WHERE patient_id = 30), '555-7763', 'English', 8, 5, 'Headaches almost every day since last month.', 'Afternoon', 'Video', localtimestamp - interval '26 hours');
UPDATE providers SET languages = CASE provider_id % 5 WHEN 2 THEN '{English,Spanish}' WHEN 4 THEN '{English,French}' WHEN 0 THEN '{English,Spanish,French}' ELSE '{English}' END::text[];
