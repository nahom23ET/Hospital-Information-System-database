-- Safety rules, automation and reports, ported by hand from the MySQL triggers and procedures.

CREATE UNIQUE INDEX uq_one_patient_per_bed ON bed_assignments (bed_id) WHERE released_at IS NULL;
CREATE UNIQUE INDEX uq_one_bed_per_patient ON bed_assignments (encounter_id) WHERE released_at IS NULL;

CREATE TABLE app_sessions (
  token_hash text PRIMARY KEY,
  user_id int REFERENCES users ON DELETE CASCADE,
  patient_account_id int REFERENCES patient_accounts ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  CHECK (num_nonnulls(user_id, patient_account_id) = 1)
);

-- ---------- audit log ----------
CREATE FUNCTION app_user() RETURNS int LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('app.user_id', true), '')::int $$;
CREATE FUNCTION app_account() RETURNS int LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('app.account_id', true), '')::int $$;

-- Who acted: a staff user, a portal account (the patient or a caregiver), a visitor on the public site, or the system. And which patient it is about.
ALTER TABLE audit_logs ADD actor_account_id int REFERENCES patient_accounts ON DELETE SET NULL, ADD actor_kind text NOT NULL DEFAULT 'System' CHECK (actor_kind IN ('Staff', 'Patient', 'Visitor', 'Anonymous', 'System')), ADD patient_id int;
CREATE INDEX ON audit_logs (patient_id);
CREATE INDEX ON audit_logs (actor_account_id);

CREATE FUNCTION audit_patient(r jsonb) RETURNS int LANGUAGE plpgsql STABLE AS $$
DECLARE e int := (r ->> 'encounter_id')::int; p int := (r ->> 'patient_id')::int;
BEGIN
  IF p IS NOT NULL THEN RETURN p; END IF;
  IF e IS NULL THEN
    e := CASE WHEN r ? 'lab_order_id' AND r ->> 'lab_order_id' IS NOT NULL THEN (SELECT encounter_id FROM lab_orders WHERE lab_order_id = (r ->> 'lab_order_id')::int)
              WHEN r ->> 'med_order_id' IS NOT NULL THEN (SELECT encounter_id FROM medication_orders WHERE med_order_id = (r ->> 'med_order_id')::int)
              WHEN r ->> 'surgical_case_id' IS NOT NULL THEN (SELECT encounter_id FROM surgical_cases WHERE surgical_case_id = (r ->> 'surgical_case_id')::int)
              WHEN r ->> 'claim_id' IS NOT NULL THEN (SELECT encounter_id FROM claims WHERE claim_id = (r ->> 'claim_id')::int)
              WHEN r ->> 'imaging_study_id' IS NOT NULL THEN (SELECT encounter_id FROM imaging_studies JOIN imaging_orders USING (imaging_order_id) WHERE imaging_study_id = (r ->> 'imaging_study_id')::int) END;
  END IF;
  IF e IS NOT NULL THEN SELECT patient_id INTO p FROM encounters WHERE encounter_id = e; RETURN p; END IF;
  IF r ->> 'prescription_id' IS NOT NULL THEN SELECT patient_id INTO p FROM prescriptions WHERE prescription_id = (r ->> 'prescription_id')::int; RETURN p; END IF;
  IF r ->> 'checkin_id' IS NOT NULL THEN SELECT patient_id INTO p FROM check_ins WHERE checkin_id = (r ->> 'checkin_id')::int; RETURN p; END IF;
  IF r ->> 'appointment_id' IS NOT NULL THEN SELECT patient_id INTO p FROM appointments WHERE appointment_id = (r ->> 'appointment_id')::int; END IF;
  RETURN p;
END $$;

-- Sign-ins go into the same log. A name that matches no account is not kept, because people sometimes type a password there.
CREATE FUNCTION audit_sign_in(p_action text, p_user int, p_account int, p_status text, p_reason text) RETURNS void LANGUAGE sql AS $$
  INSERT INTO audit_logs (action_type, entity_name, entity_pk, status, new_values_json, actor_user_id, actor_account_id, actor_kind, patient_id)
  SELECT p_action, CASE WHEN p_account IS NOT NULL THEN 'patient_accounts' ELSE 'users' END, coalesce(p_user, p_account), p_status, CASE WHEN p_reason IS NOT NULL THEN json_build_object('reason', p_reason)::text END,
         CASE WHEN p_status = 'Success' THEN p_user END, CASE WHEN p_status = 'Success' THEN p_account END,
         CASE WHEN p_status <> 'Success' THEN 'Visitor' WHEN p_user IS NOT NULL THEN 'Staff' ELSE 'Patient' END, (SELECT patient_id FROM patient_accounts WHERE patient_account_id = p_account)
$$;

-- Passwords and the text of messages stay out of the log.
CREATE FUNCTION audit_row() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  o jsonb := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) - '{password_hash,body}'::text[] END;
  n jsonb := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) - '{password_hash,body}'::text[] END;
  cols text;
  whole jsonb := coalesce(n, o);
  hidden boolean := TG_TABLE_NAME = 'safety_events' AND TG_OP = 'INSERT' AND n ->> 'reported_by_employee_id' IS NULL;  -- An anonymous report stays anonymous here too.
BEGIN
  IF TG_OP = 'UPDATE' THEN
    SELECT string_agg(key, ', '), jsonb_object_agg(key, o -> key), jsonb_object_agg(key, value)
    INTO cols, o, n FROM jsonb_each(n) WHERE value IS DISTINCT FROM o -> key;
    IF cols IS NULL THEN RETURN NULL; END IF;
  END IF;
  INSERT INTO audit_logs (actor_user_id, actor_account_id, actor_kind, patient_id, action_type, entity_name, entity_pk, changed_columns, old_values_json, new_values_json, status)
  VALUES (CASE WHEN NOT hidden THEN app_user() END, app_account(),
          CASE WHEN hidden AND app_user() IS NOT NULL THEN 'Anonymous' WHEN app_user() IS NOT NULL THEN 'Staff' WHEN app_account() IS NOT NULL THEN 'Patient' WHEN current_setting('app.visitor', true) = '1' THEN 'Visitor' ELSE 'System' END, audit_patient(whole), TG_OP, TG_TABLE_NAME, (CASE WHEN TG_OP = 'DELETE' THEN to_jsonb(OLD) ELSE to_jsonb(NEW) END ->> TG_ARGV[0])::int,
          left(cols, 255), o::text, n::text, 'Success');
  RETURN NULL;
END $$;

