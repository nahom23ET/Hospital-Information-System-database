-- Hospital Information System: views, procedures, room status and audit logging
--
-- Run after dump.sql:
--   mysql -u root -p < his_features.sql
--
-- Safe to run again. It adds 5 views, 4 procedures and the triggers below,
-- and replaces the 5 insert-only audit triggers that come with dump.sql.
--
-- To record who made a change, set the staff user first in the same connection:
--   SET @app_user_id = 1;   -- a users.user_id, or NULL

USE `hospital_information_system`;

-- ---------------------------------------------------------------- Views

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_encounter_summary AS
SELECT e.encounter_id, e.patient_id, p.mrn,
       CONCAT(p.first_name, ' ', p.last_name) AS patient_name,
       e.attending_provider_id,
       CONCAT(emp.first_name, ' ', emp.last_name) AS provider_name,
       d.department_name, r.room_number,
       e.encounter_type, e.status, e.admit_datetime, e.discharge_datetime,
       (SELECT COUNT(*) FROM diagnoses dx WHERE dx.encounter_id = e.encounter_id) AS diagnosis_count,
       (SELECT COUNT(*) FROM procedures px WHERE px.encounter_id = e.encounter_id) AS procedure_count
FROM encounters e
JOIN patients p ON p.patient_id = e.patient_id
LEFT JOIN providers pr ON pr.provider_id = e.attending_provider_id
LEFT JOIN employees emp ON emp.employee_id = pr.employee_id
LEFT JOIN departments d ON d.department_id = e.department_id
LEFT JOIN rooms r ON r.room_id = e.room_id
WHERE e.deleted_at IS NULL;

-- Only completed payments count towards total_paid.
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_claim_status AS
SELECT c.claim_id, c.encounter_id, c.claim_status, ip.payer_name, ip.plan_name,
       c.submitted_datetime, c.denial_code, c.denial_reason, c.total_amount,
       COALESCE(pay.total_paid, 0.00) AS total_paid,
       c.total_amount - COALESCE(pay.total_paid, 0.00) AS balance_due
FROM claims c
LEFT JOIN insurance_plans ip ON ip.insurance_id = c.insurance_id
LEFT JOIN (SELECT claim_id, SUM(amount) AS total_paid
           FROM payments WHERE payment_status = 'Completed'
           GROUP BY claim_id) pay ON pay.claim_id = c.claim_id;

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_payroll_detail AS
SELECT pi.payroll_id, pr.ref_no, pr.date_from, pr.date_to, pr.status AS payroll_status,
       pi.employee_id, e.employee_no, CONCAT(e.first_name, ' ', e.last_name) AS employee_name,
       pi.present_days, pi.absent_days, pi.late_minutes,
       pi.base_salary, pi.allowances_total, pi.deductions_total, pi.net_pay,
       (SELECT GROUP_CONCAT(a.allowance_name, ': ', pa.amount ORDER BY a.allowance_name SEPARATOR '; ')
          FROM payroll_item_allowances pa JOIN allowances a ON a.allowance_id = pa.allowance_id
         WHERE pa.payroll_id = pi.payroll_id AND pa.employee_id = pi.employee_id) AS allowances,
       (SELECT GROUP_CONCAT(dd.deduction_name, ': ', pd.amount ORDER BY dd.deduction_name SEPARATOR '; ')
          FROM payroll_item_deductions pd JOIN deductions dd ON dd.deduction_id = pd.deduction_id
         WHERE pd.payroll_id = pi.payroll_id AND pd.employee_id = pi.employee_id) AS deductions
FROM payroll_items pi
JOIN payroll pr ON pr.payroll_id = pi.payroll_id
JOIN employees e ON e.employee_id = pi.employee_id;

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_provider_schedule AS
SELECT pr.provider_id, CONCAT(e.first_name, ' ', e.last_name) AS provider_name, pr.specialty,
       ss.schedule_id, ss.shift_date, s.shift_name, s.start_time, s.end_time,
       d.department_name, ss.status
FROM providers pr
JOIN employees e ON e.employee_id = pr.employee_id
JOIN staff_schedule ss ON ss.employee_id = pr.employee_id
JOIN shifts s ON s.shift_id = ss.shift_id
LEFT JOIN departments d ON d.department_id = ss.department_id
WHERE pr.deleted_at IS NULL;

CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_lab_results_with_flags AS
SELECT lr.lab_result_id, lr.lab_order_id, lo.encounter_id, e.patient_id,
       lt.test_name, lr.result_value, lt.unit, lt.reference_range, lr.flag,
       COALESCE(lr.flag IN ('High', 'Low'), FALSE) AS is_out_of_range, lr.result_datetime
FROM lab_results lr
JOIN lab_tests lt ON lt.lab_test_id = lr.lab_test_id
JOIN lab_orders lo ON lo.lab_order_id = lr.lab_order_id
JOIN encounters e ON e.encounter_id = lo.encounter_id;

-- ---------------------------------------------------------- Room status
-- A room is Occupied while any open encounter uses it, otherwise Available.
-- Rooms under Maintenance are never changed.

DROP PROCEDURE IF EXISTS sp_refresh_room_status;
DROP TRIGGER IF EXISTS encounter_room_insert_trigger;
DROP TRIGGER IF EXISTS encounter_room_update_trigger;
DROP TRIGGER IF EXISTS encounter_room_delete_trigger;

DELIMITER ;;
CREATE PROCEDURE sp_refresh_room_status(IN p_room_id INT)
BEGIN
    UPDATE rooms
    SET status = IF(EXISTS (SELECT 1 FROM encounters e
                            WHERE e.room_id = p_room_id AND e.status = 'Open'
                              AND e.deleted_at IS NULL), 'Occupied', 'Available')
    WHERE room_id = p_room_id AND NOT (status <=> 'Maintenance');
END;;

CREATE TRIGGER encounter_room_insert_trigger AFTER INSERT ON encounters FOR EACH ROW
BEGIN
    IF NEW.room_id IS NOT NULL THEN CALL sp_refresh_room_status(NEW.room_id); END IF;
END;;

CREATE TRIGGER encounter_room_update_trigger AFTER UPDATE ON encounters FOR EACH ROW
BEGIN
    IF NOT (OLD.room_id <=> NEW.room_id AND OLD.status <=> NEW.status
            AND OLD.deleted_at <=> NEW.deleted_at) THEN
        IF OLD.room_id IS NOT NULL THEN CALL sp_refresh_room_status(OLD.room_id); END IF;
        IF NEW.room_id IS NOT NULL AND NOT (OLD.room_id <=> NEW.room_id) THEN
            CALL sp_refresh_room_status(NEW.room_id);
        END IF;
    END IF;
END;;

CREATE TRIGGER encounter_room_delete_trigger AFTER DELETE ON encounters FOR EACH ROW
BEGIN
    IF OLD.room_id IS NOT NULL THEN CALL sp_refresh_room_status(OLD.room_id); END IF;
END;;
DELIMITER ;

-- Bring existing rooms in line with the encounters already recorded.
UPDATE rooms r
SET r.status = IF(EXISTS (SELECT 1 FROM encounters e
                          WHERE e.room_id = r.room_id AND e.status = 'Open'
                            AND e.deleted_at IS NULL), 'Occupied', 'Available')
WHERE NOT (r.status <=> 'Maintenance');

-- ----------------------------------------------------------- Procedures

DROP PROCEDURE IF EXISTS sp_close_encounter;
DROP PROCEDURE IF EXISTS sp_create_encounter_from_checkin;
DROP PROCEDURE IF EXISTS sp_submit_claim;
DROP PROCEDURE IF EXISTS sp_generate_payroll;

DELIMITER ;;
-- Closes an open encounter. Triggers set the discharge time and free the room.
CREATE PROCEDURE sp_close_encounter(IN p_encounter_id INT, IN p_discharge_disposition VARCHAR(100))
BEGIN
    UPDATE encounters
    SET status = 'Closed',
        discharge_disposition = COALESCE(p_discharge_disposition, discharge_disposition)
    WHERE encounter_id = p_encounter_id AND status = 'Open' AND deleted_at IS NULL;
    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'No open encounter with this ID';
    END IF;
END;;

-- Opens an encounter for a check-in. Provider and department come from the
-- appointment, if there is one. p_room_id may be NULL.
CREATE PROCEDURE sp_create_encounter_from_checkin(
    IN p_checkin_id INT, IN p_encounter_type VARCHAR(20), IN p_room_id INT)
BEGIN
    DECLARE v_patient_id, v_provider_id, v_department_id, v_encounter_id INT;
    DECLARE v_room_status VARCHAR(20);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    START TRANSACTION;
    SELECT patient_id INTO v_patient_id FROM check_ins WHERE checkin_id = p_checkin_id FOR UPDATE;
    IF v_patient_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'No check-in with this ID';
    END IF;
    IF EXISTS (SELECT 1 FROM encounters WHERE checkin_id = p_checkin_id AND deleted_at IS NULL) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This check-in already has an encounter';
    END IF;
    IF p_room_id IS NOT NULL THEN
        SELECT status INTO v_room_status FROM rooms WHERE room_id = p_room_id FOR UPDATE;
        IF NOT (v_room_status <=> 'Available') THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This room is not available';
        END IF;
    END IF;
    SELECT a.provider_id, a.department_id INTO v_provider_id, v_department_id
    FROM check_ins c LEFT JOIN appointments a ON a.appointment_id = c.appointment_id
    WHERE c.checkin_id = p_checkin_id;

    INSERT INTO encounters (patient_id, department_id, attending_provider_id, room_id,
                            checkin_id, encounter_type, admit_datetime, status)
    VALUES (v_patient_id, v_department_id, v_provider_id, p_room_id,
            p_checkin_id, p_encounter_type, NOW(), 'Open');
    SET v_encounter_id = LAST_INSERT_ID();
    COMMIT;
    SELECT v_encounter_id AS encounter_id;
END;;

-- Creates a claim for all charges on an encounter. If p_insurance_id is NULL,
-- the patient's primary plan is used, or their only plan. A new claim is refused while the
-- encounter already has one that is not Denied or Closed.
CREATE PROCEDURE sp_submit_claim(IN p_encounter_id INT, IN p_insurance_id INT)
BEGIN
    DECLARE v_patient_id, v_insurance_id, v_claim_id INT;
    DECLARE v_total DECIMAL(10,2);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    START TRANSACTION;
    SELECT patient_id INTO v_patient_id FROM encounters
    WHERE encounter_id = p_encounter_id AND deleted_at IS NULL FOR UPDATE;
    IF v_patient_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'No encounter with this ID';
    END IF;
    IF EXISTS (SELECT 1 FROM claims WHERE encounter_id = p_encounter_id
               AND NOT (claim_status <=> 'Denied' OR claim_status <=> 'Closed')) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This encounter already has an active claim';
    END IF;
    SELECT MIN(insurance_id) INTO v_insurance_id FROM patient_insurance
    WHERE patient_id = v_patient_id AND deleted_at IS NULL
      AND (effective_date IS NULL OR effective_date <= CURDATE())
      AND (expiration_date IS NULL OR expiration_date >= CURDATE())
      AND IF(p_insurance_id IS NULL, is_primary = 1, insurance_id = p_insurance_id);
    IF v_insurance_id IS NULL AND p_insurance_id IS NULL THEN
        -- No plan is marked primary: use the patient's plan if there is only one.
        SELECT IF(COUNT(*) = 1, MIN(insurance_id), NULL) INTO v_insurance_id FROM patient_insurance
        WHERE patient_id = v_patient_id AND deleted_at IS NULL
          AND (effective_date IS NULL OR effective_date <= CURDATE())
          AND (expiration_date IS NULL OR expiration_date >= CURDATE());
    END IF;
    IF v_insurance_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The patient has no matching active insurance';
    END IF;
    SELECT SUM(amount) INTO v_total FROM charges WHERE encounter_id = p_encounter_id;
    IF COALESCE(v_total, 0) <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This encounter has no charges to claim';
    END IF;

    INSERT INTO claims (encounter_id, insurance_id, claim_status, total_amount, submitted_datetime)
    VALUES (p_encounter_id, v_insurance_id, 'Submitted', v_total, NOW());
    SET v_claim_id = LAST_INSERT_ID();
    INSERT INTO claim_insurances (claim_id, insurance_id, sequence, billed_amount, status)
    VALUES (v_claim_id, v_insurance_id, 1, v_total, 'Submitted');
    COMMIT;
    SELECT v_claim_id AS claim_id, v_total AS total_amount;
END;;

