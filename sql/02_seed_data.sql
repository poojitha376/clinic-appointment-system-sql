-- =====================================================================
-- Clinic Appointment & Patient Records System — Seed Data
-- =====================================================================
SET search_path TO clinic;

-- ---------------------------------------------------------------------
-- Departments
-- ---------------------------------------------------------------------
INSERT INTO departments (department_name) VALUES
    ('General Medicine'), ('Cardiology'), ('Orthopedics'),
    ('Pediatrics'), ('Dermatology');

-- ---------------------------------------------------------------------
-- Rooms
-- ---------------------------------------------------------------------
INSERT INTO rooms (room_number, room_type)
SELECT 'C-' || LPAD(g::text, 2, '0'), 'consultation' FROM generate_series(1, 14) g;
INSERT INTO rooms (room_number, room_type) VALUES
    ('W-01', 'ward'), ('W-02', 'ward'), ('W-03', 'ward'),
    ('ICU-1', 'icu'), ('ICU-2', 'icu'),
    ('OR-1', 'operation');

-- ---------------------------------------------------------------------
-- Doctors (10) — random picks use SELECT-list scalar subqueries or
-- inline array literals so each of the 10 rows gets an independent
-- random value. (A FROM-clause subquery/LATERAL with no reference back
-- to the outer row is computed ONCE and reused for every row — that
-- pitfall is why this project avoids that pattern; see the sibling
-- retail-sales-analytics-sql project's seed script for the same fix.)
-- ---------------------------------------------------------------------
INSERT INTO doctors (first_name, last_name, specialty, department_id, phone, email, is_active)
SELECT
    (ARRAY['James','Priya','Wei','Fatima','Carlos','Olivia','Ahmed','Grace','Noah','Aisha',
           'Daniel','Mei','Liam','Sofia','Kwame'])[1 + floor(random()*15)::int],
    (ARRAY['Nguyen','Patel','Okafor','Rossi','Kim','Novak','Silva','Ivanov','Cohen','Haddad',
           'Kowalski','Diallo','Tanaka','Fernandez','Osei'])[1 + floor(random()*15)::int],
    d.specialty,
    d.department_id,
    '+1-555-3' || LPAD(g::text, 3, '0'),
    'doctor' || g || '@clinicmail.example',
    TRUE
FROM generate_series(1, 10) AS g
CROSS JOIN LATERAL (
    SELECT department_id, specialty
    FROM (VALUES
        (1, 'General Practice'), (1, 'Internal Medicine'),
        (2, 'Cardiology'), (2, 'Cardiac Surgery'),
        (3, 'Orthopedic Surgery'), (3, 'Sports Medicine'),
        (4, 'Pediatrics'), (4, 'Neonatology'),
        (5, 'Dermatology'), (5, 'Cosmetic Dermatology')
    ) AS specs(department_id, specialty)
    WHERE g = g
    ORDER BY random() LIMIT 1
) d;

-- ---------------------------------------------------------------------
-- Patients (300)
-- ---------------------------------------------------------------------
INSERT INTO patients (first_name, last_name, date_of_birth, gender, phone, email, address)
SELECT
    (ARRAY['James','Mary','Robert','Patricia','John','Jennifer','Michael','Linda','David','Barbara',
           'William','Elizabeth','Richard','Susan','Joseph','Jessica','Thomas','Sarah','Charles','Karen'])
           [1 + floor(random()*20)::int],
    (ARRAY['Smith','Johnson','Williams','Brown','Jones','Garcia','Miller','Davis','Rodriguez','Martinez',
           'Hernandez','Lopez','Gonzalez','Wilson','Anderson','Thomas','Taylor','Moore','Jackson','Martin'])
           [1 + floor(random()*20)::int],
    CURRENT_DATE - ((5000 + random()*20000)::int || ' days')::interval,
    (ARRAY['male','female','other'])[1 + floor(random()*3)::int],
    '+1-555-4' || LPAD(g::text, 3, '0'),
    'patient' || g || '@example.com',
    (100 + floor(random()*899))::int || ' Oak St'
FROM generate_series(1, 300) AS g;

-- ---------------------------------------------------------------------
-- Appointments: full doctor x weekday x hour-slot grid, ~30% filled.
-- Because each (doctor, day, hour) combination is unique by construction,
-- no two generated appointments for the same doctor can overlap — the
-- EXCLUDE constraint on appointments is satisfied without extra logic.
-- ---------------------------------------------------------------------
WITH weekdays AS (
    SELECT d::date AS the_day
    FROM generate_series(CURRENT_DATE - INTERVAL '6 months', CURRENT_DATE + INTERVAL '1 month', INTERVAL '1 day') d
    WHERE EXTRACT(ISODOW FROM d) BETWEEN 1 AND 5   -- Mon-Fri
),
slots AS (
    SELECT unnest(ARRAY[9,10,11,12,13,14,15,16]) AS hour
),
grid AS (
    SELECT doc.doctor_id, wd.the_day, sl.hour
    FROM doctors doc
    CROSS JOIN weekdays wd
    CROSS JOIN slots sl
    WHERE random() < 0.30
)
INSERT INTO appointments (patient_id, doctor_id, room_id, appointment_time, status, reason)
SELECT
    -- WHERE g.doctor_id IS NOT NULL forces this subquery to be re-run for
    -- every row of `grid` instead of once as an InitPlan (Postgres hoists
    -- truly uncorrelated subqueries to a single execution, even for
    -- volatile functions like random() — see 02_seed_data.sql in the
    -- retail-sales-analytics-sql project for the same lesson).
    (SELECT patient_id FROM patients WHERE g.doctor_id IS NOT NULL ORDER BY random() LIMIT 1),
    g.doctor_id,
    (SELECT room_id FROM rooms WHERE room_type = 'consultation' AND g.doctor_id IS NOT NULL ORDER BY random() LIMIT 1),
    tstzrange(
        g.the_day + (g.hour || ' hours')::interval,
        g.the_day + (g.hour || ' hours')::interval + INTERVAL '1 hour',
        '[)'
    ),
    CASE
        WHEN g.the_day + (g.hour || ' hours')::interval > now() THEN 'scheduled'
        ELSE (ARRAY['completed','completed','completed','completed','cancelled','no_show'])[1 + floor(random()*6)::int]
    END,
    (ARRAY['Annual checkup','Follow-up visit','New symptom evaluation','Chronic condition review',
           'Post-op follow-up','Vaccination','Lab result review','Referral consultation'])
           [1 + floor(random()*8)::int]
FROM grid g;

-- ---------------------------------------------------------------------
-- Medical records for completed appointments
-- ---------------------------------------------------------------------
INSERT INTO medical_records (patient_id, doctor_id, appointment_id, visit_date, diagnosis, treatment_notes)
SELECT
    a.patient_id,
    a.doctor_id,
    a.appointment_id,
    lower(a.appointment_time)::date,
    (ARRAY['Hypertension','Type 2 diabetes','Acute bronchitis','Seasonal allergies','Migraine',
           'Lower back pain','Anxiety disorder','Common cold','Osteoarthritis','Dermatitis'])
           [1 + floor(random()*10)::int],
    'Patient presented with symptoms consistent with diagnosis. Treatment plan discussed and provided.'
FROM appointments a
WHERE a.status = 'completed';

-- ---------------------------------------------------------------------
-- Prescriptions for ~60% of records
-- ---------------------------------------------------------------------
INSERT INTO prescriptions (record_id, medication, dosage, duration_days)
SELECT
    r.record_id,
    (ARRAY['Amoxicillin','Lisinopril','Metformin','Ibuprofen','Loratadine','Sumatriptan',
           'Sertraline','Atorvastatin','Omeprazole','Albuterol'])[1 + floor(random()*10)::int],
    (ARRAY['250mg twice daily','10mg once daily','500mg twice daily','400mg as needed',
           '10mg once daily','50mg as needed for migraine'])[1 + floor(random()*6)::int],
    (ARRAY[5,7,10,14,30])[1 + floor(random()*5)::int]
FROM medical_records r
WHERE random() < 0.6;

-- ---------------------------------------------------------------------
-- Admissions: historical (discharged) stays
-- ---------------------------------------------------------------------
INSERT INTO admissions (patient_id, doctor_id, room_id, admit_date, discharge_date)
SELECT
    (SELECT patient_id FROM patients WHERE a.admit_date IS NOT NULL ORDER BY random() LIMIT 1),
    (SELECT doctor_id FROM doctors WHERE a.admit_date IS NOT NULL ORDER BY random() LIMIT 1),
    (SELECT room_id FROM rooms WHERE room_type IN ('ward','icu') AND a.admit_date IS NOT NULL ORDER BY random() LIMIT 1),
    a.admit_date,
    a.admit_date + ((1 + floor(random()*9))::int || ' days')::interval
FROM (
    SELECT now() - (random() * interval '170 days') AS admit_date
    FROM generate_series(1, 60)
) a;

-- A handful of currently active (undischarged) admissions, one per room
INSERT INTO admissions (patient_id, doctor_id, room_id, admit_date, discharge_date)
SELECT
    (SELECT patient_id FROM patients WHERE r.room_id IS NOT NULL ORDER BY random() LIMIT 1),
    (SELECT doctor_id FROM doctors WHERE r.room_id IS NOT NULL ORDER BY random() LIMIT 1),
    r.room_id,
    now() - (random() * interval '5 days'),
    NULL
FROM (
    SELECT room_id FROM rooms WHERE room_type IN ('ward','icu') ORDER BY random() LIMIT 4
) r;

UPDATE rooms SET is_occupied = TRUE
WHERE room_id IN (SELECT room_id FROM admissions WHERE discharge_date IS NULL);

-- ---------------------------------------------------------------------
-- Billing — one bill per completed appointment and per discharged admission
-- ---------------------------------------------------------------------
INSERT INTO billing (patient_id, appointment_id, amount, status, billing_date, payment_method)
SELECT
    a.patient_id,
    a.appointment_id,
    (ARRAY[75, 120, 150, 200, 250])[1 + floor(random()*5)::int],
    (ARRAY['paid','paid','paid','pending','waived'])[1 + floor(random()*5)::int],
    upper(a.appointment_time)::timestamp,
    (ARRAY['cash','card','insurance'])[1 + floor(random()*3)::int]
FROM appointments a
WHERE a.status = 'completed';

INSERT INTO billing (patient_id, admission_id, amount, status, billing_date, payment_method)
SELECT
    ad.patient_id,
    ad.admission_id,
    (ARRAY[800, 1500, 2200, 3000, 4500])[1 + floor(random()*5)::int],
    (ARRAY['paid','paid','pending','waived'])[1 + floor(random()*4)::int],
    ad.discharge_date,
    (ARRAY['cash','card','insurance'])[1 + floor(random()*3)::int]
FROM admissions ad
WHERE ad.discharge_date IS NOT NULL;