DO $$ DECLARE t text; k text; BEGIN
  FOREACH t IN ARRAY ARRAY['appointments','bed_assignments','blood_units','charges','claims','clinical_alerts','clinical_notes','diagnoses',
    'employees','encounters','imaging_orders','imaging_reports','lab_orders','lab_results','medication_administrations','medication_dispenses',
    'medication_orders','patient_accounts','patient_allergies','patient_home_medications','patient_insurance','patients','payments','payroll',
    'prescriptions','prior_authorizations','safety_events','surgical_cases','timesheets','transfusions','users','vital_signs','referrals',
    'patient_messages','patient_emergency_contacts','patient_problems','patient_addresses','procedures','discharge_notes','check_ins','surgical_checklists','claim_appeals',
    'study_enrollments','staff_schedule','rooms','user_roles'] LOOP
    SELECT a.attname INTO STRICT k FROM pg_index i JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = i.indkey[0]
    WHERE i.indrelid = t::regclass AND i.indisprimary;
    EXECUTE format('CREATE TRIGGER z_audit AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION audit_row(%L)', t, k);
  END LOOP;
END $$;

CREATE FUNCTION forbid() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION '%', TG_ARGV[0]; END $$;
CREATE TRIGGER no_change BEFORE UPDATE OR DELETE ON audit_logs FOR EACH ROW EXECUTE FUNCTION forbid('Audit log entries cannot be changed');
CREATE TRIGGER no_change BEFORE UPDATE OR DELETE ON chart_access_logs FOR EACH ROW EXECUTE FUNCTION forbid('Chart access records cannot be changed');
CREATE TRIGGER no_change BEFORE UPDATE OR DELETE ON inventory_transactions FOR EACH ROW EXECUTE FUNCTION forbid('Stock records cannot be changed. Add an adjustment instead');
CREATE TRIGGER no_change BEFORE UPDATE ON medication_dispenses FOR EACH ROW EXECUTE FUNCTION forbid('Dispensing records cannot be changed');

-- ---------- medication safety ----------
CREATE VIEW v_patient_active_medications AS
SELECT e.patient_id, 'Order' AS source, mo.med_order_id AS source_id, mo.medication_id, m.med_name, mo.dose, mo.frequency
FROM medication_orders mo JOIN encounters e USING (encounter_id) JOIN medications m USING (medication_id)
WHERE mo.status = 'Active' AND e.status = 'Open' AND e.deleted_at IS NULL AND (mo.end_datetime IS NULL OR mo.end_datetime > localtimestamp)
UNION ALL
SELECT p.patient_id, 'Prescription', p.prescription_id, p.medication_id, m.med_name, p.dose, p.frequency
FROM prescriptions p JOIN medications m USING (medication_id)
WHERE p.status = 'Active' AND (p.end_date IS NULL OR p.end_date >= current_date)
UNION ALL
SELECT h.patient_id, 'Home', h.home_medication_id, h.medication_id, m.med_name, h.dose, h.frequency
FROM patient_home_medications h JOIN medications m USING (medication_id)
WHERE h.stopped_on IS NULL OR h.stopped_on > current_date;

CREATE FUNCTION raise_alert(p_patient int, p_order int, p_rx int, p_img int, p_type text, p_key text, p_sev text, p_msg text)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  UPDATE clinical_alerts SET patient_id = p_patient, severity = p_sev, message = p_msg,
         status = CASE WHEN status = 'Resolved' THEN 'Open' ELSE status END
  WHERE alert_key = p_key AND med_order_id IS NOT DISTINCT FROM p_order
    AND prescription_id IS NOT DISTINCT FROM p_rx AND imaging_order_id IS NOT DISTINCT FROM p_img;
  IF NOT FOUND THEN
    INSERT INTO clinical_alerts (patient_id, med_order_id, prescription_id, imaging_order_id, alert_type, alert_key, severity, message)
    VALUES (p_patient, p_order, p_rx, p_img, p_type, p_key, p_sev, p_msg);
  END IF;
END $$;

-- The findings for giving one drug to one patient. Used by the triggers and by the preview before prescribing.
CREATE FUNCTION medication_findings(p_patient int, p_med int, p_order int, p_rx int)
RETURNS TABLE (alert_type text, alert_key text, severity text, message text) LANGUAGE sql STABLE AS $$
  SELECT 'Allergy', 'ALLERGY:' || pa.allergy_id, r.severity,
         concat('Patient is allergic to ', a.allergen_name, ' (', coalesce(pa.reaction, 'reaction not recorded'), '). ', m.med_name, ': ', lower(r.match_type), '.')
  FROM patient_allergies pa
  JOIN allergy_medication_rules r ON r.allergy_id = pa.allergy_id AND r.medication_id = p_med
  JOIN allergies a ON a.allergy_id = pa.allergy_id JOIN medications m ON m.medication_id = p_med
  WHERE pa.patient_id = p_patient AND pa.status = 'Active'
  UNION ALL
  SELECT 'Drug interaction', concat('DDI:', am.source, ':', am.source_id), i.severity, concat(m.med_name, ' with ', am.med_name, ': ', i.effect, '.')
  FROM v_patient_active_medications am
  JOIN drug_interactions i ON i.medication_a_id = least(am.medication_id, p_med) AND i.medication_b_id = greatest(am.medication_id, p_med)
  JOIN medications m ON m.medication_id = p_med
  WHERE am.patient_id = p_patient
  UNION ALL
  SELECT 'Duplicate drug', concat('DUP:', am.source, ':', am.source_id), 'Moderate', concat('Patient already takes ', am.med_name, ' (', lower(am.source), ').')
  FROM v_patient_active_medications am
  WHERE am.patient_id = p_patient AND am.medication_id = p_med
    AND ((am.source = 'Order' AND am.source_id IS DISTINCT FROM p_order) OR (am.source = 'Prescription' AND am.source_id IS DISTINCT FROM p_rx))
  UNION ALL
  SELECT 'Drug-gene', concat('GENE:', g.gene, ':', g.phenotype), r.severity, concat(g.gene, ' ', lower(g.phenotype), ', ', m.med_name, ': ', r.recommendation)
  FROM patient_genetic_results g
  JOIN drug_gene_rules r ON r.gene = g.gene AND r.phenotype = g.phenotype AND r.medication_id = p_med
  JOIN medications m ON m.medication_id = p_med
  WHERE g.patient_id = p_patient
$$;

CREATE FUNCTION check_medication_safety(p_order int, p_rx int) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_patient int; v_med int; f record;
BEGIN
  IF p_order IS NOT NULL THEN
    SELECT e.patient_id, mo.medication_id INTO v_patient, v_med FROM medication_orders mo JOIN encounters e USING (encounter_id) WHERE mo.med_order_id = p_order;
  ELSE
    SELECT patient_id, medication_id INTO v_patient, v_med FROM prescriptions WHERE prescription_id = p_rx;
  END IF;
  FOR f IN SELECT * FROM medication_findings(v_patient, v_med, p_order, p_rx) LOOP
    PERFORM raise_alert(v_patient, p_order, p_rx, NULL, f.alert_type, f.alert_key, f.severity, f.message);
  END LOOP;
