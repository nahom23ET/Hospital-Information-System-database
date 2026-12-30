#!/usr/bin/env bash
# Installs the database from scratch on a test MySQL server and checks its rules.
#
#   MYSQL="mysql -h 127.0.0.1 -u root" MYSQL_PWD=secret tests/run_tests.sh
#
# It refuses to run if hospital_information_system already exists, and removes
# the copy it created when it finishes.
set -u
cd "$(dirname "$0")/.."
MYSQL=${MYSQL:-mysql -u root}
DB=hospital_information_system
pass=0; fail=0

exists=$($MYSQL -N -e "SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME='$DB'") || exit 1
if [ "$exists" != 0 ]; then echo "Stopped: $DB already exists on this server."; exit 1; fi
trap '$MYSQL -e "DROP DATABASE IF EXISTS $DB"' EXIT

ok()  { pass=$((pass+1)); echo "ok    $1"; }
bad() { fail=$((fail+1)); echo "FAIL  $1"; echo "      $2"; }
load() { if out=$($MYSQL < "$1" 2>&1); then ok "loads $1 $2"; else bad "loads $1 $2" "$out"; fi; }
# equals NAME EXPECTED SQL: the last line of output must match. Changes are rolled back.
equals() {
  out=$($MYSQL -N $DB -e "START TRANSACTION; $3; ROLLBACK;" 2>&1 | tail -1)
  if [ "$out" = "$2" ]; then ok "$1"; else bad "$1" "expected '$2', got '$out'"; fi
}
# refuses NAME MESSAGE SQL: the last statement must fail with this message.
refuses() {
  out=$($MYSQL -N $DB -e "START TRANSACTION; $3; ROLLBACK;" 2>&1)
  if [ $? -ne 0 ] && [[ "$out" == *"$2"* ]]; then ok "$1"; else bad "$1" "expected error '$2', got '$out'"; fi
}

load dump.sql ""; load his_features.sql ""; load his_sample_data_corrections.sql ""; load his_expansion.sql ""
load his_sample_data_corrections.sql "a second time"
load his_expansion.sql "a second time"; load his_expansion_sample_data.sql ""; load his_expansion.sql "after sample data"
load his_features.sql "after the expansion"
[ $fail -eq 0 ] || exit 1

equals "120 tables" 120 "SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA='$DB' AND TABLE_TYPE='BASE TABLE'"
# The README must state the real numbers.
readme() {
  want=$(grep -m1 "^| $1 |" README.md | awk -F'|' '{print $3}' | grep -oE '[0-9]+' | head -1)
  equals "README: $1" "$want" "SELECT COUNT(*) FROM information_schema.$2='$DB'"
}
readme "Total Tables" "TABLES WHERE TABLE_TYPE='BASE TABLE' AND TABLE_SCHEMA"
readme "Foreign Key Relationships" "REFERENTIAL_CONSTRAINTS WHERE CONSTRAINT_SCHEMA"
readme "Views" "VIEWS WHERE TABLE_SCHEMA"
readme "Stored Procedures" "ROUTINES WHERE ROUTINE_TYPE='PROCEDURE' AND ROUTINE_SCHEMA"
readme "Functions" "ROUTINES WHERE ROUTINE_TYPE='FUNCTION' AND ROUTINE_SCHEMA"
readme "Triggers" "TRIGGERS WHERE TRIGGER_SCHEMA"
for v in $($MYSQL -N -e "SELECT TABLE_NAME FROM information_schema.VIEWS WHERE TABLE_SCHEMA='$DB'"); do
  out=$($MYSQL -N $DB -e "SELECT COUNT(*) FROM (SELECT * FROM $v) x" 2>&1) && ok "view $v runs" || bad "view $v runs" "$out"
done