-- Creates a Draft payroll run with an item for every active employee.
--   Salaried: employees.base_salary is the pay for one period, as in the sample data.
--   Hourly:   approved timesheets x pay_rate, with overtime at 1.5x.
--   Late minutes: counted only when the timesheet matches the employee's own shift that day.
--   Percentage allowances and deductions are taken from base pay.
CREATE PROCEDURE sp_generate_payroll(
    IN p_ref_no VARCHAR(50), IN p_date_from DATE, IN p_date_to DATE, IN p_pay_type VARCHAR(20))
BEGIN
    DECLARE v_payroll_id INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    IF p_date_from IS NULL OR p_date_to IS NULL OR p_date_from > p_date_to THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The pay period dates are not valid';
    END IF;
    IF p_pay_type IS NULL OR p_pay_type NOT IN ('Weekly', 'Biweekly', 'Monthly') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Pay type must be Weekly, Biweekly or Monthly';
    END IF;

    START TRANSACTION;
    IF EXISTS (SELECT 1 FROM payroll WHERE status NOT IN ('Void', 'Cancelled')
               AND pay_type <> 'Adjustment'
               AND date_from <= p_date_to AND date_to >= p_date_from) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A payroll run already covers these dates';
    END IF;

    INSERT INTO payroll (ref_no, date_from, date_to, pay_type, status)
    VALUES (p_ref_no, p_date_from, p_date_to, p_pay_type, 'Draft');
    SET v_payroll_id = LAST_INSERT_ID();

    INSERT INTO payroll_items (payroll_id, employee_id, present_days, absent_days, late_minutes, base_salary)
    SELECT v_payroll_id, e.employee_id, COALESCE(t.present_days, 0), COALESCE(ab.absent_days, 0),
           COALESCE(t.late_minutes, 0),
           ROUND(IF(e.pay_type = 'Salary', COALESCE(e.base_salary, 0),
                    COALESCE(e.pay_rate, 0) * COALESCE(t.paid_minutes, 0) / 60), 2)
    FROM employees e
    LEFT JOIN (SELECT ts.employee_id, COUNT(DISTINCT ts.work_date) AS present_days,
                      SUM(COALESCE(ts.regular_minutes, 0) + 1.5 * COALESCE(ts.overtime_minutes, 0)) AS paid_minutes,
                      SUM(GREATEST(COALESCE(TIMESTAMPDIFF(MINUTE,
                          TIMESTAMP(ss.shift_date, s.start_time), ts.clock_in), 0), 0)) AS late_minutes
               FROM timesheets ts
               LEFT JOIN staff_schedule ss ON ss.schedule_id = ts.schedule_id
                    AND ss.employee_id = ts.employee_id AND ss.shift_date = ts.work_date
               LEFT JOIN shifts s ON s.shift_id = ss.shift_id
               WHERE ts.approval_status = 'Approved' AND ts.work_date BETWEEN p_date_from AND p_date_to
               GROUP BY ts.employee_id) t ON t.employee_id = e.employee_id
    LEFT JOIN (SELECT employee_id, COUNT(DISTINCT shift_date) AS absent_days FROM staff_schedule
               WHERE status = 'NoShow' AND shift_date BETWEEN p_date_from AND p_date_to
               GROUP BY employee_id) ab ON ab.employee_id = e.employee_id
    WHERE e.status = 'Active' AND e.hire_date <= p_date_to;

    INSERT INTO payroll_item_allowances (payroll_id, employee_id, allowance_id, amount)
    SELECT v_payroll_id, pi.employee_id, ea.allowance_id,
           ROUND(IF(ea.calc_type = 'Percentage', pi.base_salary * ea.amount / 100, ea.amount), 2)
    FROM payroll_items pi JOIN employee_allowances ea ON ea.employee_id = pi.employee_id
    WHERE pi.payroll_id = v_payroll_id AND ea.effective_date <= p_date_to;

    INSERT INTO payroll_item_deductions (payroll_id, employee_id, deduction_id, amount)
    SELECT v_payroll_id, pi.employee_id, ed.deduction_id,
           ROUND(IF(ed.calc_type = 'Percentage', pi.base_salary * ed.amount / 100, ed.amount), 2)
    FROM payroll_items pi JOIN employee_deductions ed ON ed.employee_id = pi.employee_id
    WHERE pi.payroll_id = v_payroll_id AND ed.effective_date <= p_date_to;

    UPDATE payroll_items pi
    LEFT JOIN (SELECT employee_id, SUM(amount) AS total FROM payroll_item_allowances
               WHERE payroll_id = v_payroll_id GROUP BY employee_id) a ON a.employee_id = pi.employee_id
    LEFT JOIN (SELECT employee_id, SUM(amount) AS total FROM payroll_item_deductions
               WHERE payroll_id = v_payroll_id GROUP BY employee_id) d ON d.employee_id = pi.employee_id
    SET pi.allowances_total = COALESCE(a.total, 0),
        pi.deductions_total = COALESCE(d.total, 0),
        pi.net_pay = pi.base_salary + COALESCE(a.total, 0) - COALESCE(d.total, 0)
    WHERE pi.payroll_id = v_payroll_id;
    COMMIT;
    SELECT v_payroll_id AS payroll_id, COUNT(*) AS employees, SUM(net_pay) AS total_net_pay
    FROM payroll_items WHERE payroll_id = v_payroll_id;
END;;
DELIMITER ;

-- -------------------------------------------------------- Audit logging
-- Inserts, updates and deletes on 22 core tables are recorded with before and
-- after values. Password hashes are never copied into the log. For tables with
-- a two-column key, entity_pk holds the first column and the JSON holds both.
-- MySQL does not fire triggers for rows removed by a foreign key cascade.

ALTER TABLE audit_logs MODIFY old_values_json MEDIUMTEXT, MODIFY new_values_json MEDIUMTEXT;

DROP TRIGGER IF EXISTS claim_audit_trigger;
DROP TRIGGER IF EXISTS payment_audit_trigger;
DROP TRIGGER IF EXISTS lab_order_audit_trigger;
DROP TRIGGER IF EXISTS user_account_audit_trigger;
DROP TRIGGER IF EXISTS patient_account_audit_trigger;
DROP TRIGGER IF EXISTS audit_logs_no_update;
DROP TRIGGER IF EXISTS audit_logs_no_delete;
DROP TRIGGER IF EXISTS audit_patients_insert;
DROP TRIGGER IF EXISTS audit_patients_update;
DROP TRIGGER IF EXISTS audit_patients_delete;
DROP TRIGGER IF EXISTS audit_patient_accounts_insert;
DROP TRIGGER IF EXISTS audit_patient_accounts_update;
DROP TRIGGER IF EXISTS audit_patient_accounts_delete;
DROP TRIGGER IF EXISTS audit_patient_allergies_insert;
DROP TRIGGER IF EXISTS audit_patient_allergies_update;
DROP TRIGGER IF EXISTS audit_patient_allergies_delete;
DROP TRIGGER IF EXISTS audit_patient_insurance_insert;
DROP TRIGGER IF EXISTS audit_patient_insurance_update;
DROP TRIGGER IF EXISTS audit_patient_insurance_delete;
DROP TRIGGER IF EXISTS audit_appointments_insert;
DROP TRIGGER IF EXISTS audit_appointments_update;
DROP TRIGGER IF EXISTS audit_appointments_delete;
DROP TRIGGER IF EXISTS audit_encounters_insert;
DROP TRIGGER IF EXISTS audit_encounters_update;
DROP TRIGGER IF EXISTS audit_encounters_delete;
DROP TRIGGER IF EXISTS audit_diagnoses_insert;
DROP TRIGGER IF EXISTS audit_diagnoses_update;
DROP TRIGGER IF EXISTS audit_diagnoses_delete;
DROP TRIGGER IF EXISTS audit_procedures_insert;
DROP TRIGGER IF EXISTS audit_procedures_update;
DROP TRIGGER IF EXISTS audit_procedures_delete;
DROP TRIGGER IF EXISTS audit_clinical_notes_insert;
DROP TRIGGER IF EXISTS audit_clinical_notes_update;
DROP TRIGGER IF EXISTS audit_clinical_notes_delete;
DROP TRIGGER IF EXISTS audit_prescriptions_insert;
DROP TRIGGER IF EXISTS audit_prescriptions_update;
DROP TRIGGER IF EXISTS audit_prescriptions_delete;
DROP TRIGGER IF EXISTS audit_medication_orders_insert;
DROP TRIGGER IF EXISTS audit_medication_orders_update;
DROP TRIGGER IF EXISTS audit_medication_orders_delete;
DROP TRIGGER IF EXISTS audit_lab_orders_insert;
DROP TRIGGER IF EXISTS audit_lab_orders_update;
DROP TRIGGER IF EXISTS audit_lab_orders_delete;
DROP TRIGGER IF EXISTS audit_lab_results_insert;
DROP TRIGGER IF EXISTS audit_lab_results_update;
DROP TRIGGER IF EXISTS audit_lab_results_delete;
DROP TRIGGER IF EXISTS audit_charges_insert;
DROP TRIGGER IF EXISTS audit_charges_update;
DROP TRIGGER IF EXISTS audit_charges_delete;
DROP TRIGGER IF EXISTS audit_claims_insert;
DROP TRIGGER IF EXISTS audit_claims_update;
DROP TRIGGER IF EXISTS audit_claims_delete;
DROP TRIGGER IF EXISTS audit_payments_insert;
DROP TRIGGER IF EXISTS audit_payments_update;
DROP TRIGGER IF EXISTS audit_payments_delete;
DROP TRIGGER IF EXISTS audit_payroll_insert;
DROP TRIGGER IF EXISTS audit_payroll_update;
DROP TRIGGER IF EXISTS audit_payroll_delete;
DROP TRIGGER IF EXISTS audit_payroll_items_insert;
DROP TRIGGER IF EXISTS audit_payroll_items_update;
DROP TRIGGER IF EXISTS audit_payroll_items_delete;
DROP TRIGGER IF EXISTS audit_employees_insert;
DROP TRIGGER IF EXISTS audit_employees_update;
DROP TRIGGER IF EXISTS audit_employees_delete;
DROP TRIGGER IF EXISTS audit_users_insert;
DROP TRIGGER IF EXISTS audit_users_update;
DROP TRIGGER IF EXISTS audit_users_delete;
DROP TRIGGER IF EXISTS audit_user_roles_insert;
DROP TRIGGER IF EXISTS audit_user_roles_update;
DROP TRIGGER IF EXISTS audit_user_roles_delete;
DROP TRIGGER IF EXISTS audit_role_permissions_insert;
DROP TRIGGER IF EXISTS audit_role_permissions_update;
DROP TRIGGER IF EXISTS audit_role_permissions_delete;

DELIMITER ;;
CREATE TRIGGER audit_patients_insert AFTER INSERT ON patients FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'patients', NEW.patient_id, LEFT('patient_id,mrn,first_name,preferred_name,middle_name,last_name,dob,sex,gender_identity,pronouns,race,ethnicity,preferred_language,phone,created_at,updated_at,deleted_at', 255), NULL,
    JSON_OBJECT('patient_id', NEW.patient_id, 'mrn', NEW.mrn, 'first_name', NEW.first_name, 'preferred_name', NEW.preferred_name, 'middle_name', NEW.middle_name, 'last_name', NEW.last_name, 'dob', NEW.dob, 'sex', NEW.sex, 'gender_identity', NEW.gender_identity, 'pronouns', NEW.pronouns, 'race', NEW.race, 'ethnicity', NEW.ethnicity, 'preferred_language', NEW.preferred_language, 'phone', NEW.phone, 'created_at', NEW.created_at, 'updated_at', NEW.updated_at, 'deleted_at', NEW.deleted_at), 'SUCCESS');;

