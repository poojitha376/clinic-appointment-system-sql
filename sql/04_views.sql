-- =====================================================================
-- Clinic Appointment & Patient Records System — Reporting Views
-- =====================================================================
SET search_path TO clinic;

-- ---------------------------------------------------------------------
-- Today's schedule per doctor
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_daily_schedule AS
SELECT
    a.appointment_id,
    doc.doctor_id,
    doc.first_name || ' ' || doc.last_name AS doctor_name,
    dept.department_name,
    p.patient_id,
    p.first_name || ' ' || p.last_name     AS patient_name,
    r.room_number,
    lower(a.appointment_time)              AS starts_at,
    upper(a.appointment_time)              AS ends_at,
    a.status,
    a.reason
FROM appointments a
JOIN doctors doc      ON doc.doctor_id = a.doctor_id
JOIN departments dept ON dept.department_id = doc.department_id
JOIN patients p       ON p.patient_id = a.patient_id
LEFT JOIN rooms r     ON r.room_id = a.room_id
WHERE lower(a.appointment_time)::date = CURRENT_DATE
ORDER BY doc.doctor_id, starts_at;

-- ---------------------------------------------------------------------
-- Department workload — appointment volume and no-show rate
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_department_workload AS
SELECT
    dept.department_name,
    COUNT(*)                                                          AS total_appointments,
    COUNT(*) FILTER (WHERE a.status = 'completed')                    AS completed,
    COUNT(*) FILTER (WHERE a.status = 'cancelled')                    AS cancelled,
    COUNT(*) FILTER (WHERE a.status = 'no_show')                      AS no_shows,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE a.status = 'no_show') / NULLIF(COUNT(*), 0), 2
    ) AS no_show_rate_pct
FROM appointments a
JOIN doctors doc      ON doc.doctor_id = a.doctor_id
JOIN departments dept ON dept.department_id = doc.department_id
GROUP BY dept.department_name
ORDER BY total_appointments DESC;

-- ---------------------------------------------------------------------
-- Patient visit history (one row per completed visit)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_patient_visit_history AS
SELECT
    p.patient_id,
    p.first_name || ' ' || p.last_name AS patient_name,
    mr.visit_date,
    doc.first_name || ' ' || doc.last_name AS doctor_name,
    mr.diagnosis,
    COALESCE(
        string_agg(pr.medication || ' (' || pr.dosage || ')', ', ' ORDER BY pr.prescription_id),
        'None'
    ) AS prescriptions
FROM medical_records mr
JOIN patients p ON p.patient_id = mr.patient_id
JOIN doctors doc ON doc.doctor_id = mr.doctor_id
LEFT JOIN prescriptions pr ON pr.record_id = mr.record_id
GROUP BY p.patient_id, p.first_name, p.last_name, mr.visit_date, doc.first_name, doc.last_name, mr.diagnosis
ORDER BY mr.visit_date DESC;

-- ---------------------------------------------------------------------
-- Revenue by department
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_revenue_by_department AS
SELECT
    dept.department_name,
    SUM(b.amount) FILTER (WHERE b.status = 'paid')                    AS revenue_collected,
    SUM(b.amount) FILTER (WHERE b.status = 'pending')                 AS revenue_pending,
    COUNT(*)                                                          AS bill_count
FROM billing b
LEFT JOIN appointments a ON a.appointment_id = b.appointment_id
LEFT JOIN admissions ad  ON ad.admission_id = b.admission_id
JOIN doctors doc         ON doc.doctor_id = COALESCE(a.doctor_id, ad.doctor_id)
JOIN departments dept    ON dept.department_id = doc.department_id
GROUP BY dept.department_name
ORDER BY revenue_collected DESC NULLS LAST;

-- ---------------------------------------------------------------------
-- Currently admitted patients
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_current_admissions AS
SELECT
    ad.admission_id,
    p.first_name || ' ' || p.last_name AS patient_name,
    r.room_number,
    r.room_type,
    doc.first_name || ' ' || doc.last_name AS attending_doctor,
    ad.admit_date,
    now() - ad.admit_date AS length_of_stay
FROM admissions ad
JOIN patients p  ON p.patient_id = ad.patient_id
JOIN rooms r     ON r.room_id = ad.room_id
JOIN doctors doc ON doc.doctor_id = ad.doctor_id
WHERE ad.discharge_date IS NULL
ORDER BY ad.admit_date;

-- ---------------------------------------------------------------------
-- Doctor utilization — booked hours vs. available hours in the last 30 days
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_doctor_utilization_30d AS
SELECT
    doc.doctor_id,
    doc.first_name || ' ' || doc.last_name AS doctor_name,
    COUNT(*) FILTER (WHERE a.status IN ('completed','no_show')) AS booked_slots,
    COUNT(*) FILTER (WHERE a.status = 'cancelled')              AS cancelled_slots
FROM doctors doc
LEFT JOIN appointments a
    ON a.doctor_id = doc.doctor_id
   AND lower(a.appointment_time) >= now() - INTERVAL '30 days'
   AND lower(a.appointment_time) < now()
GROUP BY doc.doctor_id, doc.first_name, doc.last_name
ORDER BY booked_slots DESC;