# Sample data
equals "no sample patient is given a drug they are allergic to" 0 "SELECT COUNT(*) FROM (SELECT e.patient_id, o.medication_id FROM medication_orders o JOIN encounters e USING (encounter_id) UNION SELECT patient_id, medication_id FROM prescriptions) x JOIN patient_allergies pa ON pa.patient_id=x.patient_id JOIN allergy_medication_rules r ON r.allergy_id=pa.allergy_id AND r.medication_id=x.medication_id"
equals "no heparin, vancomycin or ceftriaxone by mouth" 0 "SELECT COUNT(*) FROM (SELECT medication_id, route FROM medication_orders UNION ALL SELECT medication_id, route FROM prescriptions) x JOIN medications m USING (medication_id) WHERE x.route='PO' AND m.form='Injection'"
equals "medication charges match their orders" 0 "SELECT COUNT(*) FROM charges c JOIN medication_orders o USING (med_order_id) WHERE c.code <> CONCAT('MED-', o.medication_id)"
equals "ER rooms belong to Emergency" Emergency "SELECT DISTINCT d.department_name FROM rooms r JOIN departments d USING (department_id) WHERE r.room_number LIKE 'ER-%'"
equals "60 departments, none lost" 60 "SELECT COUNT(*) FROM departments"

# Hospitals and beds
equals "same department name allowed at another hospital" 3 "SELECT COUNT(*) FROM departments WHERE department_name='General Surgery'"
refuses "same department twice at one hospital" "Duplicate entry" "INSERT INTO departments (facility_id, department_name) VALUES (2,'General Surgery')"
refuses "bed already in use" "This bed is not available" "SET @b=(SELECT bed_id FROM bed_assignments WHERE released_at IS NULL LIMIT 1); CALL sp_assign_bed(59, @b, NULL)"
refuses "two patients in one bed" "uq_one_patient_per_bed" "INSERT INTO bed_assignments (encounter_id, bed_id, assigned_at) SELECT 59, 3, NOW()"
equals "closing a visit frees the bed" Available "SET @b=(SELECT bed_id FROM bed_assignments WHERE encounter_id=3 AND released_at IS NULL); UPDATE encounters SET status='Closed' WHERE encounter_id=3; SELECT status FROM beds WHERE bed_id=@b"
equals "bed status matches assignments" 0 "SELECT COUNT(*) FROM beds b WHERE (b.status='Occupied') <> EXISTS (SELECT 1 FROM bed_assignments a WHERE a.current_bed_id=b.bed_id)"

