-- =====================================================================
-- Clinic Appointment & Patient Records System — Analytical Query Showcase
-- Read-only exploratory queries. Safe to run in any order.
-- =====================================================================
SET search_path TO clinic;

-- ---------------------------------------------------------------------
-- 1. Busiest doctor per department (RANK within partition, filtered via
--    an outer WHERE since Postgres has no QUALIFY clause)
-- ---------------------------------------------------------------------
WITH doctor_counts AS (
    SELECT
        dept.department_name,
        doc.first_name || ' ' || doc.last_name AS doctor_name,
        COUNT(*) AS appointment_count,
        RANK() OVER (PARTITION BY dept.department_name ORDER BY COUNT(*) DESC) AS rnk
    FROM appointments a
    JOIN doctors doc      ON doc.doctor_id = a.doctor_id
    JOIN departments dept ON dept.department_id = doc.department_id
    GROUP BY dept.department_name, doc.doctor_id, doc.first_name, doc.last_name
)
SELECT department_name, doctor_name, appointment_count
FROM doctor_counts
WHERE rnk = 1
ORDER BY department_name;

-- ---------------------------------------------------------------------
-- 2. Monthly no-show rate trend
-- ---------------------------------------------------------------------
SELECT
    date_trunc('month', lower(appointment_time))::date AS month,
    COUNT(*)                                            AS total,
    COUNT(*) FILTER (WHERE status = 'no_show')          AS no_shows,
    ROUND(100.0 * COUNT(*) FILTER (WHERE status = 'no_show') / COUNT(*), 2) AS no_show_pct
FROM appointments
WHERE status IN ('completed', 'no_show', 'cancelled')
GROUP BY 1
ORDER BY 1;

-- ---------------------------------------------------------------------
-- 3. Gap analysis: idle time between consecutive appointments per doctor
--    on days they worked (LAG window function)
-- ---------------------------------------------------------------------
WITH ordered AS (
    SELECT
        doctor_id,
        lower(appointment_time)::date  AS the_day,
        lower(appointment_time)        AS starts_at,
        upper(appointment_time)        AS ends_at,
        LAG(upper(appointment_time)) OVER (
            PARTITION BY doctor_id, lower(appointment_time)::date
            ORDER BY lower(appointment_time)
        ) AS prev_ends_at
    FROM appointments
    WHERE status <> 'cancelled'
)
SELECT
    doctor_id, the_day, prev_ends_at, starts_at,
    starts_at - prev_ends_at AS idle_gap
FROM ordered
WHERE prev_ends_at IS NOT NULL AND starts_at > prev_ends_at
ORDER BY idle_gap DESC
LIMIT 20;

-- ---------------------------------------------------------------------
-- 4. Frequent patients (top 15 by completed visit count)
-- ---------------------------------------------------------------------
SELECT
    p.patient_id,
    p.first_name || ' ' || p.last_name AS patient_name,
    COUNT(*) AS completed_visits,
    MIN(lower(a.appointment_time)) AS first_visit,
    MAX(lower(a.appointment_time)) AS most_recent_visit
FROM appointments a
JOIN patients p ON p.patient_id = a.patient_id
WHERE a.status = 'completed'
GROUP BY p.patient_id, p.first_name, p.last_name
ORDER BY completed_visits DESC
LIMIT 15;

-- ---------------------------------------------------------------------
-- 5. Readmissions within 30 days of a prior discharge (self-join)
-- ---------------------------------------------------------------------
SELECT
    p.first_name || ' ' || p.last_name AS patient_name,
    a1.discharge_date  AS first_discharge,
    a2.admit_date       AS readmitted_on,
    a2.admit_date - a1.discharge_date AS days_between
FROM admissions a1
JOIN admissions a2
    ON a2.patient_id = a1.patient_id
   AND a2.admit_date > a1.discharge_date
   AND a2.admit_date <= a1.discharge_date + INTERVAL '30 days'
JOIN patients p ON p.patient_id = a1.patient_id
WHERE a1.discharge_date IS NOT NULL
ORDER BY days_between;

-- ---------------------------------------------------------------------
-- 6. Patient age distribution by decade
-- ---------------------------------------------------------------------
SELECT
    (DATE_PART('year', age(date_of_birth))::int / 10) * 10 AS age_decade,
    COUNT(*) AS patient_count
FROM patients
GROUP BY 1
ORDER BY 1;

-- ---------------------------------------------------------------------
-- 7. Top 10 most-prescribed medications
-- ---------------------------------------------------------------------
SELECT medication, COUNT(*) AS times_prescribed
FROM prescriptions
GROUP BY medication
ORDER BY times_prescribed DESC
LIMIT 10;

-- ---------------------------------------------------------------------
-- 8. Revenue collected vs. outstanding, month over month, with running total
-- ---------------------------------------------------------------------
WITH monthly AS (
    SELECT
        date_trunc('month', billing_date)::date AS month,
        SUM(amount) FILTER (WHERE status = 'paid')    AS collected,
        SUM(amount) FILTER (WHERE status = 'pending')  AS pending
    FROM billing
    GROUP BY 1
)
SELECT
    month, collected, pending,
    SUM(collected) OVER (ORDER BY month ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_collected
FROM monthly
ORDER BY month;

-- ---------------------------------------------------------------------
-- 9. Average length of stay by room type
-- ---------------------------------------------------------------------
SELECT
    r.room_type,
    ROUND(AVG(EXTRACT(EPOCH FROM (ad.discharge_date - ad.admit_date)) / 86400.0), 1) AS avg_stay_days
FROM admissions ad
JOIN rooms r ON r.room_id = ad.room_id
WHERE ad.discharge_date IS NOT NULL
GROUP BY r.room_type
ORDER BY avg_stay_days DESC;

-- ---------------------------------------------------------------------
-- 10. Payment method mix and collection rate
-- ---------------------------------------------------------------------
SELECT
    payment_method,
    COUNT(*) AS bill_count,
    SUM(amount) FILTER (WHERE status = 'paid') AS collected,
    ROUND(100.0 * COUNT(*) FILTER (WHERE status = 'paid') / COUNT(*), 2) AS collection_rate_pct
FROM billing
WHERE payment_method IS NOT NULL
GROUP BY payment_method
ORDER BY collected DESC NULLS LAST;
