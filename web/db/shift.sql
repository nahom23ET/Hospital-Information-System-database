-- Moves the sample activity so the demo always looks like "today".
-- The original visits run through early April 2026, with future bookings from April 10.
DO $$
DECLARE
  spring int := current_date - DATE '2026-04-10';
  winter int := current_date - DATE '2026-12-30';
  c record;
  is_date boolean;
  expr text;
  may_be_future boolean;
BEGIN
  FOR c IN
    SELECT table_name t, column_name col, data_type dt FROM information_schema.columns
    WHERE table_schema = 'his' AND data_type IN ('date', 'timestamp without time zone')
      AND column_name NOT IN ('dob', 'hire_date', 'issue_date', 'license_expiration', 'lot_expiration', 'administered_on',
                              'effective_date', 'effective_from', 'effective_to', 'implanted_on', 'credentialed_until')
  LOOP
    is_date := c.dt = 'date';
    IF c.t IN ('inventory_stock', 'blood_units', 'employee_licenses', 'research_studies') THEN
      EXECUTE format('UPDATE %I SET %2$I = %2$I + %3$L::interval WHERE %2$I IS NOT NULL', c.t, c.col, winter || ' days');
      CONTINUE;
    END IF;
    may_be_future := c.col IN ('appt_datetime', 'shift_date', 'follow_up_date', 'scheduled_start', 'scheduled_end', 'scheduled_on',
                               'scheduled_at', 'end_date', 'end_datetime', 'expires_at', 'target_date', 'date_from', 'date_to',
                               'valid_to', 'earliest_date', 'latest_date');
    expr := format('CASE WHEN %1$I >= DATE ''2026-12-01'' THEN %1$I + %2$L::interval ELSE %1$I + %3$L::interval END',
                   c.col, winter || ' days', spring || ' days');
    IF NOT may_be_future THEN
      expr := format('LEAST(%s, localtimestamp(0))', expr);
    END IF;
    EXECUTE format('UPDATE %I SET %I = (%s)%s WHERE %I >= DATE ''2026-03-15'' AND %I < DATE ''2027-04-01''',
                   c.t, c.col, expr, CASE WHEN is_date THEN '::date' ELSE '' END, c.col, c.col);
  END LOOP;
END $$;

-- The room charges carry the day the sample file was made. Use the day of the visit instead.
UPDATE charges c SET charge_datetime = e.admit_datetime FROM encounters e WHERE e.encounter_id = c.encounter_id;
UPDATE clinical_alerts SET reviewed_at = GREATEST(reviewed_at, created_at) WHERE reviewed_at IS NOT NULL;
UPDATE medication_orders mo SET end_datetime = NULL
FROM encounters e WHERE e.encounter_id = mo.encounter_id AND e.status = 'Open' AND mo.status = 'Active';