# Medication safety
NEW_ORDER="INSERT INTO medication_orders (encounter_id, medication_id, dose, start_datetime) SELECT"
MED="medication_id FROM medications WHERE med_name="
equals "allergy alert on a new order" Contraindicated "$NEW_ORDER 31, medication_id, '500 mg', NOW() FROM medications WHERE med_name='Amoxicillin'; SELECT severity FROM clinical_alerts WHERE med_order_id=LAST_INSERT_ID() AND alert_type='Allergy'"
refuses "dose blocked by an open allergy alert" "Blocked by an open safety alert" "$NEW_ORDER 31, medication_id, '500 mg', NOW() FROM medications WHERE med_name='Amoxicillin'; SET @o=LAST_INSERT_ID(); INSERT INTO medication_administrations (med_order_id,status,administered_at,dose_given,administered_by_employee_id) VALUES (@o,'Given',NOW(),'500 mg',10)"
refuses "dispensing blocked by an open alert" "Blocked by an open safety alert" "$NEW_ORDER 31, medication_id, '500 mg', NOW() FROM medications WHERE med_name='Amoxicillin'; SET @o=LAST_INSERT_ID(); INSERT INTO medication_dispenses (med_order_id,quantity,dispensed_by_employee_id) VALUES (@o,1,49)"
equals "dose allowed after an override" Given "$NEW_ORDER 31, medication_id, '500 mg', NOW() FROM medications WHERE med_name='Amoxicillin'; SET @o=LAST_INSERT_ID(); SET @a=(SELECT alert_id FROM clinical_alerts WHERE med_order_id=@o); CALL sp_override_alert(@a,4,'No alternative'); INSERT INTO medication_administrations (med_order_id,status,administered_at,dose_given,administered_by_employee_id) VALUES (@o,'Given',NOW(),'500 mg',10); SELECT status FROM medication_administrations WHERE med_order_id=@o"
refuses "override without a reason" "chk_alert_override" "SET @a=(SELECT alert_id FROM clinical_alerts WHERE status='Open' LIMIT 1); CALL sp_override_alert(@a,4,' ')"
equals "drug interaction alert" 1 "$NEW_ORDER 45, medication_id, '50 mg', NOW() FROM medications WHERE med_name='Sildenafil'; $NEW_ORDER 45, medication_id, '0.4 mg', NOW() FROM medications WHERE med_name='Nitroglycerin'; SELECT COUNT(*) FROM clinical_alerts WHERE med_order_id=LAST_INSERT_ID() AND severity='Contraindicated'"
equals "stopping the other drug clears the interaction" Resolved "$NEW_ORDER 45, medication_id, '50 mg', NOW() FROM medications WHERE med_name='Sildenafil'; SET @s=LAST_INSERT_ID(); $NEW_ORDER 45, medication_id, '0.4 mg', NOW() FROM medications WHERE med_name='Nitroglycerin'; SET @n=LAST_INSERT_ID(); UPDATE medication_orders SET status='Stopped' WHERE med_order_id=@s; SELECT status FROM clinical_alerts WHERE med_order_id=@n AND alert_type='Drug interaction'"
equals "home medication changed to one that interacts" Open "$NEW_ORDER 45, medication_id, '0.4 mg', NOW() FROM medications WHERE med_name='Nitroglycerin'; SET @n=LAST_INSERT_ID(); INSERT INTO patient_home_medications (patient_id, medication_id) SELECT 45, medication_id FROM medications WHERE med_name='Loratadine'; SET @h=LAST_INSERT_ID(); UPDATE patient_home_medications SET medication_id=(SELECT medication_id FROM medications WHERE med_name='Sildenafil') WHERE home_medication_id=@h; SELECT status FROM clinical_alerts WHERE med_order_id=@n AND alert_key=CONCAT('DDI:Home:',@h)"
equals "home medication stopped clears the alert" Resolved "$NEW_ORDER 45, medication_id, '0.4 mg', NOW() FROM medications WHERE med_name='Nitroglycerin'; SET @n=LAST_INSERT_ID(); INSERT INTO patient_home_medications (patient_id, medication_id) SELECT 45, medication_id FROM medications WHERE med_name='Sildenafil'; SET @h=LAST_INSERT_ID(); UPDATE patient_home_medications SET stopped_on=CURDATE() WHERE home_medication_id=@h; SELECT status FROM clinical_alerts WHERE med_order_id=@n AND alert_key=CONCAT('DDI:Home:',@h)"
equals "home medication deleted clears the alert" Resolved "$NEW_ORDER 45, medication_id, '0.4 mg', NOW() FROM medications WHERE med_name='Nitroglycerin'; SET @n=LAST_INSERT_ID(); INSERT INTO patient_home_medications (patient_id, medication_id) SELECT 45, medication_id FROM medications WHERE med_name='Sildenafil'; SET @h=LAST_INSERT_ID(); DELETE FROM patient_home_medications WHERE home_medication_id=@h; SELECT status FROM clinical_alerts WHERE med_order_id=@n AND alert_key=CONCAT('DDI:Home:',@h)"
equals "new allergy rechecks current orders" 1 "$NEW_ORDER 45, medication_id, '500 mg', NOW() FROM medications WHERE med_name='Amoxicillin'; SET @o=LAST_INSERT_ID(); INSERT INTO patient_allergies (patient_id, allergy_id) VALUES (45,1); SELECT COUNT(*) FROM clinical_alerts WHERE med_order_id=@o AND status='Open'"
equals "genetic result raises a drug-gene alert" 1 "SELECT COUNT(*) FROM v_open_alerts WHERE patient_id=7 AND alert_type='Drug-gene' AND is_blocking=1"
refuses "high-risk drug without a second person" "A second person must check" "$NEW_ORDER 45, medication_id, '2 mg', NOW() FROM medications WHERE med_name='Morphine'; SET @o=LAST_INSERT_ID(); INSERT INTO medication_administrations (med_order_id,status,administered_at,dose_given,administered_by_employee_id) VALUES (@o,'Given',NOW(),'2 mg',10)"
refuses "witness is the same person" "chk_ma_witness" "$NEW_ORDER 45, medication_id, '2 mg', NOW() FROM medications WHERE med_name='Morphine'; SET @o=LAST_INSERT_ID(); INSERT INTO medication_administrations (med_order_id,status,administered_at,dose_given,administered_by_employee_id,witness_employee_id) VALUES (@o,'Given',NOW(),'2 mg',10,10)"
refuses "changing a given dose" "cannot be changed" "UPDATE medication_administrations SET dose_given='9 g' WHERE status='Given'"
refuses "dose on a closed visit" "This visit is closed" "$NEW_ORDER 1, medication_id, '5 mg', NOW() FROM medications WHERE med_name='Loratadine'; SET @o=LAST_INSERT_ID(); INSERT INTO medication_administrations (med_order_id,status,administered_at,dose_given,administered_by_employee_id) VALUES (@o,'Given',NOW(),'5 mg',10)"
refuses "more fills than refills" "no refills left" "INSERT INTO prescriptions (encounter_id,patient_id,provider_id,medication_id,refills) SELECT 45,45,1,medication_id,1 FROM medications WHERE med_name='Loratadine'; SET @p=LAST_INSERT_ID(); INSERT INTO medication_dispenses (prescription_id,quantity,dispensed_by_employee_id) VALUES (@p,30,49); INSERT INTO medication_dispenses (prescription_id,quantity,dispensed_by_employee_id) VALUES (@p,30,49); INSERT INTO medication_dispenses (prescription_id,quantity,dispensed_by_employee_id) VALUES (@p,30,49)"