CREATE TRIGGER audit_patients_update AFTER UPDATE ON patients FOR EACH ROW
IF NOT (OLD.patient_id <=> NEW.patient_id AND OLD.mrn <=> NEW.mrn AND OLD.first_name <=> NEW.first_name AND OLD.preferred_name <=> NEW.preferred_name AND OLD.middle_name <=> NEW.middle_name AND OLD.last_name <=> NEW.last_name AND OLD.dob <=> NEW.dob AND OLD.sex <=> NEW.sex AND OLD.gender_identity <=> NEW.gender_identity AND OLD.pronouns <=> NEW.pronouns AND OLD.race <=> NEW.race AND OLD.ethnicity <=> NEW.ethnicity AND OLD.preferred_language <=> NEW.preferred_language AND OLD.phone <=> NEW.phone AND OLD.created_at <=> NEW.created_at AND OLD.updated_at <=> NEW.updated_at AND OLD.deleted_at <=> NEW.deleted_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'patients', NEW.patient_id,
    LEFT(CONCAT_WS(',', IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.mrn <=> NEW.mrn, NULL, 'mrn'), IF(OLD.first_name <=> NEW.first_name, NULL, 'first_name'), IF(OLD.preferred_name <=> NEW.preferred_name, NULL, 'preferred_name'), IF(OLD.middle_name <=> NEW.middle_name, NULL, 'middle_name'), IF(OLD.last_name <=> NEW.last_name, NULL, 'last_name'), IF(OLD.dob <=> NEW.dob, NULL, 'dob'), IF(OLD.sex <=> NEW.sex, NULL, 'sex'), IF(OLD.gender_identity <=> NEW.gender_identity, NULL, 'gender_identity'), IF(OLD.pronouns <=> NEW.pronouns, NULL, 'pronouns'), IF(OLD.race <=> NEW.race, NULL, 'race'), IF(OLD.ethnicity <=> NEW.ethnicity, NULL, 'ethnicity'), IF(OLD.preferred_language <=> NEW.preferred_language, NULL, 'preferred_language'), IF(OLD.phone <=> NEW.phone, NULL, 'phone'), IF(OLD.created_at <=> NEW.created_at, NULL, 'created_at'), IF(OLD.updated_at <=> NEW.updated_at, NULL, 'updated_at'), IF(OLD.deleted_at <=> NEW.deleted_at, NULL, 'deleted_at')), 255),
    JSON_OBJECT('patient_id', OLD.patient_id, 'mrn', OLD.mrn, 'first_name', OLD.first_name, 'preferred_name', OLD.preferred_name, 'middle_name', OLD.middle_name, 'last_name', OLD.last_name, 'dob', OLD.dob, 'sex', OLD.sex, 'gender_identity', OLD.gender_identity, 'pronouns', OLD.pronouns, 'race', OLD.race, 'ethnicity', OLD.ethnicity, 'preferred_language', OLD.preferred_language, 'phone', OLD.phone, 'created_at', OLD.created_at, 'updated_at', OLD.updated_at, 'deleted_at', OLD.deleted_at),
    JSON_OBJECT('patient_id', NEW.patient_id, 'mrn', NEW.mrn, 'first_name', NEW.first_name, 'preferred_name', NEW.preferred_name, 'middle_name', NEW.middle_name, 'last_name', NEW.last_name, 'dob', NEW.dob, 'sex', NEW.sex, 'gender_identity', NEW.gender_identity, 'pronouns', NEW.pronouns, 'race', NEW.race, 'ethnicity', NEW.ethnicity, 'preferred_language', NEW.preferred_language, 'phone', NEW.phone, 'created_at', NEW.created_at, 'updated_at', NEW.updated_at, 'deleted_at', NEW.deleted_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_patients_delete AFTER DELETE ON patients FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'patients', OLD.patient_id, LEFT('patient_id,mrn,first_name,preferred_name,middle_name,last_name,dob,sex,gender_identity,pronouns,race,ethnicity,preferred_language,phone,created_at,updated_at,deleted_at', 255),
    JSON_OBJECT('patient_id', OLD.patient_id, 'mrn', OLD.mrn, 'first_name', OLD.first_name, 'preferred_name', OLD.preferred_name, 'middle_name', OLD.middle_name, 'last_name', OLD.last_name, 'dob', OLD.dob, 'sex', OLD.sex, 'gender_identity', OLD.gender_identity, 'pronouns', OLD.pronouns, 'race', OLD.race, 'ethnicity', OLD.ethnicity, 'preferred_language', OLD.preferred_language, 'phone', OLD.phone, 'created_at', OLD.created_at, 'updated_at', OLD.updated_at, 'deleted_at', OLD.deleted_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_patient_accounts_insert AFTER INSERT ON patient_accounts FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'patient_accounts', NEW.patient_account_id, LEFT('patient_account_id,patient_id,username,password_hash,account_status,email,created_at', 255), NULL,
    JSON_OBJECT('patient_account_id', NEW.patient_account_id, 'patient_id', NEW.patient_id, 'username', NEW.username, 'account_status', NEW.account_status, 'email', NEW.email, 'created_at', NEW.created_at), 'SUCCESS');;

CREATE TRIGGER audit_patient_accounts_update AFTER UPDATE ON patient_accounts FOR EACH ROW
IF NOT (OLD.patient_account_id <=> NEW.patient_account_id AND OLD.patient_id <=> NEW.patient_id AND OLD.username <=> NEW.username AND OLD.password_hash <=> NEW.password_hash AND OLD.account_status <=> NEW.account_status AND OLD.email <=> NEW.email AND OLD.created_at <=> NEW.created_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'patient_accounts', NEW.patient_account_id,
    LEFT(CONCAT_WS(',', IF(OLD.patient_account_id <=> NEW.patient_account_id, NULL, 'patient_account_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.username <=> NEW.username, NULL, 'username'), IF(OLD.password_hash <=> NEW.password_hash, NULL, 'password_hash'), IF(OLD.account_status <=> NEW.account_status, NULL, 'account_status'), IF(OLD.email <=> NEW.email, NULL, 'email'), IF(OLD.created_at <=> NEW.created_at, NULL, 'created_at')), 255),
    JSON_OBJECT('patient_account_id', OLD.patient_account_id, 'patient_id', OLD.patient_id, 'username', OLD.username, 'account_status', OLD.account_status, 'email', OLD.email, 'created_at', OLD.created_at),
    JSON_OBJECT('patient_account_id', NEW.patient_account_id, 'patient_id', NEW.patient_id, 'username', NEW.username, 'account_status', NEW.account_status, 'email', NEW.email, 'created_at', NEW.created_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_patient_accounts_delete AFTER DELETE ON patient_accounts FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'patient_accounts', OLD.patient_account_id, LEFT('patient_account_id,patient_id,username,password_hash,account_status,email,created_at', 255),
    JSON_OBJECT('patient_account_id', OLD.patient_account_id, 'patient_id', OLD.patient_id, 'username', OLD.username, 'account_status', OLD.account_status, 'email', OLD.email, 'created_at', OLD.created_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_patient_allergies_insert AFTER INSERT ON patient_allergies FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'patient_allergies', NEW.patient_allergy_id, LEFT('patient_allergy_id,patient_id,allergy_id,recorded_by_provider_id,reaction,severity,noted_date,status', 255), NULL,
    JSON_OBJECT('patient_allergy_id', NEW.patient_allergy_id, 'patient_id', NEW.patient_id, 'allergy_id', NEW.allergy_id, 'recorded_by_provider_id', NEW.recorded_by_provider_id, 'reaction', NEW.reaction, 'severity', NEW.severity, 'noted_date', NEW.noted_date, 'status', NEW.status), 'SUCCESS');;

CREATE TRIGGER audit_patient_allergies_update AFTER UPDATE ON patient_allergies FOR EACH ROW
IF NOT (OLD.patient_allergy_id <=> NEW.patient_allergy_id AND OLD.patient_id <=> NEW.patient_id AND OLD.allergy_id <=> NEW.allergy_id AND OLD.recorded_by_provider_id <=> NEW.recorded_by_provider_id AND OLD.reaction <=> NEW.reaction AND OLD.severity <=> NEW.severity AND OLD.noted_date <=> NEW.noted_date AND OLD.status <=> NEW.status) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'patient_allergies', NEW.patient_allergy_id,
    LEFT(CONCAT_WS(',', IF(OLD.patient_allergy_id <=> NEW.patient_allergy_id, NULL, 'patient_allergy_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.allergy_id <=> NEW.allergy_id, NULL, 'allergy_id'), IF(OLD.recorded_by_provider_id <=> NEW.recorded_by_provider_id, NULL, 'recorded_by_provider_id'), IF(OLD.reaction <=> NEW.reaction, NULL, 'reaction'), IF(OLD.severity <=> NEW.severity, NULL, 'severity'), IF(OLD.noted_date <=> NEW.noted_date, NULL, 'noted_date'), IF(OLD.status <=> NEW.status, NULL, 'status')), 255),
    JSON_OBJECT('patient_allergy_id', OLD.patient_allergy_id, 'patient_id', OLD.patient_id, 'allergy_id', OLD.allergy_id, 'recorded_by_provider_id', OLD.recorded_by_provider_id, 'reaction', OLD.reaction, 'severity', OLD.severity, 'noted_date', OLD.noted_date, 'status', OLD.status),
    JSON_OBJECT('patient_allergy_id', NEW.patient_allergy_id, 'patient_id', NEW.patient_id, 'allergy_id', NEW.allergy_id, 'recorded_by_provider_id', NEW.recorded_by_provider_id, 'reaction', NEW.reaction, 'severity', NEW.severity, 'noted_date', NEW.noted_date, 'status', NEW.status), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_patient_allergies_delete AFTER DELETE ON patient_allergies FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'patient_allergies', OLD.patient_allergy_id, LEFT('patient_allergy_id,patient_id,allergy_id,recorded_by_provider_id,reaction,severity,noted_date,status', 255),
    JSON_OBJECT('patient_allergy_id', OLD.patient_allergy_id, 'patient_id', OLD.patient_id, 'allergy_id', OLD.allergy_id, 'recorded_by_provider_id', OLD.recorded_by_provider_id, 'reaction', OLD.reaction, 'severity', OLD.severity, 'noted_date', OLD.noted_date, 'status', OLD.status), NULL, 'SUCCESS');;

CREATE TRIGGER audit_patient_insurance_insert AFTER INSERT ON patient_insurance FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'patient_insurance', NEW.patient_insurance_id, LEFT('patient_insurance_id,patient_id,insurance_id,policy_number,group_number,effective_date,expiration_date,is_primary,deleted_at', 255), NULL,
    JSON_OBJECT('patient_insurance_id', NEW.patient_insurance_id, 'patient_id', NEW.patient_id, 'insurance_id', NEW.insurance_id, 'policy_number', NEW.policy_number, 'group_number', NEW.group_number, 'effective_date', NEW.effective_date, 'expiration_date', NEW.expiration_date, 'is_primary', NEW.is_primary, 'deleted_at', NEW.deleted_at), 'SUCCESS');;

CREATE TRIGGER audit_patient_insurance_update AFTER UPDATE ON patient_insurance FOR EACH ROW
IF NOT (OLD.patient_insurance_id <=> NEW.patient_insurance_id AND OLD.patient_id <=> NEW.patient_id AND OLD.insurance_id <=> NEW.insurance_id AND OLD.policy_number <=> NEW.policy_number AND OLD.group_number <=> NEW.group_number AND OLD.effective_date <=> NEW.effective_date AND OLD.expiration_date <=> NEW.expiration_date AND OLD.is_primary <=> NEW.is_primary AND OLD.deleted_at <=> NEW.deleted_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'patient_insurance', NEW.patient_insurance_id,
    LEFT(CONCAT_WS(',', IF(OLD.patient_insurance_id <=> NEW.patient_insurance_id, NULL, 'patient_insurance_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.insurance_id <=> NEW.insurance_id, NULL, 'insurance_id'), IF(OLD.policy_number <=> NEW.policy_number, NULL, 'policy_number'), IF(OLD.group_number <=> NEW.group_number, NULL, 'group_number'), IF(OLD.effective_date <=> NEW.effective_date, NULL, 'effective_date'), IF(OLD.expiration_date <=> NEW.expiration_date, NULL, 'expiration_date'), IF(OLD.is_primary <=> NEW.is_primary, NULL, 'is_primary'), IF(OLD.deleted_at <=> NEW.deleted_at, NULL, 'deleted_at')), 255),
    JSON_OBJECT('patient_insurance_id', OLD.patient_insurance_id, 'patient_id', OLD.patient_id, 'insurance_id', OLD.insurance_id, 'policy_number', OLD.policy_number, 'group_number', OLD.group_number, 'effective_date', OLD.effective_date, 'expiration_date', OLD.expiration_date, 'is_primary', OLD.is_primary, 'deleted_at', OLD.deleted_at),
    JSON_OBJECT('patient_insurance_id', NEW.patient_insurance_id, 'patient_id', NEW.patient_id, 'insurance_id', NEW.insurance_id, 'policy_number', NEW.policy_number, 'group_number', NEW.group_number, 'effective_date', NEW.effective_date, 'expiration_date', NEW.expiration_date, 'is_primary', NEW.is_primary, 'deleted_at', NEW.deleted_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_patient_insurance_delete AFTER DELETE ON patient_insurance FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'patient_insurance', OLD.patient_insurance_id, LEFT('patient_insurance_id,patient_id,insurance_id,policy_number,group_number,effective_date,expiration_date,is_primary,deleted_at', 255),
    JSON_OBJECT('patient_insurance_id', OLD.patient_insurance_id, 'patient_id', OLD.patient_id, 'insurance_id', OLD.insurance_id, 'policy_number', OLD.policy_number, 'group_number', OLD.group_number, 'effective_date', OLD.effective_date, 'expiration_date', OLD.expiration_date, 'is_primary', OLD.is_primary, 'deleted_at', OLD.deleted_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_appointments_insert AFTER INSERT ON appointments FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'appointments', NEW.appointment_id, LEFT('appointment_id,patient_id,provider_id,department_id,cancelled_by_user_id,appt_datetime,duration_minutes,status,cancel_reason,cancelled_at', 255), NULL,
    JSON_OBJECT('appointment_id', NEW.appointment_id, 'patient_id', NEW.patient_id, 'provider_id', NEW.provider_id, 'department_id', NEW.department_id, 'cancelled_by_user_id', NEW.cancelled_by_user_id, 'appt_datetime', NEW.appt_datetime, 'duration_minutes', NEW.duration_minutes, 'status', NEW.status, 'cancel_reason', NEW.cancel_reason, 'cancelled_at', NEW.cancelled_at), 'SUCCESS');;

CREATE TRIGGER audit_appointments_update AFTER UPDATE ON appointments FOR EACH ROW
IF NOT (OLD.appointment_id <=> NEW.appointment_id AND OLD.patient_id <=> NEW.patient_id AND OLD.provider_id <=> NEW.provider_id AND OLD.department_id <=> NEW.department_id AND OLD.cancelled_by_user_id <=> NEW.cancelled_by_user_id AND OLD.appt_datetime <=> NEW.appt_datetime AND OLD.duration_minutes <=> NEW.duration_minutes AND OLD.status <=> NEW.status AND OLD.cancel_reason <=> NEW.cancel_reason AND OLD.cancelled_at <=> NEW.cancelled_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'appointments', NEW.appointment_id,
    LEFT(CONCAT_WS(',', IF(OLD.appointment_id <=> NEW.appointment_id, NULL, 'appointment_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.provider_id <=> NEW.provider_id, NULL, 'provider_id'), IF(OLD.department_id <=> NEW.department_id, NULL, 'department_id'), IF(OLD.cancelled_by_user_id <=> NEW.cancelled_by_user_id, NULL, 'cancelled_by_user_id'), IF(OLD.appt_datetime <=> NEW.appt_datetime, NULL, 'appt_datetime'), IF(OLD.duration_minutes <=> NEW.duration_minutes, NULL, 'duration_minutes'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.cancel_reason <=> NEW.cancel_reason, NULL, 'cancel_reason'), IF(OLD.cancelled_at <=> NEW.cancelled_at, NULL, 'cancelled_at')), 255),
    JSON_OBJECT('appointment_id', OLD.appointment_id, 'patient_id', OLD.patient_id, 'provider_id', OLD.provider_id, 'department_id', OLD.department_id, 'cancelled_by_user_id', OLD.cancelled_by_user_id, 'appt_datetime', OLD.appt_datetime, 'duration_minutes', OLD.duration_minutes, 'status', OLD.status, 'cancel_reason', OLD.cancel_reason, 'cancelled_at', OLD.cancelled_at),
    JSON_OBJECT('appointment_id', NEW.appointment_id, 'patient_id', NEW.patient_id, 'provider_id', NEW.provider_id, 'department_id', NEW.department_id, 'cancelled_by_user_id', NEW.cancelled_by_user_id, 'appt_datetime', NEW.appt_datetime, 'duration_minutes', NEW.duration_minutes, 'status', NEW.status, 'cancel_reason', NEW.cancel_reason, 'cancelled_at', NEW.cancelled_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_appointments_delete AFTER DELETE ON appointments FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'appointments', OLD.appointment_id, LEFT('appointment_id,patient_id,provider_id,department_id,cancelled_by_user_id,appt_datetime,duration_minutes,status,cancel_reason,cancelled_at', 255),
    JSON_OBJECT('appointment_id', OLD.appointment_id, 'patient_id', OLD.patient_id, 'provider_id', OLD.provider_id, 'department_id', OLD.department_id, 'cancelled_by_user_id', OLD.cancelled_by_user_id, 'appt_datetime', OLD.appt_datetime, 'duration_minutes', OLD.duration_minutes, 'status', OLD.status, 'cancel_reason', OLD.cancel_reason, 'cancelled_at', OLD.cancelled_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_encounters_insert AFTER INSERT ON encounters FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'encounters', NEW.encounter_id, LEFT('encounter_id,patient_id,department_id,attending_provider_id,room_id,checkin_id,encounter_type,admit_datetime,discharge_datetime,discharge_disposition,status,deleted_at', 255), NULL,
    JSON_OBJECT('encounter_id', NEW.encounter_id, 'patient_id', NEW.patient_id, 'department_id', NEW.department_id, 'attending_provider_id', NEW.attending_provider_id, 'room_id', NEW.room_id, 'checkin_id', NEW.checkin_id, 'encounter_type', NEW.encounter_type, 'admit_datetime', NEW.admit_datetime, 'discharge_datetime', NEW.discharge_datetime, 'discharge_disposition', NEW.discharge_disposition, 'status', NEW.status, 'deleted_at', NEW.deleted_at), 'SUCCESS');;

CREATE TRIGGER audit_encounters_update AFTER UPDATE ON encounters FOR EACH ROW
IF NOT (OLD.encounter_id <=> NEW.encounter_id AND OLD.patient_id <=> NEW.patient_id AND OLD.department_id <=> NEW.department_id AND OLD.attending_provider_id <=> NEW.attending_provider_id AND OLD.room_id <=> NEW.room_id AND OLD.checkin_id <=> NEW.checkin_id AND OLD.encounter_type <=> NEW.encounter_type AND OLD.admit_datetime <=> NEW.admit_datetime AND OLD.discharge_datetime <=> NEW.discharge_datetime AND OLD.discharge_disposition <=> NEW.discharge_disposition AND OLD.status <=> NEW.status AND OLD.deleted_at <=> NEW.deleted_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'encounters', NEW.encounter_id,
    LEFT(CONCAT_WS(',', IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.department_id <=> NEW.department_id, NULL, 'department_id'), IF(OLD.attending_provider_id <=> NEW.attending_provider_id, NULL, 'attending_provider_id'), IF(OLD.room_id <=> NEW.room_id, NULL, 'room_id'), IF(OLD.checkin_id <=> NEW.checkin_id, NULL, 'checkin_id'), IF(OLD.encounter_type <=> NEW.encounter_type, NULL, 'encounter_type'), IF(OLD.admit_datetime <=> NEW.admit_datetime, NULL, 'admit_datetime'), IF(OLD.discharge_datetime <=> NEW.discharge_datetime, NULL, 'discharge_datetime'), IF(OLD.discharge_disposition <=> NEW.discharge_disposition, NULL, 'discharge_disposition'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.deleted_at <=> NEW.deleted_at, NULL, 'deleted_at')), 255),
    JSON_OBJECT('encounter_id', OLD.encounter_id, 'patient_id', OLD.patient_id, 'department_id', OLD.department_id, 'attending_provider_id', OLD.attending_provider_id, 'room_id', OLD.room_id, 'checkin_id', OLD.checkin_id, 'encounter_type', OLD.encounter_type, 'admit_datetime', OLD.admit_datetime, 'discharge_datetime', OLD.discharge_datetime, 'discharge_disposition', OLD.discharge_disposition, 'status', OLD.status, 'deleted_at', OLD.deleted_at),
    JSON_OBJECT('encounter_id', NEW.encounter_id, 'patient_id', NEW.patient_id, 'department_id', NEW.department_id, 'attending_provider_id', NEW.attending_provider_id, 'room_id', NEW.room_id, 'checkin_id', NEW.checkin_id, 'encounter_type', NEW.encounter_type, 'admit_datetime', NEW.admit_datetime, 'discharge_datetime', NEW.discharge_datetime, 'discharge_disposition', NEW.discharge_disposition, 'status', NEW.status, 'deleted_at', NEW.deleted_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_encounters_delete AFTER DELETE ON encounters FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'encounters', OLD.encounter_id, LEFT('encounter_id,patient_id,department_id,attending_provider_id,room_id,checkin_id,encounter_type,admit_datetime,discharge_datetime,discharge_disposition,status,deleted_at', 255),
    JSON_OBJECT('encounter_id', OLD.encounter_id, 'patient_id', OLD.patient_id, 'department_id', OLD.department_id, 'attending_provider_id', OLD.attending_provider_id, 'room_id', OLD.room_id, 'checkin_id', OLD.checkin_id, 'encounter_type', OLD.encounter_type, 'admit_datetime', OLD.admit_datetime, 'discharge_datetime', OLD.discharge_datetime, 'discharge_disposition', OLD.discharge_disposition, 'status', OLD.status, 'deleted_at', OLD.deleted_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_diagnoses_insert AFTER INSERT ON diagnoses FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'diagnoses', NEW.diagnosis_id, LEFT('diagnosis_id,encounter_id,icd10_code,description,diagnosis_type,diagnosed_by_provider_id,diagnosed_datetime', 255), NULL,
    JSON_OBJECT('diagnosis_id', NEW.diagnosis_id, 'encounter_id', NEW.encounter_id, 'icd10_code', NEW.icd10_code, 'description', NEW.description, 'diagnosis_type', NEW.diagnosis_type, 'diagnosed_by_provider_id', NEW.diagnosed_by_provider_id, 'diagnosed_datetime', NEW.diagnosed_datetime), 'SUCCESS');;

CREATE TRIGGER audit_diagnoses_update AFTER UPDATE ON diagnoses FOR EACH ROW
IF NOT (OLD.diagnosis_id <=> NEW.diagnosis_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.icd10_code <=> NEW.icd10_code AND OLD.description <=> NEW.description AND OLD.diagnosis_type <=> NEW.diagnosis_type AND OLD.diagnosed_by_provider_id <=> NEW.diagnosed_by_provider_id AND OLD.diagnosed_datetime <=> NEW.diagnosed_datetime) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'diagnoses', NEW.diagnosis_id,
    LEFT(CONCAT_WS(',', IF(OLD.diagnosis_id <=> NEW.diagnosis_id, NULL, 'diagnosis_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.icd10_code <=> NEW.icd10_code, NULL, 'icd10_code'), IF(OLD.description <=> NEW.description, NULL, 'description'), IF(OLD.diagnosis_type <=> NEW.diagnosis_type, NULL, 'diagnosis_type'), IF(OLD.diagnosed_by_provider_id <=> NEW.diagnosed_by_provider_id, NULL, 'diagnosed_by_provider_id'), IF(OLD.diagnosed_datetime <=> NEW.diagnosed_datetime, NULL, 'diagnosed_datetime')), 255),
    JSON_OBJECT('diagnosis_id', OLD.diagnosis_id, 'encounter_id', OLD.encounter_id, 'icd10_code', OLD.icd10_code, 'description', OLD.description, 'diagnosis_type', OLD.diagnosis_type, 'diagnosed_by_provider_id', OLD.diagnosed_by_provider_id, 'diagnosed_datetime', OLD.diagnosed_datetime),
    JSON_OBJECT('diagnosis_id', NEW.diagnosis_id, 'encounter_id', NEW.encounter_id, 'icd10_code', NEW.icd10_code, 'description', NEW.description, 'diagnosis_type', NEW.diagnosis_type, 'diagnosed_by_provider_id', NEW.diagnosed_by_provider_id, 'diagnosed_datetime', NEW.diagnosed_datetime), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_diagnoses_delete AFTER DELETE ON diagnoses FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'diagnoses', OLD.diagnosis_id, LEFT('diagnosis_id,encounter_id,icd10_code,description,diagnosis_type,diagnosed_by_provider_id,diagnosed_datetime', 255),
    JSON_OBJECT('diagnosis_id', OLD.diagnosis_id, 'encounter_id', OLD.encounter_id, 'icd10_code', OLD.icd10_code, 'description', OLD.description, 'diagnosis_type', OLD.diagnosis_type, 'diagnosed_by_provider_id', OLD.diagnosed_by_provider_id, 'diagnosed_datetime', OLD.diagnosed_datetime), NULL, 'SUCCESS');;

CREATE TRIGGER audit_procedures_insert AFTER INSERT ON procedures FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'procedures', NEW.procedure_id, LEFT('procedure_id,encounter_id,performed_by_provider_id,cpt_code,description,procedure_datetime', 255), NULL,
    JSON_OBJECT('procedure_id', NEW.procedure_id, 'encounter_id', NEW.encounter_id, 'performed_by_provider_id', NEW.performed_by_provider_id, 'cpt_code', NEW.cpt_code, 'description', NEW.description, 'procedure_datetime', NEW.procedure_datetime), 'SUCCESS');;

CREATE TRIGGER audit_procedures_update AFTER UPDATE ON procedures FOR EACH ROW
IF NOT (OLD.procedure_id <=> NEW.procedure_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.performed_by_provider_id <=> NEW.performed_by_provider_id AND OLD.cpt_code <=> NEW.cpt_code AND OLD.description <=> NEW.description AND OLD.procedure_datetime <=> NEW.procedure_datetime) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'procedures', NEW.procedure_id,
    LEFT(CONCAT_WS(',', IF(OLD.procedure_id <=> NEW.procedure_id, NULL, 'procedure_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.performed_by_provider_id <=> NEW.performed_by_provider_id, NULL, 'performed_by_provider_id'), IF(OLD.cpt_code <=> NEW.cpt_code, NULL, 'cpt_code'), IF(OLD.description <=> NEW.description, NULL, 'description'), IF(OLD.procedure_datetime <=> NEW.procedure_datetime, NULL, 'procedure_datetime')), 255),
    JSON_OBJECT('procedure_id', OLD.procedure_id, 'encounter_id', OLD.encounter_id, 'performed_by_provider_id', OLD.performed_by_provider_id, 'cpt_code', OLD.cpt_code, 'description', OLD.description, 'procedure_datetime', OLD.procedure_datetime),
    JSON_OBJECT('procedure_id', NEW.procedure_id, 'encounter_id', NEW.encounter_id, 'performed_by_provider_id', NEW.performed_by_provider_id, 'cpt_code', NEW.cpt_code, 'description', NEW.description, 'procedure_datetime', NEW.procedure_datetime), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_procedures_delete AFTER DELETE ON procedures FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'procedures', OLD.procedure_id, LEFT('procedure_id,encounter_id,performed_by_provider_id,cpt_code,description,procedure_datetime', 255),
    JSON_OBJECT('procedure_id', OLD.procedure_id, 'encounter_id', OLD.encounter_id, 'performed_by_provider_id', OLD.performed_by_provider_id, 'cpt_code', OLD.cpt_code, 'description', OLD.description, 'procedure_datetime', OLD.procedure_datetime), NULL, 'SUCCESS');;

CREATE TRIGGER audit_clinical_notes_insert AFTER INSERT ON clinical_notes FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'clinical_notes', NEW.note_id, LEFT('note_id,provider_id,encounter_id,note_type_id,note_title,note_text,note_status,created_at,signed_at', 255), NULL,
    JSON_OBJECT('note_id', NEW.note_id, 'provider_id', NEW.provider_id, 'encounter_id', NEW.encounter_id, 'note_type_id', NEW.note_type_id, 'note_title', NEW.note_title, 'note_text', NEW.note_text, 'note_status', NEW.note_status, 'created_at', NEW.created_at, 'signed_at', NEW.signed_at), 'SUCCESS');;

CREATE TRIGGER audit_clinical_notes_update AFTER UPDATE ON clinical_notes FOR EACH ROW
IF NOT (OLD.note_id <=> NEW.note_id AND OLD.provider_id <=> NEW.provider_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.note_type_id <=> NEW.note_type_id AND OLD.note_title <=> NEW.note_title AND OLD.note_text <=> NEW.note_text AND OLD.note_status <=> NEW.note_status AND OLD.created_at <=> NEW.created_at AND OLD.signed_at <=> NEW.signed_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'clinical_notes', NEW.note_id,
    LEFT(CONCAT_WS(',', IF(OLD.note_id <=> NEW.note_id, NULL, 'note_id'), IF(OLD.provider_id <=> NEW.provider_id, NULL, 'provider_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.note_type_id <=> NEW.note_type_id, NULL, 'note_type_id'), IF(OLD.note_title <=> NEW.note_title, NULL, 'note_title'), IF(OLD.note_text <=> NEW.note_text, NULL, 'note_text'), IF(OLD.note_status <=> NEW.note_status, NULL, 'note_status'), IF(OLD.created_at <=> NEW.created_at, NULL, 'created_at'), IF(OLD.signed_at <=> NEW.signed_at, NULL, 'signed_at')), 255),
    JSON_OBJECT('note_id', OLD.note_id, 'provider_id', OLD.provider_id, 'encounter_id', OLD.encounter_id, 'note_type_id', OLD.note_type_id, 'note_title', OLD.note_title, 'note_text', OLD.note_text, 'note_status', OLD.note_status, 'created_at', OLD.created_at, 'signed_at', OLD.signed_at),
    JSON_OBJECT('note_id', NEW.note_id, 'provider_id', NEW.provider_id, 'encounter_id', NEW.encounter_id, 'note_type_id', NEW.note_type_id, 'note_title', NEW.note_title, 'note_text', NEW.note_text, 'note_status', NEW.note_status, 'created_at', NEW.created_at, 'signed_at', NEW.signed_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_clinical_notes_delete AFTER DELETE ON clinical_notes FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'clinical_notes', OLD.note_id, LEFT('note_id,provider_id,encounter_id,note_type_id,note_title,note_text,note_status,created_at,signed_at', 255),
    JSON_OBJECT('note_id', OLD.note_id, 'provider_id', OLD.provider_id, 'encounter_id', OLD.encounter_id, 'note_type_id', OLD.note_type_id, 'note_title', OLD.note_title, 'note_text', OLD.note_text, 'note_status', OLD.note_status, 'created_at', OLD.created_at, 'signed_at', OLD.signed_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_prescriptions_insert AFTER INSERT ON prescriptions FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'prescriptions', NEW.prescription_id, LEFT('prescription_id,encounter_id,patient_id,provider_id,medication_id,dose,route,frequency,quantity,refills,prescribed_date,start_date,end_date,instructions,status', 255), NULL,
    JSON_OBJECT('prescription_id', NEW.prescription_id, 'encounter_id', NEW.encounter_id, 'patient_id', NEW.patient_id, 'provider_id', NEW.provider_id, 'medication_id', NEW.medication_id, 'dose', NEW.dose, 'route', NEW.route, 'frequency', NEW.frequency, 'quantity', NEW.quantity, 'refills', NEW.refills, 'prescribed_date', NEW.prescribed_date, 'start_date', NEW.start_date, 'end_date', NEW.end_date, 'instructions', NEW.instructions, 'status', NEW.status), 'SUCCESS');;

CREATE TRIGGER audit_prescriptions_update AFTER UPDATE ON prescriptions FOR EACH ROW
IF NOT (OLD.prescription_id <=> NEW.prescription_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.patient_id <=> NEW.patient_id AND OLD.provider_id <=> NEW.provider_id AND OLD.medication_id <=> NEW.medication_id AND OLD.dose <=> NEW.dose AND OLD.route <=> NEW.route AND OLD.frequency <=> NEW.frequency AND OLD.quantity <=> NEW.quantity AND OLD.refills <=> NEW.refills AND OLD.prescribed_date <=> NEW.prescribed_date AND OLD.start_date <=> NEW.start_date AND OLD.end_date <=> NEW.end_date AND OLD.instructions <=> NEW.instructions AND OLD.status <=> NEW.status) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'prescriptions', NEW.prescription_id,
    LEFT(CONCAT_WS(',', IF(OLD.prescription_id <=> NEW.prescription_id, NULL, 'prescription_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.provider_id <=> NEW.provider_id, NULL, 'provider_id'), IF(OLD.medication_id <=> NEW.medication_id, NULL, 'medication_id'), IF(OLD.dose <=> NEW.dose, NULL, 'dose'), IF(OLD.route <=> NEW.route, NULL, 'route'), IF(OLD.frequency <=> NEW.frequency, NULL, 'frequency'), IF(OLD.quantity <=> NEW.quantity, NULL, 'quantity'), IF(OLD.refills <=> NEW.refills, NULL, 'refills'), IF(OLD.prescribed_date <=> NEW.prescribed_date, NULL, 'prescribed_date'), IF(OLD.start_date <=> NEW.start_date, NULL, 'start_date'), IF(OLD.end_date <=> NEW.end_date, NULL, 'end_date'), IF(OLD.instructions <=> NEW.instructions, NULL, 'instructions'), IF(OLD.status <=> NEW.status, NULL, 'status')), 255),
    JSON_OBJECT('prescription_id', OLD.prescription_id, 'encounter_id', OLD.encounter_id, 'patient_id', OLD.patient_id, 'provider_id', OLD.provider_id, 'medication_id', OLD.medication_id, 'dose', OLD.dose, 'route', OLD.route, 'frequency', OLD.frequency, 'quantity', OLD.quantity, 'refills', OLD.refills, 'prescribed_date', OLD.prescribed_date, 'start_date', OLD.start_date, 'end_date', OLD.end_date, 'instructions', OLD.instructions, 'status', OLD.status),
    JSON_OBJECT('prescription_id', NEW.prescription_id, 'encounter_id', NEW.encounter_id, 'patient_id', NEW.patient_id, 'provider_id', NEW.provider_id, 'medication_id', NEW.medication_id, 'dose', NEW.dose, 'route', NEW.route, 'frequency', NEW.frequency, 'quantity', NEW.quantity, 'refills', NEW.refills, 'prescribed_date', NEW.prescribed_date, 'start_date', NEW.start_date, 'end_date', NEW.end_date, 'instructions', NEW.instructions, 'status', NEW.status), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_prescriptions_delete AFTER DELETE ON prescriptions FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'prescriptions', OLD.prescription_id, LEFT('prescription_id,encounter_id,patient_id,provider_id,medication_id,dose,route,frequency,quantity,refills,prescribed_date,start_date,end_date,instructions,status', 255),
    JSON_OBJECT('prescription_id', OLD.prescription_id, 'encounter_id', OLD.encounter_id, 'patient_id', OLD.patient_id, 'provider_id', OLD.provider_id, 'medication_id', OLD.medication_id, 'dose', OLD.dose, 'route', OLD.route, 'frequency', OLD.frequency, 'quantity', OLD.quantity, 'refills', OLD.refills, 'prescribed_date', OLD.prescribed_date, 'start_date', OLD.start_date, 'end_date', OLD.end_date, 'instructions', OLD.instructions, 'status', OLD.status), NULL, 'SUCCESS');;

CREATE TRIGGER audit_medication_orders_insert AFTER INSERT ON medication_orders FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'medication_orders', NEW.med_order_id, LEFT('med_order_id,encounter_id,ordered_by_provider_id,medication_id,dose,route,frequency,start_datetime,end_datetime,status', 255), NULL,
    JSON_OBJECT('med_order_id', NEW.med_order_id, 'encounter_id', NEW.encounter_id, 'ordered_by_provider_id', NEW.ordered_by_provider_id, 'medication_id', NEW.medication_id, 'dose', NEW.dose, 'route', NEW.route, 'frequency', NEW.frequency, 'start_datetime', NEW.start_datetime, 'end_datetime', NEW.end_datetime, 'status', NEW.status), 'SUCCESS');;

CREATE TRIGGER audit_medication_orders_update AFTER UPDATE ON medication_orders FOR EACH ROW
IF NOT (OLD.med_order_id <=> NEW.med_order_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.ordered_by_provider_id <=> NEW.ordered_by_provider_id AND OLD.medication_id <=> NEW.medication_id AND OLD.dose <=> NEW.dose AND OLD.route <=> NEW.route AND OLD.frequency <=> NEW.frequency AND OLD.start_datetime <=> NEW.start_datetime AND OLD.end_datetime <=> NEW.end_datetime AND OLD.status <=> NEW.status) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'medication_orders', NEW.med_order_id,
    LEFT(CONCAT_WS(',', IF(OLD.med_order_id <=> NEW.med_order_id, NULL, 'med_order_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.ordered_by_provider_id <=> NEW.ordered_by_provider_id, NULL, 'ordered_by_provider_id'), IF(OLD.medication_id <=> NEW.medication_id, NULL, 'medication_id'), IF(OLD.dose <=> NEW.dose, NULL, 'dose'), IF(OLD.route <=> NEW.route, NULL, 'route'), IF(OLD.frequency <=> NEW.frequency, NULL, 'frequency'), IF(OLD.start_datetime <=> NEW.start_datetime, NULL, 'start_datetime'), IF(OLD.end_datetime <=> NEW.end_datetime, NULL, 'end_datetime'), IF(OLD.status <=> NEW.status, NULL, 'status')), 255),
    JSON_OBJECT('med_order_id', OLD.med_order_id, 'encounter_id', OLD.encounter_id, 'ordered_by_provider_id', OLD.ordered_by_provider_id, 'medication_id', OLD.medication_id, 'dose', OLD.dose, 'route', OLD.route, 'frequency', OLD.frequency, 'start_datetime', OLD.start_datetime, 'end_datetime', OLD.end_datetime, 'status', OLD.status),
    JSON_OBJECT('med_order_id', NEW.med_order_id, 'encounter_id', NEW.encounter_id, 'ordered_by_provider_id', NEW.ordered_by_provider_id, 'medication_id', NEW.medication_id, 'dose', NEW.dose, 'route', NEW.route, 'frequency', NEW.frequency, 'start_datetime', NEW.start_datetime, 'end_datetime', NEW.end_datetime, 'status', NEW.status), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_medication_orders_delete AFTER DELETE ON medication_orders FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'medication_orders', OLD.med_order_id, LEFT('med_order_id,encounter_id,ordered_by_provider_id,medication_id,dose,route,frequency,start_datetime,end_datetime,status', 255),
    JSON_OBJECT('med_order_id', OLD.med_order_id, 'encounter_id', OLD.encounter_id, 'ordered_by_provider_id', OLD.ordered_by_provider_id, 'medication_id', OLD.medication_id, 'dose', OLD.dose, 'route', OLD.route, 'frequency', OLD.frequency, 'start_datetime', OLD.start_datetime, 'end_datetime', OLD.end_datetime, 'status', OLD.status), NULL, 'SUCCESS');;

CREATE TRIGGER audit_lab_orders_insert AFTER INSERT ON lab_orders FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'lab_orders', NEW.lab_order_id, LEFT('lab_order_id,encounter_id,ordered_by_provider_id,order_datetime,status,created_at,updated_at', 255), NULL,
    JSON_OBJECT('lab_order_id', NEW.lab_order_id, 'encounter_id', NEW.encounter_id, 'ordered_by_provider_id', NEW.ordered_by_provider_id, 'order_datetime', NEW.order_datetime, 'status', NEW.status, 'created_at', NEW.created_at, 'updated_at', NEW.updated_at), 'SUCCESS');;

CREATE TRIGGER audit_lab_orders_update AFTER UPDATE ON lab_orders FOR EACH ROW
IF NOT (OLD.lab_order_id <=> NEW.lab_order_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.ordered_by_provider_id <=> NEW.ordered_by_provider_id AND OLD.order_datetime <=> NEW.order_datetime AND OLD.status <=> NEW.status AND OLD.created_at <=> NEW.created_at AND OLD.updated_at <=> NEW.updated_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'lab_orders', NEW.lab_order_id,
    LEFT(CONCAT_WS(',', IF(OLD.lab_order_id <=> NEW.lab_order_id, NULL, 'lab_order_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.ordered_by_provider_id <=> NEW.ordered_by_provider_id, NULL, 'ordered_by_provider_id'), IF(OLD.order_datetime <=> NEW.order_datetime, NULL, 'order_datetime'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.created_at <=> NEW.created_at, NULL, 'created_at'), IF(OLD.updated_at <=> NEW.updated_at, NULL, 'updated_at')), 255),
    JSON_OBJECT('lab_order_id', OLD.lab_order_id, 'encounter_id', OLD.encounter_id, 'ordered_by_provider_id', OLD.ordered_by_provider_id, 'order_datetime', OLD.order_datetime, 'status', OLD.status, 'created_at', OLD.created_at, 'updated_at', OLD.updated_at),
    JSON_OBJECT('lab_order_id', NEW.lab_order_id, 'encounter_id', NEW.encounter_id, 'ordered_by_provider_id', NEW.ordered_by_provider_id, 'order_datetime', NEW.order_datetime, 'status', NEW.status, 'created_at', NEW.created_at, 'updated_at', NEW.updated_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_lab_orders_delete AFTER DELETE ON lab_orders FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'lab_orders', OLD.lab_order_id, LEFT('lab_order_id,encounter_id,ordered_by_provider_id,order_datetime,status,created_at,updated_at', 255),
    JSON_OBJECT('lab_order_id', OLD.lab_order_id, 'encounter_id', OLD.encounter_id, 'ordered_by_provider_id', OLD.ordered_by_provider_id, 'order_datetime', OLD.order_datetime, 'status', OLD.status, 'created_at', OLD.created_at, 'updated_at', OLD.updated_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_lab_results_insert AFTER INSERT ON lab_results FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'lab_results', NEW.lab_result_id, LEFT('lab_result_id,lab_order_id,lab_test_id,result_value,result_datetime,flag', 255), NULL,
    JSON_OBJECT('lab_result_id', NEW.lab_result_id, 'lab_order_id', NEW.lab_order_id, 'lab_test_id', NEW.lab_test_id, 'result_value', NEW.result_value, 'result_datetime', NEW.result_datetime, 'flag', NEW.flag), 'SUCCESS');;

CREATE TRIGGER audit_lab_results_update AFTER UPDATE ON lab_results FOR EACH ROW
IF NOT (OLD.lab_result_id <=> NEW.lab_result_id AND OLD.lab_order_id <=> NEW.lab_order_id AND OLD.lab_test_id <=> NEW.lab_test_id AND OLD.result_value <=> NEW.result_value AND OLD.result_datetime <=> NEW.result_datetime AND OLD.flag <=> NEW.flag) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'lab_results', NEW.lab_result_id,
    LEFT(CONCAT_WS(',', IF(OLD.lab_result_id <=> NEW.lab_result_id, NULL, 'lab_result_id'), IF(OLD.lab_order_id <=> NEW.lab_order_id, NULL, 'lab_order_id'), IF(OLD.lab_test_id <=> NEW.lab_test_id, NULL, 'lab_test_id'), IF(OLD.result_value <=> NEW.result_value, NULL, 'result_value'), IF(OLD.result_datetime <=> NEW.result_datetime, NULL, 'result_datetime'), IF(OLD.flag <=> NEW.flag, NULL, 'flag')), 255),
    JSON_OBJECT('lab_result_id', OLD.lab_result_id, 'lab_order_id', OLD.lab_order_id, 'lab_test_id', OLD.lab_test_id, 'result_value', OLD.result_value, 'result_datetime', OLD.result_datetime, 'flag', OLD.flag),
    JSON_OBJECT('lab_result_id', NEW.lab_result_id, 'lab_order_id', NEW.lab_order_id, 'lab_test_id', NEW.lab_test_id, 'result_value', NEW.result_value, 'result_datetime', NEW.result_datetime, 'flag', NEW.flag), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_lab_results_delete AFTER DELETE ON lab_results FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'lab_results', OLD.lab_result_id, LEFT('lab_result_id,lab_order_id,lab_test_id,result_value,result_datetime,flag', 255),
    JSON_OBJECT('lab_result_id', OLD.lab_result_id, 'lab_order_id', OLD.lab_order_id, 'lab_test_id', OLD.lab_test_id, 'result_value', OLD.result_value, 'result_datetime', OLD.result_datetime, 'flag', OLD.flag), NULL, 'SUCCESS');;

CREATE TRIGGER audit_charges_insert AFTER INSERT ON charges FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'charges', NEW.charge_id, LEFT('charge_id,encounter_id,charge_type,code,description,amount,charge_datetime,procedure_id,lab_order_id,med_order_id,source_room_id', 255), NULL,
    JSON_OBJECT('charge_id', NEW.charge_id, 'encounter_id', NEW.encounter_id, 'charge_type', NEW.charge_type, 'code', NEW.code, 'description', NEW.description, 'amount', NEW.amount, 'charge_datetime', NEW.charge_datetime, 'procedure_id', NEW.procedure_id, 'lab_order_id', NEW.lab_order_id, 'med_order_id', NEW.med_order_id, 'source_room_id', NEW.source_room_id), 'SUCCESS');;

CREATE TRIGGER audit_charges_update AFTER UPDATE ON charges FOR EACH ROW
IF NOT (OLD.charge_id <=> NEW.charge_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.charge_type <=> NEW.charge_type AND OLD.code <=> NEW.code AND OLD.description <=> NEW.description AND OLD.amount <=> NEW.amount AND OLD.charge_datetime <=> NEW.charge_datetime AND OLD.procedure_id <=> NEW.procedure_id AND OLD.lab_order_id <=> NEW.lab_order_id AND OLD.med_order_id <=> NEW.med_order_id AND OLD.source_room_id <=> NEW.source_room_id) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'charges', NEW.charge_id,
    LEFT(CONCAT_WS(',', IF(OLD.charge_id <=> NEW.charge_id, NULL, 'charge_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.charge_type <=> NEW.charge_type, NULL, 'charge_type'), IF(OLD.code <=> NEW.code, NULL, 'code'), IF(OLD.description <=> NEW.description, NULL, 'description'), IF(OLD.amount <=> NEW.amount, NULL, 'amount'), IF(OLD.charge_datetime <=> NEW.charge_datetime, NULL, 'charge_datetime'), IF(OLD.procedure_id <=> NEW.procedure_id, NULL, 'procedure_id'), IF(OLD.lab_order_id <=> NEW.lab_order_id, NULL, 'lab_order_id'), IF(OLD.med_order_id <=> NEW.med_order_id, NULL, 'med_order_id'), IF(OLD.source_room_id <=> NEW.source_room_id, NULL, 'source_room_id')), 255),
    JSON_OBJECT('charge_id', OLD.charge_id, 'encounter_id', OLD.encounter_id, 'charge_type', OLD.charge_type, 'code', OLD.code, 'description', OLD.description, 'amount', OLD.amount, 'charge_datetime', OLD.charge_datetime, 'procedure_id', OLD.procedure_id, 'lab_order_id', OLD.lab_order_id, 'med_order_id', OLD.med_order_id, 'source_room_id', OLD.source_room_id),
    JSON_OBJECT('charge_id', NEW.charge_id, 'encounter_id', NEW.encounter_id, 'charge_type', NEW.charge_type, 'code', NEW.code, 'description', NEW.description, 'amount', NEW.amount, 'charge_datetime', NEW.charge_datetime, 'procedure_id', NEW.procedure_id, 'lab_order_id', NEW.lab_order_id, 'med_order_id', NEW.med_order_id, 'source_room_id', NEW.source_room_id), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_charges_delete AFTER DELETE ON charges FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'charges', OLD.charge_id, LEFT('charge_id,encounter_id,charge_type,code,description,amount,charge_datetime,procedure_id,lab_order_id,med_order_id,source_room_id', 255),
    JSON_OBJECT('charge_id', OLD.charge_id, 'encounter_id', OLD.encounter_id, 'charge_type', OLD.charge_type, 'code', OLD.code, 'description', OLD.description, 'amount', OLD.amount, 'charge_datetime', OLD.charge_datetime, 'procedure_id', OLD.procedure_id, 'lab_order_id', OLD.lab_order_id, 'med_order_id', OLD.med_order_id, 'source_room_id', OLD.source_room_id), NULL, 'SUCCESS');;

CREATE TRIGGER audit_claims_insert AFTER INSERT ON claims FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'claims', NEW.claim_id, LEFT('claim_id,encounter_id,insurance_id,claim_status,denial_code,denial_reason,total_amount,submitted_datetime,reviewed_at', 255), NULL,
    JSON_OBJECT('claim_id', NEW.claim_id, 'encounter_id', NEW.encounter_id, 'insurance_id', NEW.insurance_id, 'claim_status', NEW.claim_status, 'denial_code', NEW.denial_code, 'denial_reason', NEW.denial_reason, 'total_amount', NEW.total_amount, 'submitted_datetime', NEW.submitted_datetime, 'reviewed_at', NEW.reviewed_at), 'SUCCESS');;

CREATE TRIGGER audit_claims_update AFTER UPDATE ON claims FOR EACH ROW
IF NOT (OLD.claim_id <=> NEW.claim_id AND OLD.encounter_id <=> NEW.encounter_id AND OLD.insurance_id <=> NEW.insurance_id AND OLD.claim_status <=> NEW.claim_status AND OLD.denial_code <=> NEW.denial_code AND OLD.denial_reason <=> NEW.denial_reason AND OLD.total_amount <=> NEW.total_amount AND OLD.submitted_datetime <=> NEW.submitted_datetime AND OLD.reviewed_at <=> NEW.reviewed_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'claims', NEW.claim_id,
    LEFT(CONCAT_WS(',', IF(OLD.claim_id <=> NEW.claim_id, NULL, 'claim_id'), IF(OLD.encounter_id <=> NEW.encounter_id, NULL, 'encounter_id'), IF(OLD.insurance_id <=> NEW.insurance_id, NULL, 'insurance_id'), IF(OLD.claim_status <=> NEW.claim_status, NULL, 'claim_status'), IF(OLD.denial_code <=> NEW.denial_code, NULL, 'denial_code'), IF(OLD.denial_reason <=> NEW.denial_reason, NULL, 'denial_reason'), IF(OLD.total_amount <=> NEW.total_amount, NULL, 'total_amount'), IF(OLD.submitted_datetime <=> NEW.submitted_datetime, NULL, 'submitted_datetime'), IF(OLD.reviewed_at <=> NEW.reviewed_at, NULL, 'reviewed_at')), 255),
    JSON_OBJECT('claim_id', OLD.claim_id, 'encounter_id', OLD.encounter_id, 'insurance_id', OLD.insurance_id, 'claim_status', OLD.claim_status, 'denial_code', OLD.denial_code, 'denial_reason', OLD.denial_reason, 'total_amount', OLD.total_amount, 'submitted_datetime', OLD.submitted_datetime, 'reviewed_at', OLD.reviewed_at),
    JSON_OBJECT('claim_id', NEW.claim_id, 'encounter_id', NEW.encounter_id, 'insurance_id', NEW.insurance_id, 'claim_status', NEW.claim_status, 'denial_code', NEW.denial_code, 'denial_reason', NEW.denial_reason, 'total_amount', NEW.total_amount, 'submitted_datetime', NEW.submitted_datetime, 'reviewed_at', NEW.reviewed_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_claims_delete AFTER DELETE ON claims FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'claims', OLD.claim_id, LEFT('claim_id,encounter_id,insurance_id,claim_status,denial_code,denial_reason,total_amount,submitted_datetime,reviewed_at', 255),
    JSON_OBJECT('claim_id', OLD.claim_id, 'encounter_id', OLD.encounter_id, 'insurance_id', OLD.insurance_id, 'claim_status', OLD.claim_status, 'denial_code', OLD.denial_code, 'denial_reason', OLD.denial_reason, 'total_amount', OLD.total_amount, 'submitted_datetime', OLD.submitted_datetime, 'reviewed_at', OLD.reviewed_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_payments_insert AFTER INSERT ON payments FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'payments', NEW.payment_id, LEFT('payment_id,claim_id,patient_id,payment_method,amount,payment_status,reversal_payment_id,payment_source,transaction_reference,notes,payment_datetime', 255), NULL,
    JSON_OBJECT('payment_id', NEW.payment_id, 'claim_id', NEW.claim_id, 'patient_id', NEW.patient_id, 'payment_method', NEW.payment_method, 'amount', NEW.amount, 'payment_status', NEW.payment_status, 'reversal_payment_id', NEW.reversal_payment_id, 'payment_source', NEW.payment_source, 'transaction_reference', NEW.transaction_reference, 'notes', NEW.notes, 'payment_datetime', NEW.payment_datetime), 'SUCCESS');;

CREATE TRIGGER audit_payments_update AFTER UPDATE ON payments FOR EACH ROW
IF NOT (OLD.payment_id <=> NEW.payment_id AND OLD.claim_id <=> NEW.claim_id AND OLD.patient_id <=> NEW.patient_id AND OLD.payment_method <=> NEW.payment_method AND OLD.amount <=> NEW.amount AND OLD.payment_status <=> NEW.payment_status AND OLD.reversal_payment_id <=> NEW.reversal_payment_id AND OLD.payment_source <=> NEW.payment_source AND OLD.transaction_reference <=> NEW.transaction_reference AND OLD.notes <=> NEW.notes AND OLD.payment_datetime <=> NEW.payment_datetime) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'payments', NEW.payment_id,
    LEFT(CONCAT_WS(',', IF(OLD.payment_id <=> NEW.payment_id, NULL, 'payment_id'), IF(OLD.claim_id <=> NEW.claim_id, NULL, 'claim_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.payment_method <=> NEW.payment_method, NULL, 'payment_method'), IF(OLD.amount <=> NEW.amount, NULL, 'amount'), IF(OLD.payment_status <=> NEW.payment_status, NULL, 'payment_status'), IF(OLD.reversal_payment_id <=> NEW.reversal_payment_id, NULL, 'reversal_payment_id'), IF(OLD.payment_source <=> NEW.payment_source, NULL, 'payment_source'), IF(OLD.transaction_reference <=> NEW.transaction_reference, NULL, 'transaction_reference'), IF(OLD.notes <=> NEW.notes, NULL, 'notes'), IF(OLD.payment_datetime <=> NEW.payment_datetime, NULL, 'payment_datetime')), 255),
    JSON_OBJECT('payment_id', OLD.payment_id, 'claim_id', OLD.claim_id, 'patient_id', OLD.patient_id, 'payment_method', OLD.payment_method, 'amount', OLD.amount, 'payment_status', OLD.payment_status, 'reversal_payment_id', OLD.reversal_payment_id, 'payment_source', OLD.payment_source, 'transaction_reference', OLD.transaction_reference, 'notes', OLD.notes, 'payment_datetime', OLD.payment_datetime),
    JSON_OBJECT('payment_id', NEW.payment_id, 'claim_id', NEW.claim_id, 'patient_id', NEW.patient_id, 'payment_method', NEW.payment_method, 'amount', NEW.amount, 'payment_status', NEW.payment_status, 'reversal_payment_id', NEW.reversal_payment_id, 'payment_source', NEW.payment_source, 'transaction_reference', NEW.transaction_reference, 'notes', NEW.notes, 'payment_datetime', NEW.payment_datetime), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_payments_delete AFTER DELETE ON payments FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'payments', OLD.payment_id, LEFT('payment_id,claim_id,patient_id,payment_method,amount,payment_status,reversal_payment_id,payment_source,transaction_reference,notes,payment_datetime', 255),
    JSON_OBJECT('payment_id', OLD.payment_id, 'claim_id', OLD.claim_id, 'patient_id', OLD.patient_id, 'payment_method', OLD.payment_method, 'amount', OLD.amount, 'payment_status', OLD.payment_status, 'reversal_payment_id', OLD.reversal_payment_id, 'payment_source', OLD.payment_source, 'transaction_reference', OLD.transaction_reference, 'notes', OLD.notes, 'payment_datetime', OLD.payment_datetime), NULL, 'SUCCESS');;

CREATE TRIGGER audit_payroll_insert AFTER INSERT ON payroll FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'payroll', NEW.payroll_id, LEFT('payroll_id,ref_no,date_from,date_to,pay_type,status,created_at,updated_at', 255), NULL,
    JSON_OBJECT('payroll_id', NEW.payroll_id, 'ref_no', NEW.ref_no, 'date_from', NEW.date_from, 'date_to', NEW.date_to, 'pay_type', NEW.pay_type, 'status', NEW.status, 'created_at', NEW.created_at, 'updated_at', NEW.updated_at), 'SUCCESS');;

CREATE TRIGGER audit_payroll_update AFTER UPDATE ON payroll FOR EACH ROW
IF NOT (OLD.payroll_id <=> NEW.payroll_id AND OLD.ref_no <=> NEW.ref_no AND OLD.date_from <=> NEW.date_from AND OLD.date_to <=> NEW.date_to AND OLD.pay_type <=> NEW.pay_type AND OLD.status <=> NEW.status AND OLD.created_at <=> NEW.created_at AND OLD.updated_at <=> NEW.updated_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'payroll', NEW.payroll_id,
    LEFT(CONCAT_WS(',', IF(OLD.payroll_id <=> NEW.payroll_id, NULL, 'payroll_id'), IF(OLD.ref_no <=> NEW.ref_no, NULL, 'ref_no'), IF(OLD.date_from <=> NEW.date_from, NULL, 'date_from'), IF(OLD.date_to <=> NEW.date_to, NULL, 'date_to'), IF(OLD.pay_type <=> NEW.pay_type, NULL, 'pay_type'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.created_at <=> NEW.created_at, NULL, 'created_at'), IF(OLD.updated_at <=> NEW.updated_at, NULL, 'updated_at')), 255),
    JSON_OBJECT('payroll_id', OLD.payroll_id, 'ref_no', OLD.ref_no, 'date_from', OLD.date_from, 'date_to', OLD.date_to, 'pay_type', OLD.pay_type, 'status', OLD.status, 'created_at', OLD.created_at, 'updated_at', OLD.updated_at),
    JSON_OBJECT('payroll_id', NEW.payroll_id, 'ref_no', NEW.ref_no, 'date_from', NEW.date_from, 'date_to', NEW.date_to, 'pay_type', NEW.pay_type, 'status', NEW.status, 'created_at', NEW.created_at, 'updated_at', NEW.updated_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_payroll_delete AFTER DELETE ON payroll FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'payroll', OLD.payroll_id, LEFT('payroll_id,ref_no,date_from,date_to,pay_type,status,created_at,updated_at', 255),
    JSON_OBJECT('payroll_id', OLD.payroll_id, 'ref_no', OLD.ref_no, 'date_from', OLD.date_from, 'date_to', OLD.date_to, 'pay_type', OLD.pay_type, 'status', OLD.status, 'created_at', OLD.created_at, 'updated_at', OLD.updated_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_payroll_items_insert AFTER INSERT ON payroll_items FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'payroll_items', NEW.payroll_id, LEFT('payroll_id,employee_id,present_days,absent_days,late_minutes,base_salary,allowances_total,deductions_total,net_pay,created_at', 255), NULL,
    JSON_OBJECT('payroll_id', NEW.payroll_id, 'employee_id', NEW.employee_id, 'present_days', NEW.present_days, 'absent_days', NEW.absent_days, 'late_minutes', NEW.late_minutes, 'base_salary', NEW.base_salary, 'allowances_total', NEW.allowances_total, 'deductions_total', NEW.deductions_total, 'net_pay', NEW.net_pay, 'created_at', NEW.created_at), 'SUCCESS');;

CREATE TRIGGER audit_payroll_items_update AFTER UPDATE ON payroll_items FOR EACH ROW
IF NOT (OLD.payroll_id <=> NEW.payroll_id AND OLD.employee_id <=> NEW.employee_id AND OLD.present_days <=> NEW.present_days AND OLD.absent_days <=> NEW.absent_days AND OLD.late_minutes <=> NEW.late_minutes AND OLD.base_salary <=> NEW.base_salary AND OLD.allowances_total <=> NEW.allowances_total AND OLD.deductions_total <=> NEW.deductions_total AND OLD.net_pay <=> NEW.net_pay AND OLD.created_at <=> NEW.created_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'payroll_items', NEW.payroll_id,
    LEFT(CONCAT_WS(',', IF(OLD.payroll_id <=> NEW.payroll_id, NULL, 'payroll_id'), IF(OLD.employee_id <=> NEW.employee_id, NULL, 'employee_id'), IF(OLD.present_days <=> NEW.present_days, NULL, 'present_days'), IF(OLD.absent_days <=> NEW.absent_days, NULL, 'absent_days'), IF(OLD.late_minutes <=> NEW.late_minutes, NULL, 'late_minutes'), IF(OLD.base_salary <=> NEW.base_salary, NULL, 'base_salary'), IF(OLD.allowances_total <=> NEW.allowances_total, NULL, 'allowances_total'), IF(OLD.deductions_total <=> NEW.deductions_total, NULL, 'deductions_total'), IF(OLD.net_pay <=> NEW.net_pay, NULL, 'net_pay'), IF(OLD.created_at <=> NEW.created_at, NULL, 'created_at')), 255),
    JSON_OBJECT('payroll_id', OLD.payroll_id, 'employee_id', OLD.employee_id, 'present_days', OLD.present_days, 'absent_days', OLD.absent_days, 'late_minutes', OLD.late_minutes, 'base_salary', OLD.base_salary, 'allowances_total', OLD.allowances_total, 'deductions_total', OLD.deductions_total, 'net_pay', OLD.net_pay, 'created_at', OLD.created_at),
    JSON_OBJECT('payroll_id', NEW.payroll_id, 'employee_id', NEW.employee_id, 'present_days', NEW.present_days, 'absent_days', NEW.absent_days, 'late_minutes', NEW.late_minutes, 'base_salary', NEW.base_salary, 'allowances_total', NEW.allowances_total, 'deductions_total', NEW.deductions_total, 'net_pay', NEW.net_pay, 'created_at', NEW.created_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_payroll_items_delete AFTER DELETE ON payroll_items FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'payroll_items', OLD.payroll_id, LEFT('payroll_id,employee_id,present_days,absent_days,late_minutes,base_salary,allowances_total,deductions_total,net_pay,created_at', 255),
    JSON_OBJECT('payroll_id', OLD.payroll_id, 'employee_id', OLD.employee_id, 'present_days', OLD.present_days, 'absent_days', OLD.absent_days, 'late_minutes', OLD.late_minutes, 'base_salary', OLD.base_salary, 'allowances_total', OLD.allowances_total, 'deductions_total', OLD.deductions_total, 'net_pay', OLD.net_pay, 'created_at', OLD.created_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_employees_insert AFTER INSERT ON employees FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'employees', NEW.employee_id, LEFT('employee_id,employee_no,first_name,middle_name,last_name,hire_date,employment_type,pay_type,pay_rate,base_salary,license_type,license_number,license_expiration,department_id,position_id,status,created_at,updated_at', 255), NULL,
    JSON_OBJECT('employee_id', NEW.employee_id, 'employee_no', NEW.employee_no, 'first_name', NEW.first_name, 'middle_name', NEW.middle_name, 'last_name', NEW.last_name, 'hire_date', NEW.hire_date, 'employment_type', NEW.employment_type, 'pay_type', NEW.pay_type, 'pay_rate', NEW.pay_rate, 'base_salary', NEW.base_salary, 'license_type', NEW.license_type, 'license_number', NEW.license_number, 'license_expiration', NEW.license_expiration, 'department_id', NEW.department_id, 'position_id', NEW.position_id, 'status', NEW.status, 'created_at', NEW.created_at, 'updated_at', NEW.updated_at), 'SUCCESS');;

CREATE TRIGGER audit_employees_update AFTER UPDATE ON employees FOR EACH ROW
IF NOT (OLD.employee_id <=> NEW.employee_id AND OLD.employee_no <=> NEW.employee_no AND OLD.first_name <=> NEW.first_name AND OLD.middle_name <=> NEW.middle_name AND OLD.last_name <=> NEW.last_name AND OLD.hire_date <=> NEW.hire_date AND OLD.employment_type <=> NEW.employment_type AND OLD.pay_type <=> NEW.pay_type AND OLD.pay_rate <=> NEW.pay_rate AND OLD.base_salary <=> NEW.base_salary AND OLD.license_type <=> NEW.license_type AND OLD.license_number <=> NEW.license_number AND OLD.license_expiration <=> NEW.license_expiration AND OLD.department_id <=> NEW.department_id AND OLD.position_id <=> NEW.position_id AND OLD.status <=> NEW.status AND OLD.created_at <=> NEW.created_at AND OLD.updated_at <=> NEW.updated_at) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'employees', NEW.employee_id,
    LEFT(CONCAT_WS(',', IF(OLD.employee_id <=> NEW.employee_id, NULL, 'employee_id'), IF(OLD.employee_no <=> NEW.employee_no, NULL, 'employee_no'), IF(OLD.first_name <=> NEW.first_name, NULL, 'first_name'), IF(OLD.middle_name <=> NEW.middle_name, NULL, 'middle_name'), IF(OLD.last_name <=> NEW.last_name, NULL, 'last_name'), IF(OLD.hire_date <=> NEW.hire_date, NULL, 'hire_date'), IF(OLD.employment_type <=> NEW.employment_type, NULL, 'employment_type'), IF(OLD.pay_type <=> NEW.pay_type, NULL, 'pay_type'), IF(OLD.pay_rate <=> NEW.pay_rate, NULL, 'pay_rate'), IF(OLD.base_salary <=> NEW.base_salary, NULL, 'base_salary'), IF(OLD.license_type <=> NEW.license_type, NULL, 'license_type'), IF(OLD.license_number <=> NEW.license_number, NULL, 'license_number'), IF(OLD.license_expiration <=> NEW.license_expiration, NULL, 'license_expiration'), IF(OLD.department_id <=> NEW.department_id, NULL, 'department_id'), IF(OLD.position_id <=> NEW.position_id, NULL, 'position_id'), IF(OLD.status <=> NEW.status, NULL, 'status'), IF(OLD.created_at <=> NEW.created_at, NULL, 'created_at'), IF(OLD.updated_at <=> NEW.updated_at, NULL, 'updated_at')), 255),
    JSON_OBJECT('employee_id', OLD.employee_id, 'employee_no', OLD.employee_no, 'first_name', OLD.first_name, 'middle_name', OLD.middle_name, 'last_name', OLD.last_name, 'hire_date', OLD.hire_date, 'employment_type', OLD.employment_type, 'pay_type', OLD.pay_type, 'pay_rate', OLD.pay_rate, 'base_salary', OLD.base_salary, 'license_type', OLD.license_type, 'license_number', OLD.license_number, 'license_expiration', OLD.license_expiration, 'department_id', OLD.department_id, 'position_id', OLD.position_id, 'status', OLD.status, 'created_at', OLD.created_at, 'updated_at', OLD.updated_at),
    JSON_OBJECT('employee_id', NEW.employee_id, 'employee_no', NEW.employee_no, 'first_name', NEW.first_name, 'middle_name', NEW.middle_name, 'last_name', NEW.last_name, 'hire_date', NEW.hire_date, 'employment_type', NEW.employment_type, 'pay_type', NEW.pay_type, 'pay_rate', NEW.pay_rate, 'base_salary', NEW.base_salary, 'license_type', NEW.license_type, 'license_number', NEW.license_number, 'license_expiration', NEW.license_expiration, 'department_id', NEW.department_id, 'position_id', NEW.position_id, 'status', NEW.status, 'created_at', NEW.created_at, 'updated_at', NEW.updated_at), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_employees_delete AFTER DELETE ON employees FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'employees', OLD.employee_id, LEFT('employee_id,employee_no,first_name,middle_name,last_name,hire_date,employment_type,pay_type,pay_rate,base_salary,license_type,license_number,license_expiration,department_id,position_id,status,created_at,updated_at', 255),
    JSON_OBJECT('employee_id', OLD.employee_id, 'employee_no', OLD.employee_no, 'first_name', OLD.first_name, 'middle_name', OLD.middle_name, 'last_name', OLD.last_name, 'hire_date', OLD.hire_date, 'employment_type', OLD.employment_type, 'pay_type', OLD.pay_type, 'pay_rate', OLD.pay_rate, 'base_salary', OLD.base_salary, 'license_type', OLD.license_type, 'license_number', OLD.license_number, 'license_expiration', OLD.license_expiration, 'department_id', OLD.department_id, 'position_id', OLD.position_id, 'status', OLD.status, 'created_at', OLD.created_at, 'updated_at', OLD.updated_at), NULL, 'SUCCESS');;

CREATE TRIGGER audit_users_insert AFTER INSERT ON users FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'users', NEW.user_id, LEFT('user_id,employee_id,patient_id,username,password_hash,account_status,created_at,email', 255), NULL,
    JSON_OBJECT('user_id', NEW.user_id, 'employee_id', NEW.employee_id, 'patient_id', NEW.patient_id, 'username', NEW.username, 'account_status', NEW.account_status, 'created_at', NEW.created_at, 'email', NEW.email), 'SUCCESS');;

CREATE TRIGGER audit_users_update AFTER UPDATE ON users FOR EACH ROW
IF NOT (OLD.user_id <=> NEW.user_id AND OLD.employee_id <=> NEW.employee_id AND OLD.patient_id <=> NEW.patient_id AND OLD.username <=> NEW.username AND OLD.password_hash <=> NEW.password_hash AND OLD.account_status <=> NEW.account_status AND OLD.created_at <=> NEW.created_at AND OLD.email <=> NEW.email) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'users', NEW.user_id,
    LEFT(CONCAT_WS(',', IF(OLD.user_id <=> NEW.user_id, NULL, 'user_id'), IF(OLD.employee_id <=> NEW.employee_id, NULL, 'employee_id'), IF(OLD.patient_id <=> NEW.patient_id, NULL, 'patient_id'), IF(OLD.username <=> NEW.username, NULL, 'username'), IF(OLD.password_hash <=> NEW.password_hash, NULL, 'password_hash'), IF(OLD.account_status <=> NEW.account_status, NULL, 'account_status'), IF(OLD.created_at <=> NEW.created_at, NULL, 'created_at'), IF(OLD.email <=> NEW.email, NULL, 'email')), 255),
    JSON_OBJECT('user_id', OLD.user_id, 'employee_id', OLD.employee_id, 'patient_id', OLD.patient_id, 'username', OLD.username, 'account_status', OLD.account_status, 'created_at', OLD.created_at, 'email', OLD.email),
    JSON_OBJECT('user_id', NEW.user_id, 'employee_id', NEW.employee_id, 'patient_id', NEW.patient_id, 'username', NEW.username, 'account_status', NEW.account_status, 'created_at', NEW.created_at, 'email', NEW.email), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_users_delete AFTER DELETE ON users FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'users', OLD.user_id, LEFT('user_id,employee_id,patient_id,username,password_hash,account_status,created_at,email', 255),
    JSON_OBJECT('user_id', OLD.user_id, 'employee_id', OLD.employee_id, 'patient_id', OLD.patient_id, 'username', OLD.username, 'account_status', OLD.account_status, 'created_at', OLD.created_at, 'email', OLD.email), NULL, 'SUCCESS');;

CREATE TRIGGER audit_user_roles_insert AFTER INSERT ON user_roles FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'user_roles', NEW.role_id, LEFT('role_id,user_id', 255), NULL,
    JSON_OBJECT('role_id', NEW.role_id, 'user_id', NEW.user_id), 'SUCCESS');;

CREATE TRIGGER audit_user_roles_update AFTER UPDATE ON user_roles FOR EACH ROW
IF NOT (OLD.role_id <=> NEW.role_id AND OLD.user_id <=> NEW.user_id) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'user_roles', NEW.role_id,
    LEFT(CONCAT_WS(',', IF(OLD.role_id <=> NEW.role_id, NULL, 'role_id'), IF(OLD.user_id <=> NEW.user_id, NULL, 'user_id')), 255),
    JSON_OBJECT('role_id', OLD.role_id, 'user_id', OLD.user_id),
    JSON_OBJECT('role_id', NEW.role_id, 'user_id', NEW.user_id), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_user_roles_delete AFTER DELETE ON user_roles FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'user_roles', OLD.role_id, LEFT('role_id,user_id', 255),
    JSON_OBJECT('role_id', OLD.role_id, 'user_id', OLD.user_id), NULL, 'SUCCESS');;

CREATE TRIGGER audit_role_permissions_insert AFTER INSERT ON role_permissions FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'INSERT', 'role_permissions', NEW.permission_id, LEFT('permission_id,role_id', 255), NULL,
    JSON_OBJECT('permission_id', NEW.permission_id, 'role_id', NEW.role_id), 'SUCCESS');;

CREATE TRIGGER audit_role_permissions_update AFTER UPDATE ON role_permissions FOR EACH ROW
IF NOT (OLD.permission_id <=> NEW.permission_id AND OLD.role_id <=> NEW.role_id) THEN
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'UPDATE', 'role_permissions', NEW.permission_id,
    LEFT(CONCAT_WS(',', IF(OLD.permission_id <=> NEW.permission_id, NULL, 'permission_id'), IF(OLD.role_id <=> NEW.role_id, NULL, 'role_id')), 255),
    JSON_OBJECT('permission_id', OLD.permission_id, 'role_id', OLD.role_id),
    JSON_OBJECT('permission_id', NEW.permission_id, 'role_id', NEW.role_id), 'SUCCESS');
END IF;;

CREATE TRIGGER audit_role_permissions_delete AFTER DELETE ON role_permissions FOR EACH ROW
INSERT INTO audit_logs (actor_user_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
VALUES (@app_user_id, 'DELETE', 'role_permissions', OLD.permission_id, LEFT('permission_id,role_id', 255),
    JSON_OBJECT('permission_id', OLD.permission_id, 'role_id', OLD.role_id), NULL, 'SUCCESS');;

-- Audit entries cannot be edited or deleted.
CREATE TRIGGER audit_logs_no_update BEFORE UPDATE ON audit_logs FOR EACH ROW
SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Audit log entries cannot be changed';;

CREATE TRIGGER audit_logs_no_delete BEFORE DELETE ON audit_logs FOR EACH ROW
SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Audit log entries cannot be deleted';;
DELIMITER ;