END $$;

CREATE FUNCTION check_imaging_safety(p_patient int, p_img int) RETURNS void LANGUAGE plpgsql AS $$
DECLARE f record;
BEGIN
  FOR f IN SELECT e.patient_id, io.imaging_order_id, pa.allergy_id, pa.reaction
    FROM imaging_orders io JOIN encounters e USING (encounter_id)
    JOIN imaging_procedures p ON p.imaging_procedure_id = io.imaging_procedure_id AND p.uses_contrast
    JOIN patient_allergies pa ON pa.patient_id = e.patient_id AND pa.status = 'Active'
    JOIN allergies a ON a.allergy_id = pa.allergy_id AND a.allergen_name = 'Contrast Dye'
    WHERE io.status IN ('Ordered', 'Scheduled') AND (io.imaging_order_id = p_img OR (p_img IS NULL AND e.patient_id = p_patient))
  LOOP
    PERFORM raise_alert(f.patient_id, NULL, NULL, f.imaging_order_id, 'Contrast allergy', 'CONTRAST:' || f.allergy_id, 'Major',
      concat('Patient is allergic to contrast dye (', coalesce(f.reaction, 'reaction not recorded'), '). This scan uses contrast.'));
  END LOOP;
END $$;

CREATE FUNCTION recheck_patient(p_patient int) RETURNS void LANGUAGE plpgsql AS $$
DECLARE r record;
BEGIN
  FOR r IN SELECT source, source_id FROM v_patient_active_medications WHERE patient_id = p_patient AND source <> 'Home' LOOP
    IF r.source = 'Order' THEN PERFORM check_medication_safety(r.source_id, NULL);
    ELSE PERFORM check_medication_safety(NULL, r.source_id); END IF;
  END LOOP;
  PERFORM check_imaging_safety(p_patient, NULL);
END $$;

CREATE FUNCTION require_no_blocking_alerts(p_order int, p_rx int, p_img int) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM clinical_alerts WHERE status = 'Open' AND severity IN ('Contraindicated', 'Major')
             AND (med_order_id = p_order OR prescription_id = p_rx OR imaging_order_id = p_img)) THEN
    RAISE EXCEPTION 'Blocked by an open safety alert. A provider must review it first';
  END IF;
END $$;

CREATE FUNCTION resolve_alerts(p_patient int, VARIADIC p_keys text[]) RETURNS void LANGUAGE sql AS
$$ UPDATE clinical_alerts SET status = 'Resolved' WHERE status <> 'Resolved' AND (p_patient IS NULL OR patient_id = p_patient) AND alert_key = ANY (p_keys) $$;

CREATE FUNCTION trg_med_order() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO charges (encounter_id, charge_type, code, description, amount, charge_datetime)
    VALUES (NEW.encounter_id, 'Medication', 'MED-' || NEW.medication_id, 'Medication order charge', 50, localtimestamp);
  ELSIF OLD.medication_id <> NEW.medication_id OR (OLD.status = 'Active' AND NEW.status <> 'Active') THEN
    UPDATE clinical_alerts SET status = 'Resolved' WHERE status <> 'Resolved' AND med_order_id = NEW.med_order_id;
    PERFORM resolve_alerts(NULL, 'DDI:Order:' || NEW.med_order_id, 'DUP:Order:' || NEW.med_order_id);
  END IF;
  IF NEW.status = 'Active' AND (TG_OP = 'INSERT' OR OLD.status <> 'Active' OR OLD.medication_id <> NEW.medication_id) THEN
    PERFORM check_medication_safety(NEW.med_order_id, NULL);
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER a_safety AFTER INSERT OR UPDATE ON medication_orders FOR EACH ROW EXECUTE FUNCTION trg_med_order();

CREATE FUNCTION trg_prescription() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND (OLD.medication_id <> NEW.medication_id OR (OLD.status = 'Active' AND NEW.status IS DISTINCT FROM 'Active')) THEN
    UPDATE clinical_alerts SET status = 'Resolved' WHERE status <> 'Resolved' AND prescription_id = NEW.prescription_id;
    PERFORM resolve_alerts(NULL, 'DDI:Prescription:' || NEW.prescription_id, 'DUP:Prescription:' || NEW.prescription_id);
  END IF;
  IF NEW.status = 'Active' AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'Active' OR OLD.medication_id <> NEW.medication_id) THEN
    PERFORM check_medication_safety(NULL, NEW.prescription_id);
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER a_safety AFTER INSERT OR UPDATE ON prescriptions FOR EACH ROW EXECUTE FUNCTION trg_prescription();

CREATE FUNCTION trg_allergy() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP <> 'INSERT' THEN PERFORM resolve_alerts(OLD.patient_id, 'ALLERGY:' || OLD.allergy_id, 'CONTRAST:' || OLD.allergy_id); END IF;
  IF TG_OP <> 'DELETE' THEN PERFORM recheck_patient(NEW.patient_id); END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER a_safety AFTER INSERT OR DELETE OR UPDATE OF status, allergy_id ON patient_allergies FOR EACH ROW EXECUTE FUNCTION trg_allergy();

CREATE FUNCTION trg_home_med() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP <> 'INSERT' THEN PERFORM resolve_alerts(OLD.patient_id, 'DDI:Home:' || OLD.home_medication_id); END IF;
  IF TG_OP <> 'DELETE' THEN PERFORM recheck_patient(NEW.patient_id); END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER a_safety AFTER INSERT OR DELETE OR UPDATE OF medication_id, stopped_on ON patient_home_medications FOR EACH ROW EXECUTE FUNCTION trg_home_med();

CREATE FUNCTION trg_gene() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP <> 'INSERT' THEN PERFORM resolve_alerts(OLD.patient_id, concat('GENE:', OLD.gene, ':', OLD.phenotype)); END IF;
  IF TG_OP <> 'DELETE' THEN PERFORM recheck_patient(NEW.patient_id); END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER a_safety AFTER INSERT OR UPDATE OR DELETE ON patient_genetic_results FOR EACH ROW EXECUTE FUNCTION trg_gene();

-- ---------- giving and dispensing ----------
CREATE FUNCTION trg_dose() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE o record;
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.status = 'Given' THEN RAISE EXCEPTION 'A dose recorded as given cannot be changed'; END IF;
  IF NEW.status <> 'Given' THEN RETURN NEW; END IF;
  SELECT mo.status, mo.start_datetime, mo.end_datetime, e.status AS visit, m.requires_witness INTO o
  FROM medication_orders mo JOIN encounters e USING (encounter_id) JOIN medications m USING (medication_id) WHERE mo.med_order_id = NEW.med_order_id;
  IF o.status IS DISTINCT FROM 'Active' THEN RAISE EXCEPTION 'This medication order is not active'; END IF;
  IF o.visit IS DISTINCT FROM 'Open' THEN RAISE EXCEPTION 'This visit is closed'; END IF;
  IF NEW.administered_at < o.start_datetime OR NEW.administered_at > o.end_datetime THEN RAISE EXCEPTION 'The dose is outside the dates of the order'; END IF;
  IF o.requires_witness AND NEW.witness_employee_id IS NULL THEN RAISE EXCEPTION 'A second person must check this medication'; END IF;
  PERFORM require_no_blocking_alerts(NEW.med_order_id, NULL, NULL);
  RETURN NEW;