# Imaging
refuses "contrast scan for a contrast allergy" "Blocked by an open safety alert" "INSERT INTO imaging_orders (encounter_id,imaging_procedure_id,ordered_by_provider_id,reason) SELECT 22,imaging_procedure_id,1,'Pain' FROM imaging_procedures WHERE cpt_code='74177'; SET @o=LAST_INSERT_ID(); INSERT INTO imaging_studies (imaging_order_id,accession_number,performed_at) VALUES (@o,'T1',NOW())"
refuses "contrast allergy recorded after the scan was ordered" "Blocked by an open safety alert" "INSERT INTO imaging_orders (encounter_id,imaging_procedure_id,ordered_by_provider_id,reason) SELECT 45,imaging_procedure_id,1,'Pain' FROM imaging_procedures WHERE cpt_code='74177'; SET @o=LAST_INSERT_ID(); INSERT INTO patient_allergies (patient_id, allergy_id) SELECT 45, allergy_id FROM allergies WHERE allergen_name='Contrast Dye'; INSERT INTO imaging_studies (imaging_order_id,accession_number,performed_at) VALUES (@o,'T1',NOW())"
refuses "order changed to a contrast scan" "Blocked by an open safety alert" "INSERT INTO patient_allergies (patient_id, allergy_id) SELECT 45, allergy_id FROM allergies WHERE allergen_name='Contrast Dye'; INSERT INTO imaging_orders (encounter_id,imaging_procedure_id,ordered_by_provider_id,reason) SELECT 45,imaging_procedure_id,1,'Pain' FROM imaging_procedures WHERE cpt_code='71250'; SET @o=LAST_INSERT_ID(); UPDATE imaging_orders SET imaging_procedure_id=(SELECT imaging_procedure_id FROM imaging_procedures WHERE cpt_code='71260') WHERE imaging_order_id=@o; INSERT INTO imaging_studies (imaging_order_id,accession_number,performed_at) VALUES (@o,'T1',NOW())"
equals "contrast allergy found to be wrong clears the alert" Resolved "INSERT INTO imaging_orders (encounter_id,imaging_procedure_id,ordered_by_provider_id,reason) SELECT 45,imaging_procedure_id,1,'Pain' FROM imaging_procedures WHERE cpt_code='74177'; SET @o=LAST_INSERT_ID(); INSERT INTO patient_allergies (patient_id, allergy_id) SELECT 45, allergy_id FROM allergies WHERE allergen_name='Contrast Dye'; UPDATE patient_allergies SET status='Inactive' WHERE patient_id=45 AND allergy_id=(SELECT allergy_id FROM allergies WHERE allergen_name='Contrast Dye'); SELECT status FROM clinical_alerts WHERE imaging_order_id=@o"
equals "scan without contrast raises no alert" 0 "INSERT INTO patient_allergies (patient_id, allergy_id) SELECT 45, allergy_id FROM allergies WHERE allergen_name='Contrast Dye'; INSERT INTO imaging_orders (encounter_id,imaging_procedure_id,ordered_by_provider_id,reason) SELECT 45,imaging_procedure_id,1,'Pain' FROM imaging_procedures WHERE cpt_code='71250'; SET @o=LAST_INSERT_ID(); SELECT COUNT(*) FROM clinical_alerts WHERE imaging_order_id=@o"
refuses "critical finding with nobody told" "chk_ir_critical" "INSERT INTO imaging_reports (imaging_study_id,radiologist_provider_id,findings,impression,status,is_critical) VALUES (2,17,'x','x','Final',1)"

# Surgery
SURGERY="INSERT INTO surgical_cases (encounter_id,room_id,primary_surgeon_id,procedure_name,scheduled_start,scheduled_end)"
refuses "surgery outside an operating room" "only be booked in an operating room" "$SURGERY VALUES (24,1,9,'x',NOW(),NOW()+INTERVAL 1 HOUR)"
refuses "operating room booked twice" "operating room is already booked" "SELECT room_id, scheduled_start INTO @r,@s FROM surgical_cases WHERE surgical_case_id=2; $SURGERY VALUES (24,@r,9,'x',@s+INTERVAL 1 HOUR,@s+INTERVAL 2 HOUR)"
refuses "surgeon booked twice" "surgeon is already booked" "SELECT scheduled_start INTO @s FROM surgical_cases WHERE surgical_case_id=2; $SURGERY VALUES (24,26,8,'x',@s,@s+INTERVAL 2 HOUR)"
refuses "moving a case onto another" "operating room is already booked" "SELECT room_id, scheduled_start INTO @r,@s FROM surgical_cases WHERE surgical_case_id=2; $SURGERY VALUES (24,@r,9,'x',@s+INTERVAL 5 HOUR,@s+INTERVAL 6 HOUR); SET @c=LAST_INSERT_ID(); UPDATE surgical_cases SET scheduled_start=@s WHERE surgical_case_id=@c"
equals "back-to-back cases allowed" 1 "SELECT room_id, scheduled_end INTO @r,@e FROM surgical_cases WHERE surgical_case_id=2; $SURGERY VALUES (24,@r,8,'x',@e,@e+INTERVAL 1 HOUR); SELECT ROW_COUNT()"
refuses "starting surgery without a time-out" "time-out must be recorded" "UPDATE surgical_cases SET status='In Progress', actual_start=NOW() WHERE surgical_case_id=2"

# Billing
equals "claim lines add up to the claim" 0.00 "SELECT c.total_amount-SUM(l.billed_amount) FROM claims c JOIN claim_lines l USING (claim_id) WHERE c.claim_id=101 GROUP BY c.claim_id"
equals "insurer's agreed price" 110.00 "SELECT fn_contract_price(17,'99213','2026-06-01')"
equals "charges missing an authorization are listed" 2 "SELECT COUNT(*) FROM v_missing_authorizations WHERE patient_id=31 AND code='71260'"
equals "approval clears it" 0 "UPDATE prior_authorizations SET status='Approved',authorization_number='A1',valid_from='2026-01-01',valid_to='2099-01-01' WHERE patient_id=31; SELECT COUNT(*) FROM v_missing_authorizations WHERE patient_id=31 AND code='71260'"