END $$;
CREATE TRIGGER a_dose BEFORE INSERT OR UPDATE ON medication_administrations FOR EACH ROW EXECUTE FUNCTION trg_dose();

CREATE FUNCTION trg_dispense() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_med int; v_status text; v_refills int; v_fills int;
BEGIN
  IF NEW.med_order_id IS NOT NULL THEN
    SELECT medication_id, status INTO v_med, v_status FROM medication_orders WHERE med_order_id = NEW.med_order_id;
    NEW.refill_number := 0;
  ELSE
    SELECT medication_id, CASE WHEN end_date < NEW.dispensed_at::date THEN 'Expired' ELSE status END, coalesce(refills, 0)
    INTO v_med, v_status, v_refills FROM prescriptions WHERE prescription_id = NEW.prescription_id FOR UPDATE;
    SELECT count(*) INTO v_fills FROM medication_dispenses WHERE prescription_id = NEW.prescription_id;
    IF v_fills > v_refills THEN RAISE EXCEPTION 'This prescription has no refills left'; END IF;
    NEW.refill_number := v_fills;
  END IF;
  IF v_status IS DISTINCT FROM 'Active' THEN RAISE EXCEPTION 'This order or prescription is not active'; END IF;
  IF NEW.stock_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM inventory_stock s JOIN inventory_items i USING (item_id) WHERE s.stock_id = NEW.stock_id AND i.medication_id = v_med) THEN
    RAISE EXCEPTION 'This stock is a different medication';
  END IF;
  PERFORM require_no_blocking_alerts(NEW.med_order_id, NEW.prescription_id, NULL);
  RETURN NEW;
END $$;
CREATE TRIGGER a_check BEFORE INSERT ON medication_dispenses FOR EACH ROW EXECUTE FUNCTION trg_dispense();

CREATE FUNCTION trg_dispense_stock() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.stock_id IS NOT NULL THEN
    INSERT INTO inventory_transactions (stock_id, transaction_type, quantity_change, dispense_id, performed_by_employee_id, performed_at)
    VALUES (NEW.stock_id, 'Dispense', -NEW.quantity, NEW.dispense_id, NEW.dispensed_by_employee_id, NEW.dispensed_at);
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER a_stock AFTER INSERT ON medication_dispenses FOR EACH ROW EXECUTE FUNCTION trg_dispense_stock();

CREATE FUNCTION trg_stock_move() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE s record;
BEGIN
  SELECT * INTO s FROM inventory_stock WHERE stock_id = NEW.stock_id FOR UPDATE;
  IF s.quantity_on_hand + NEW.quantity_change < 0 THEN RAISE EXCEPTION 'Not enough stock'; END IF;
  IF NEW.transaction_type IN ('Use', 'Dispense') AND s.expiration_date < NEW.performed_at::date THEN RAISE EXCEPTION 'This lot has expired'; END IF;
  UPDATE inventory_stock SET quantity_on_hand = quantity_on_hand + NEW.quantity_change WHERE stock_id = NEW.stock_id;
  RETURN NEW;
END $$;
CREATE TRIGGER a_move BEFORE INSERT ON inventory_transactions FOR EACH ROW EXECUTE FUNCTION trg_stock_move();

CREATE FUNCTION receive_purchase_item(p_item int, p_qty int, p_lot text, p_expires date, p_employee int) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v record; v_stock int; v_exp date;
BEGIN
  IF coalesce(p_qty, 0) <= 0 THEN RAISE EXCEPTION 'The quantity must be more than zero'; END IF;
  SELECT i.purchase_order_id, i.item_id, o.facility_id, o.status, i.quantity_ordered - i.quantity_received AS missing INTO v
  FROM purchase_order_items i JOIN purchase_orders o USING (purchase_order_id) WHERE i.po_item_id = p_item FOR UPDATE;
  IF v.status IS NULL OR v.status NOT IN ('Ordered', 'Partly Received') THEN RAISE EXCEPTION 'This purchase order is not waiting for goods'; END IF;
  IF p_qty > v.missing THEN RAISE EXCEPTION 'Only % more are on order', v.missing; END IF;
  UPDATE purchase_order_items SET quantity_received = quantity_received + p_qty WHERE po_item_id = p_item;
  INSERT INTO inventory_stock (facility_id, item_id, lot_number, expiration_date) VALUES (v.facility_id, v.item_id, coalesce(nullif(p_lot, ''), 'NONE'), p_expires)
  ON CONFLICT (facility_id, item_id, lot_number) DO UPDATE SET lot_number = excluded.lot_number RETURNING stock_id, expiration_date INTO v_stock, v_exp;
  IF v_exp IS DISTINCT FROM p_expires THEN RAISE EXCEPTION 'This lot is already in stock with a different expiration date'; END IF;
  INSERT INTO inventory_transactions (stock_id, transaction_type, quantity_change, po_item_id, performed_by_employee_id)
  VALUES (v_stock, 'Receipt', p_qty, p_item, p_employee);
  UPDATE purchase_orders SET status = CASE WHEN EXISTS (SELECT 1 FROM purchase_order_items WHERE purchase_order_id = v.purchase_order_id AND quantity_received < quantity_ordered)
    THEN 'Partly Received' ELSE 'Received' END WHERE purchase_order_id = v.purchase_order_id;
END $$;

-- ---------- imaging and labs ----------
CREATE FUNCTION trg_imaging_order() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.status <> 'Cancelled' AND NEW.status = 'Cancelled' THEN
    UPDATE clinical_alerts SET status = 'Resolved' WHERE status <> 'Resolved' AND imaging_order_id = NEW.imaging_order_id;
  ELSIF TG_OP = 'INSERT' THEN PERFORM check_imaging_safety(NULL, NEW.imaging_order_id); END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER a_safety AFTER INSERT OR UPDATE ON imaging_orders FOR EACH ROW EXECUTE FUNCTION trg_imaging_order();

CREATE FUNCTION trg_study() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF (SELECT status FROM imaging_orders WHERE imaging_order_id = NEW.imaging_order_id) = 'Cancelled' THEN RAISE EXCEPTION 'This imaging order was cancelled'; END IF;
  PERFORM require_no_blocking_alerts(NULL, NULL, NEW.imaging_order_id);
  UPDATE imaging_orders SET status = 'Completed' WHERE imaging_order_id = NEW.imaging_order_id;
  RETURN NEW;