# Supplies
equals "stock equals the sum of its records" 0 "SELECT COUNT(*) FROM inventory_stock s WHERE quantity_on_hand <> (SELECT COALESCE(SUM(quantity_change),0) FROM inventory_transactions t WHERE t.stock_id=s.stock_id)"
refuses "using more than is in stock" "Not enough stock" "INSERT INTO inventory_transactions (stock_id,transaction_type,quantity_change) VALUES (1,'Use',-999999)"
refuses "using an expired lot" "This lot has expired" "UPDATE inventory_stock SET expiration_date=CURDATE()-INTERVAL 1 DAY WHERE stock_id=1; INSERT INTO inventory_transactions (stock_id,transaction_type,quantity_change) VALUES (1,'Use',-1)"
refuses "receiving more than ordered" "chk_poi_quantity" "CALL sp_receive_purchase_item(7,999,'X',NULL,51)"

# Blood bank
BLOOD="INSERT INTO transfusions (encounter_id,blood_unit_id,ordered_by_provider_id,crossmatch_result,administered_by_employee_id,verified_by_employee_id,started_at)"
refuses "incompatible blood" "not compatible" "$BLOOD VALUES (7,3,1,'Compatible',10,11,NOW())"
refuses "expired blood" "has expired" "$BLOOD VALUES (3,6,1,'Compatible',10,11,NOW())"
refuses "blood already used" "not available" "$BLOOD VALUES (3,2,1,'Compatible',10,11,NOW())"
refuses "unknown blood type" "no confirmed blood type" "$BLOOD VALUES (14,3,1,'Compatible',10,11,NOW())"
equals "O negative in an emergency" 1 "$BLOOD VALUES (14,1,1,'Emergency release',10,11,NOW()); SELECT ROW_COUNT()"
equals "red cell matching: 27 of 64 pairs" 27 "SELECT SUM(fn_blood_compatible('Red cells',a.g,x.r,b.g,y.r)) FROM (SELECT 'A' g UNION SELECT 'B' UNION SELECT 'AB' UNION SELECT 'O') a, (SELECT 'A' g UNION SELECT 'B' UNION SELECT 'AB' UNION SELECT 'O') b, (SELECT 'Positive' r UNION SELECT 'Negative') x, (SELECT 'Positive' r UNION SELECT 'Negative') y"

# Research and privacy
refuses "enrolling without research consent" "no valid research consent" "INSERT INTO study_enrollments (study_id,patient_id,consent_id,subject_code,enrolled_on) SELECT 1,24,consent_id,'T',CURDATE() FROM patient_consents WHERE patient_id=24"
refuses "using another patient's consent" "no valid research consent" "INSERT INTO study_enrollments (study_id,patient_id,consent_id,subject_code,enrolled_on) SELECT 1,45,consent_id,'T',CURDATE() FROM patient_consents WHERE patient_id=3"
refuses "enrolling in a draft study" "not recruiting" "INSERT INTO study_enrollments (study_id,patient_id,consent_id,subject_code,enrolled_on) SELECT 2,3,consent_id,'T',CURDATE() FROM patient_consents WHERE patient_id=3"
refuses "editing the chart access log" "cannot be changed" "UPDATE chart_access_logs SET reason='x'"
refuses "visit that belongs to another patient" "fk_as_encounter" "INSERT INTO patient_assessments (patient_id,encounter_id,assessment_name,assessed_at) VALUES (1,3,'x',NOW())"
equals "changes are audited with the user" 1 "SET @app_user_id=1; UPDATE patient_problems SET status='Inactive' WHERE problem_id=1; SELECT COUNT(*) FROM audit_logs WHERE entity_name='patient_problems' AND action_type='UPDATE' AND actor_user_id=1 AND entity_pk=1"
equals "FHIR output is a Patient" Patient "SELECT JSON_UNQUOTE(resource->'\$.resourceType') FROM v_fhir_patient LIMIT 1"

# Existing features still work
equals "check-in to open visit still works" Open "INSERT INTO check_ins (patient_id,checkin_time) VALUES (1,NOW()); SET @c=LAST_INSERT_ID(); CALL sp_create_encounter_from_checkin(@c,'Outpatient',NULL); SELECT status FROM encounters WHERE checkin_id=@c"
echo; echo "$pass passed, $fail failed"
[ $fail -eq 0 ]