END $$;
CREATE TRIGGER a_check BEFORE INSERT ON imaging_studies FOR EACH ROW EXECUTE FUNCTION trg_study();

CREATE FUNCTION trg_lab_charge() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO charges (encounter_id, charge_type, code, description, amount, charge_datetime)
  SELECT encounter_id, 'Lab', 'LAB-' || NEW.lab_test_id, 'Lab result charge', 75, localtimestamp FROM lab_orders WHERE lab_order_id = NEW.lab_order_id;
  RETURN NULL;
END $$;
CREATE TRIGGER a_charge AFTER INSERT ON lab_results FOR EACH ROW EXECUTE FUNCTION trg_lab_charge();

CREATE FUNCTION trg_procedure_charge() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO charges (encounter_id, charge_type, code, description, amount, charge_datetime)
  VALUES (NEW.encounter_id, 'Procedure', NEW.cpt_code, NEW.description, 200, localtimestamp);
  RETURN NULL;
END $$;
CREATE TRIGGER a_charge AFTER INSERT ON procedures FOR EACH ROW EXECUTE FUNCTION trg_procedure_charge();

-- ---------- visits, rooms and beds ----------
CREATE FUNCTION refresh_room(p_room int) RETURNS void LANGUAGE sql AS $$
  UPDATE rooms SET status = CASE WHEN EXISTS (SELECT 1 FROM encounters WHERE room_id = p_room AND status = 'Open' AND deleted_at IS NULL) THEN 'Occupied' ELSE 'Available' END
  WHERE room_id = p_room AND status IS DISTINCT FROM 'Maintenance'
$$;

CREATE FUNCTION trg_encounter_before() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.status = 'Closed' AND OLD.status <> 'Closed' AND NEW.discharge_datetime IS NULL THEN NEW.discharge_datetime := localtimestamp; END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER a_close BEFORE UPDATE ON encounters FOR EACH ROW EXECUTE FUNCTION trg_encounter_before();

CREATE FUNCTION trg_encounter_after() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.encounter_type = 'Inpatient' THEN
      INSERT INTO charges (encounter_id, charge_type, code, description, amount, charge_datetime)
      VALUES (NEW.encounter_id, 'Room', 'ROOM-INPATIENT', 'Initial inpatient room charge', 500, localtimestamp);
    END IF;
  ELSE
    IF OLD.room_id IS NOT NULL THEN PERFORM refresh_room(OLD.room_id); END IF;
    IF (NEW.status = 'Closed' AND OLD.status IS DISTINCT FROM 'Closed') OR (NEW.deleted_at IS NOT NULL AND OLD.deleted_at IS NULL) THEN
      UPDATE bed_assignments SET released_at = greatest(assigned_at, coalesce(NEW.discharge_datetime, localtimestamp))
      WHERE encounter_id = NEW.encounter_id AND released_at IS NULL;
      UPDATE medication_orders SET status = 'Completed', end_datetime = coalesce(end_datetime, greatest(start_datetime, localtimestamp))
      WHERE encounter_id = NEW.encounter_id AND status = 'Active';
    END IF;
  END IF;
  IF NEW.room_id IS NOT NULL THEN PERFORM refresh_room(NEW.room_id); END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER a_room AFTER INSERT OR UPDATE ON encounters FOR EACH ROW EXECUTE FUNCTION trg_encounter_after();

CREATE FUNCTION trg_bed() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.released_at IS NULL AND (NEW.released_at IS NOT NULL OR OLD.bed_id <> NEW.bed_id) THEN
    UPDATE beds SET status = 'Available' WHERE bed_id = OLD.bed_id AND status = 'Occupied';
  END IF;
  IF NEW.released_at IS NULL THEN UPDATE beds SET status = 'Occupied' WHERE bed_id = NEW.bed_id; END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER a_bed AFTER INSERT OR UPDATE ON bed_assignments FOR EACH ROW EXECUTE FUNCTION trg_bed();

CREATE FUNCTION assign_bed(p_encounter int, p_bed int, p_reason text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_status text; v_bed record;
BEGIN
  SELECT status INTO v_status FROM encounters WHERE encounter_id = p_encounter AND deleted_at IS NULL FOR UPDATE;
  IF v_status IS DISTINCT FROM 'Open' THEN RAISE EXCEPTION 'No open visit with this ID'; END IF;
  SELECT b.status, b.room_id, r.status AS room_status INTO v_bed FROM beds b JOIN rooms r USING (room_id) WHERE b.bed_id = p_bed AND b.deleted_at IS NULL FOR UPDATE OF b;
  IF v_bed.status IS DISTINCT FROM 'Available' THEN RAISE EXCEPTION 'This bed is not available'; END IF;
  IF v_bed.room_status = 'Maintenance' THEN RAISE EXCEPTION 'This room is under maintenance'; END IF;
  UPDATE bed_assignments SET released_at = greatest(assigned_at, localtimestamp(0)) WHERE encounter_id = p_encounter AND released_at IS NULL;
  INSERT INTO bed_assignments (encounter_id, bed_id, assigned_at, assigned_by_user_id, move_reason)
  VALUES (p_encounter, p_bed, localtimestamp(0), app_user(), nullif(p_reason, ''));
  UPDATE encounters SET room_id = v_bed.room_id WHERE encounter_id = p_encounter;
END $$;

-- A walk-in has no appointment, so p_provider is the doctor who takes the patient.
CREATE FUNCTION start_visit(p_checkin int, p_type text, p_room int, p_provider int DEFAULT NULL) RETURNS int LANGUAGE plpgsql AS $$
DECLARE v record; v_id int;
BEGIN
  SELECT c.patient_id, c.status, coalesce(a.provider_id, p_provider) AS provider_id, coalesce(a.department_id, c.department_id) AS department_id, a.appointment_id INTO v
  FROM check_ins c LEFT JOIN appointments a USING (appointment_id) WHERE c.checkin_id = p_checkin FOR UPDATE OF c;
  IF NOT FOUND THEN RAISE EXCEPTION 'No check-in with this ID'; END IF;
  IF v.status = 'Left' THEN RAISE EXCEPTION 'This patient has left'; END IF;
  IF EXISTS (SELECT 1 FROM encounters WHERE checkin_id = p_checkin AND deleted_at IS NULL) THEN RAISE EXCEPTION 'This check-in already has a visit'; END IF;
  IF p_room IS NOT NULL AND (SELECT status FROM rooms WHERE room_id = p_room FOR UPDATE) IS DISTINCT FROM 'Available' THEN RAISE EXCEPTION 'This room is not available'; END IF;
  INSERT INTO encounters (patient_id, department_id, attending_provider_id, room_id, checkin_id, encounter_type, admit_datetime, status)
  VALUES (v.patient_id, v.department_id, v.provider_id, p_room, p_checkin, p_type, localtimestamp, 'Open') RETURNING encounter_id INTO v_id;
  UPDATE appointments SET status = 'Completed' WHERE appointment_id = v.appointment_id;
  -- What the nurse measured in the waiting room becomes part of the visit.
  UPDATE vital_signs SET encounter_id = v_id WHERE checkin_id = p_checkin AND encounter_id IS NULL;
  RETURN v_id;
END $$;

-- New for the app: a provider cannot have two bookings at the same time.
CREATE FUNCTION book_appointment(p_patient int, p_provider int, p_at timestamp, p_minutes int) RETURNS int LANGUAGE plpgsql AS $$
DECLARE v_id int; v_dep int;
BEGIN
  IF p_at < localtimestamp THEN RAISE EXCEPTION 'Choose a time in the future'; END IF;
  SELECT e.department_id INTO v_dep FROM providers p JOIN employees e USING (employee_id) WHERE p.provider_id = p_provider AND p.is_active FOR UPDATE OF p;
  IF NOT FOUND THEN RAISE EXCEPTION 'This provider is not taking appointments'; END IF;
  IF EXISTS (SELECT 1 FROM appointments WHERE provider_id = p_provider AND status = 'Scheduled'
             AND appt_datetime < p_at + make_interval(mins => p_minutes) AND appt_datetime + make_interval(mins => duration_minutes) > p_at) THEN
    RAISE EXCEPTION 'That time was just taken. Choose another time';
  END IF;
  IF EXISTS (SELECT 1 FROM appointments WHERE patient_id = p_patient AND status = 'Scheduled'
             AND appt_datetime < p_at + make_interval(mins => p_minutes) AND appt_datetime + make_interval(mins => duration_minutes) > p_at) THEN
    RAISE EXCEPTION 'The patient already has an appointment at this time';
  END IF;
  INSERT INTO appointments (patient_id, provider_id, department_id, appt_datetime, duration_minutes, status)
  VALUES (p_patient, p_provider, v_dep, p_at, p_minutes, 'Scheduled') RETURNING appointment_id INTO v_id;
  RETURN v_id;
END $$;

-- ---------- surgery and blood ----------
CREATE FUNCTION trg_surgery() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE r record; k record;
BEGIN
  IF TG_OP = 'INSERT' AND NEW.status IN ('In Progress', 'Completed') THEN RAISE EXCEPTION 'Book the surgery first, then complete its safety checklist'; END IF;
  IF NEW.status <> 'Cancelled' AND (TG_OP = 'INSERT' OR (OLD.room_id, OLD.primary_surgeon_id, OLD.scheduled_start, OLD.scheduled_end) IS DISTINCT FROM (NEW.room_id, NEW.primary_surgeon_id, NEW.scheduled_start, NEW.scheduled_end)) THEN
    SELECT room_type, status INTO r FROM rooms WHERE room_id = NEW.room_id FOR UPDATE;
    IF r.room_type IS DISTINCT FROM 'OR' THEN RAISE EXCEPTION 'Surgery can only be booked in an operating room'; END IF;
    IF r.status = 'Maintenance' THEN RAISE EXCEPTION 'This operating room is under maintenance'; END IF;
    PERFORM 1 FROM providers WHERE provider_id = NEW.primary_surgeon_id FOR UPDATE;
    IF EXISTS (SELECT 1 FROM surgical_cases WHERE room_id = NEW.room_id AND status <> 'Cancelled' AND surgical_case_id IS DISTINCT FROM NEW.surgical_case_id
               AND scheduled_start < NEW.scheduled_end AND scheduled_end > NEW.scheduled_start) THEN RAISE EXCEPTION 'The operating room is already booked at this time'; END IF;
    IF EXISTS (SELECT 1 FROM surgical_cases WHERE primary_surgeon_id = NEW.primary_surgeon_id AND status <> 'Cancelled' AND surgical_case_id IS DISTINCT FROM NEW.surgical_case_id
               AND scheduled_start < NEW.scheduled_end AND scheduled_end > NEW.scheduled_start) THEN RAISE EXCEPTION 'The surgeon is already booked at this time'; END IF;
  END IF;
  IF TG_OP = 'UPDATE' AND OLD.status <> NEW.status THEN
    SELECT time_out_at, sign_out_at INTO k FROM surgical_checklists WHERE surgical_case_id = NEW.surgical_case_id;
    IF NEW.status IN ('In Progress', 'Completed') AND k.time_out_at IS NULL THEN RAISE EXCEPTION 'The surgical time-out must be recorded first'; END IF;
    IF NEW.status = 'Completed' AND k.sign_out_at IS NULL THEN RAISE EXCEPTION 'The surgical sign-out must be recorded first'; END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER a_check BEFORE INSERT OR UPDATE ON surgical_cases FOR EACH ROW EXECUTE FUNCTION trg_surgery();

CREATE FUNCTION blood_compatible(comp text, d_abo text, d_rh text, p_abo text, p_rh text) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE comp
    WHEN 'Red cells' THEN (d_abo = 'O' OR p_abo = 'AB' OR d_abo = p_abo) AND (d_rh = 'Negative' OR p_rh = 'Positive')
    WHEN 'Plasma' THEN d_abo = 'AB' OR p_abo = 'O' OR d_abo = p_abo
    WHEN 'Platelets' THEN d_rh = 'Negative' OR p_rh = 'Positive'
    ELSE false END
$$;

CREATE FUNCTION trg_transfusion() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE u record; t record;
BEGIN
  SELECT * INTO u FROM blood_units WHERE blood_unit_id = NEW.blood_unit_id FOR UPDATE;
  SELECT b.abo_group, b.rh_factor INTO t FROM encounters e JOIN patient_blood_types b USING (patient_id) WHERE e.encounter_id = NEW.encounter_id;
  IF u.status IS DISTINCT FROM 'Available' THEN RAISE EXCEPTION 'This blood unit is not available'; END IF;
  IF u.expires_at <= NEW.started_at THEN RAISE EXCEPTION 'This blood unit has expired'; END IF;
  IF u.component = 'Red cells' AND NEW.crossmatch_result = 'Not required' THEN RAISE EXCEPTION 'Red cells need a crossmatch or an emergency release'; END IF;
  IF t.abo_group IS NULL THEN
    IF NEW.crossmatch_result <> 'Emergency release' OR NOT ((u.component = 'Red cells' AND u.abo_group = 'O' AND u.rh_factor = 'Negative') OR (u.component = 'Plasma' AND u.abo_group = 'AB')) THEN
      RAISE EXCEPTION 'The patient has no confirmed blood type';
    END IF;
  ELSIF NOT blood_compatible(u.component, u.abo_group, u.rh_factor, t.abo_group, t.rh_factor) THEN RAISE EXCEPTION 'This blood is not compatible with the patient'; END IF;
  UPDATE blood_units SET status = 'Transfused' WHERE blood_unit_id = NEW.blood_unit_id;
  RETURN NEW;
END $$;
CREATE TRIGGER a_check BEFORE INSERT ON transfusions FOR EACH ROW EXECUTE FUNCTION trg_transfusion();

CREATE FUNCTION trg_enroll() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE s record;
BEGIN
  SELECT * INTO s FROM research_studies WHERE study_id = NEW.study_id FOR UPDATE;
  IF s.status IS DISTINCT FROM 'Recruiting' THEN RAISE EXCEPTION 'This study is not recruiting'; END IF;
  IF NEW.enrolled_on NOT BETWEEN s.irb_approved_on AND s.irb_expires_on THEN RAISE EXCEPTION 'The study has no ethics approval on this date'; END IF;
  IF (SELECT count(*) FROM study_enrollments WHERE study_id = NEW.study_id AND status <> 'Withdrawn') >= s.target_enrollment THEN RAISE EXCEPTION 'This study is full'; END IF;
  IF NOT EXISTS (SELECT 1 FROM patient_consents WHERE consent_id = NEW.consent_id AND patient_id = NEW.patient_id AND consent_type = 'Research' AND NOT is_withdrawn AND consented_at::date <= NEW.enrolled_on) THEN
    RAISE EXCEPTION 'The patient has no valid research consent';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER a_check BEFORE INSERT ON study_enrollments FOR EACH ROW EXECUTE FUNCTION trg_enroll();

-- ---------- billing ----------
CREATE FUNCTION contract_price(p_ins int, p_code text, p_date date) RETURNS numeric LANGUAGE sql STABLE AS $$
  SELECT i.price FROM fee_schedules s JOIN fee_schedule_items i USING (fee_schedule_id)
  WHERE s.insurance_id = p_ins AND i.code = p_code AND s.effective_from <= p_date AND (s.effective_to IS NULL OR s.effective_to >= p_date)
  ORDER BY s.effective_from DESC, s.fee_schedule_id DESC LIMIT 1
$$;

CREATE FUNCTION submit_claim(p_encounter int, p_ins int) RETURNS int LANGUAGE plpgsql AS $$
DECLARE v_patient int; v_ins int; v_total numeric; v_id int;
BEGIN
  SELECT patient_id INTO v_patient FROM encounters WHERE encounter_id = p_encounter AND deleted_at IS NULL FOR UPDATE;
  IF v_patient IS NULL THEN RAISE EXCEPTION 'No visit with this ID'; END IF;
  IF EXISTS (SELECT 1 FROM claims WHERE encounter_id = p_encounter AND claim_status NOT IN ('Denied', 'Closed')) THEN RAISE EXCEPTION 'This visit already has an active claim'; END IF;
  SELECT insurance_id INTO v_ins FROM patient_insurance
  WHERE patient_id = v_patient AND deleted_at IS NULL AND (effective_date IS NULL OR effective_date <= current_date)
    AND (expiration_date IS NULL OR expiration_date >= current_date) AND (p_ins IS NULL OR insurance_id = p_ins)
  ORDER BY is_primary DESC, patient_insurance_id LIMIT 1;
  IF v_ins IS NULL THEN RAISE EXCEPTION 'The patient has no matching active insurance'; END IF;
  SELECT sum(amount) INTO v_total FROM charges WHERE encounter_id = p_encounter;
  IF coalesce(v_total, 0) <= 0 THEN RAISE EXCEPTION 'This visit has no charges to claim'; END IF;
  INSERT INTO claims (encounter_id, insurance_id, claim_status, total_amount, submitted_datetime) VALUES (p_encounter, v_ins, 'Submitted', v_total, localtimestamp) RETURNING claim_id INTO v_id;
  INSERT INTO claim_insurances (claim_id, insurance_id, sequence, billed_amount, status) VALUES (v_id, v_ins, 1, v_total, 'Submitted');
  INSERT INTO claim_lines (claim_id, line_number, charge_id, code, description, service_date, billed_amount, expected_amount)
  SELECT v_id, row_number() OVER (ORDER BY charge_id), charge_id, code, description, charge_datetime::date, amount, contract_price(v_ins, code, charge_datetime::date)
  FROM charges WHERE encounter_id = p_encounter;
  RETURN v_id;
END $$;

CREATE VIEW v_claim_balance AS
SELECT c.claim_id, c.encounter_id, e.patient_id, c.insurance_id, c.claim_status, c.total_amount, c.submitted_datetime, c.reviewed_at, c.denial_code, c.denial_reason,
       e.encounter_type, e.admit_datetime,
       coalesce(p.insurance_paid, 0) AS insurance_paid, coalesce(p.patient_paid, 0) AS patient_paid,
       greatest(c.total_amount - coalesce(p.insurance_paid, 0) - coalesce(p.patient_paid, 0), 0) AS balance,
       -- The patient only owes once the insurer has decided.
       CASE WHEN c.claim_status IN ('Paid', 'Partially Paid', 'Denied') THEN greatest(c.total_amount - coalesce(p.insurance_paid, 0) - coalesce(p.patient_paid, 0), 0) ELSE 0 END AS patient_owes
FROM claims c JOIN encounters e USING (encounter_id)
LEFT JOIN (SELECT claim_id, sum(amount) FILTER (WHERE payment_source = 'Insurance') AS insurance_paid, sum(amount) FILTER (WHERE payment_source = 'Patient') AS patient_paid
           FROM payments WHERE payment_status = 'Completed' GROUP BY claim_id) p USING (claim_id);

CREATE FUNCTION decide_claim(p_claim int, p_paid numeric, p_code text, p_reason text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE c record; v_status text;
BEGIN
  SELECT cl.*, e.patient_id INTO c FROM claims cl JOIN encounters e USING (encounter_id) WHERE claim_id = p_claim FOR UPDATE OF cl;
  IF c.claim_status NOT IN ('Submitted', 'In Review', 'Accepted', 'Appealed') THEN RAISE EXCEPTION 'The insurer has already decided this claim'; END IF;
  IF p_paid < 0 OR p_paid > c.total_amount THEN RAISE EXCEPTION 'The amount must be between 0 and the claim total'; END IF;
  v_status := CASE WHEN p_paid = 0 THEN 'Denied' WHEN p_paid < c.total_amount THEN 'Partially Paid' ELSE 'Paid' END;
  IF v_status = 'Denied' AND coalesce(p_reason, '') = '' THEN RAISE EXCEPTION 'Enter the reason for the denial'; END IF;
  UPDATE payments SET payment_status = 'Voided' WHERE claim_id = p_claim AND payment_source = 'Insurance' AND payment_status IN ('Pending', 'Completed');
  IF p_paid > 0 THEN
    INSERT INTO payments (claim_id, patient_id, payment_method, amount, payment_status, payment_source, transaction_reference, payment_datetime)
    VALUES (p_claim, c.patient_id, 'Insurance Transfer', p_paid, 'Completed', 'Insurance', 'INS-' || p_claim || '-' || to_char(clock_timestamp(), 'YYMMDDHH24MISSMS'), localtimestamp);
  END IF;
  UPDATE claims SET claim_status = v_status, reviewed_at = localtimestamp,
    denial_code = CASE WHEN v_status = 'Denied' THEN coalesce(nullif(p_code, ''), 'OTHER') END, denial_reason = CASE WHEN v_status = 'Denied' THEN p_reason END WHERE claim_id = p_claim;
  UPDATE claim_insurances SET paid_amount = p_paid, status = CASE v_status WHEN 'Partially Paid' THEN 'Adjusted' ELSE v_status END WHERE claim_id = p_claim AND sequence = 1;
END $$;

-- A pretend payment. No card details are collected and no money moves.
CREATE FUNCTION pay_bill(p_claim int, p_patient int, p_amount numeric, p_method text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_owes numeric; v_ref text;
BEGIN
  PERFORM 1 FROM claims WHERE claim_id = p_claim FOR UPDATE;
  SELECT patient_owes INTO v_owes FROM v_claim_balance WHERE claim_id = p_claim AND patient_id = p_patient;
  IF v_owes IS NULL THEN RAISE EXCEPTION 'No bill with this number'; END IF;
  IF v_owes = 0 THEN RAISE EXCEPTION 'Nothing is owed on this bill'; END IF;
  IF p_amount <= 0 OR p_amount > v_owes THEN RAISE EXCEPTION 'Enter an amount up to %', to_char(v_owes, 'FM$999,990.00'); END IF;
  v_ref := 'DEMO-' || p_claim || '-' || to_char(clock_timestamp(), 'YYMMDDHH24MISSMS');
  INSERT INTO payments (claim_id, patient_id, payment_method, amount, payment_status, payment_source, transaction_reference, notes, payment_datetime)
  VALUES (p_claim, p_patient, p_method, p_amount, 'Completed', 'Patient', v_ref, 'Simulated payment', localtimestamp);
  RETURN v_ref;
END $$;

-- ---------- payroll ----------
CREATE FUNCTION generate_payroll(p_ref text, p_from date, p_to date, p_type text) RETURNS int LANGUAGE plpgsql AS $$
DECLARE v_id int;
BEGIN
  IF p_from IS NULL OR p_to IS NULL OR p_from > p_to THEN RAISE EXCEPTION 'The pay period dates are not valid'; END IF;
  IF p_type NOT IN ('Weekly', 'Biweekly', 'Monthly') THEN RAISE EXCEPTION 'Pay type must be Weekly, Biweekly or Monthly'; END IF;
  LOCK TABLE payroll IN SHARE ROW EXCLUSIVE MODE;
  IF EXISTS (SELECT 1 FROM payroll WHERE status NOT IN ('Void', 'Cancelled') AND pay_type <> 'Adjustment' AND date_from <= p_to AND date_to >= p_from) THEN
    RAISE EXCEPTION 'A payroll run already covers these dates';
  END IF;
  INSERT INTO payroll (ref_no, date_from, date_to, pay_type, status) VALUES (p_ref, p_from, p_to, p_type, 'Draft') RETURNING payroll_id INTO v_id;
  INSERT INTO payroll_items (payroll_id, employee_id, present_days, absent_days, late_minutes, base_salary)
  SELECT v_id, e.employee_id, coalesce(t.days, 0), coalesce(ab.days, 0), coalesce(t.late, 0),
         round(CASE WHEN e.pay_type = 'Salary' THEN coalesce(e.base_salary, 0) ELSE coalesce(e.pay_rate, 0) * coalesce(t.paid, 0) / 60 END, 2)
  FROM employees e
  LEFT JOIN (SELECT ts.employee_id, count(DISTINCT ts.work_date) AS days, sum(coalesce(ts.regular_minutes, 0) + 1.5 * coalesce(ts.overtime_minutes, 0)) AS paid,
                    sum(greatest(coalesce(floor(extract(epoch FROM ts.clock_in - (ss.shift_date + s.start_time)) / 60), 0), 0))::int AS late
             FROM timesheets ts LEFT JOIN staff_schedule ss ON ss.schedule_id = ts.schedule_id AND ss.employee_id = ts.employee_id AND ss.shift_date = ts.work_date
             LEFT JOIN shifts s USING (shift_id)
             WHERE ts.approval_status = 'Approved' AND ts.work_date BETWEEN p_from AND p_to GROUP BY 1) t USING (employee_id)
  LEFT JOIN (SELECT employee_id, count(DISTINCT shift_date) AS days FROM staff_schedule WHERE status = 'NoShow' AND shift_date BETWEEN p_from AND p_to GROUP BY 1) ab USING (employee_id)
  WHERE e.status = 'Active' AND e.hire_date <= p_to;
  INSERT INTO payroll_item_allowances (payroll_id, employee_id, allowance_id, amount)
  SELECT v_id, pi.employee_id, a.allowance_id, round(CASE WHEN a.calc_type = 'Percentage' THEN pi.base_salary * a.amount / 100 ELSE a.amount END, 2)
  FROM payroll_items pi JOIN employee_allowances a USING (employee_id) WHERE pi.payroll_id = v_id AND a.effective_date <= p_to;
  INSERT INTO payroll_item_deductions (payroll_id, employee_id, deduction_id, amount)
  SELECT v_id, pi.employee_id, d.deduction_id, round(CASE WHEN d.calc_type = 'Percentage' THEN pi.base_salary * d.amount / 100 ELSE d.amount END, 2)
  FROM payroll_items pi JOIN employee_deductions d USING (employee_id) WHERE pi.payroll_id = v_id AND d.effective_date <= p_to;
  UPDATE payroll_items pi SET allowances_total = x.a, deductions_total = x.d, net_pay = pi.base_salary + x.a - x.d
  FROM (SELECT i.employee_id,
               coalesce((SELECT sum(amount) FROM payroll_item_allowances a WHERE a.payroll_id = v_id AND a.employee_id = i.employee_id), 0) AS a,
               coalesce((SELECT sum(amount) FROM payroll_item_deductions d WHERE d.payroll_id = v_id AND d.employee_id = i.employee_id), 0) AS d
        FROM payroll_items i WHERE i.payroll_id = v_id) x
  WHERE pi.payroll_id = v_id AND pi.employee_id = x.employee_id;
  RETURN v_id;
END $$;

-- ---------- names used across the app ----------
CREATE VIEW v_provider AS
SELECT p.provider_id, p.employee_id, p.specialty, p.is_active, e.department_id, concat(e.first_name, ' ', e.last_name) AS provider_name
FROM providers p JOIN employees e USING (employee_id);
