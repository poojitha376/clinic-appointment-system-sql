-- =====================================================================
-- Clinic Appointment & Patient Records System — Schema
-- Target: PostgreSQL 14+ (uses the btree_gist extension for the
-- overlapping-appointment exclusion constraint)
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS btree_gist;

DROP SCHEMA IF EXISTS clinic CASCADE;
CREATE SCHEMA clinic;
SET search_path TO clinic;

-- ---------------------------------------------------------------------
-- People
-- ---------------------------------------------------------------------
CREATE TABLE patients (
    patient_id      SERIAL PRIMARY KEY,
    first_name      VARCHAR(50) NOT NULL,
    last_name       VARCHAR(50) NOT NULL,
    date_of_birth   DATE NOT NULL,
    gender          VARCHAR(10) CHECK (gender IN ('male','female','other')),
    phone           VARCHAR(20),
    email           VARCHAR(120) UNIQUE,
    address         VARCHAR(200),
    created_at      TIMESTAMP NOT NULL DEFAULT now()
);

CREATE TABLE departments (
    department_id   SERIAL PRIMARY KEY,
    department_name VARCHAR(80) NOT NULL UNIQUE
);

CREATE TABLE doctors (
    doctor_id       SERIAL PRIMARY KEY,
    first_name      VARCHAR(50) NOT NULL,
    last_name       VARCHAR(50) NOT NULL,
    specialty       VARCHAR(80) NOT NULL,
    department_id   INTEGER NOT NULL REFERENCES departments(department_id),
    phone           VARCHAR(20),
    email           VARCHAR(120) UNIQUE,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE
);

-- ---------------------------------------------------------------------
-- Facilities
-- ---------------------------------------------------------------------
CREATE TABLE rooms (
    room_id         SERIAL PRIMARY KEY,
    room_number     VARCHAR(10) NOT NULL UNIQUE,
    room_type       VARCHAR(30) NOT NULL CHECK (room_type IN ('consultation','operation','ward','icu')),
    is_occupied     BOOLEAN NOT NULL DEFAULT FALSE
);

-- ---------------------------------------------------------------------
-- Appointments
-- ---------------------------------------------------------------------
CREATE TABLE appointments (
    appointment_id  SERIAL PRIMARY KEY,
    patient_id      INTEGER NOT NULL REFERENCES patients(patient_id) ON DELETE CASCADE,
    doctor_id       INTEGER NOT NULL REFERENCES doctors(doctor_id),
    room_id         INTEGER REFERENCES rooms(room_id),
    appointment_time TSTZRANGE NOT NULL,
    status          VARCHAR(20) NOT NULL DEFAULT 'scheduled'
                    CHECK (status IN ('scheduled','completed','cancelled','no_show')),
    reason          VARCHAR(200),
    created_at      TIMESTAMP NOT NULL DEFAULT now(),

    -- A doctor cannot be double-booked for overlapping time ranges
    -- (ignores cancelled/no_show appointments so freed slots can be reused).
    EXCLUDE USING gist (
        doctor_id WITH =,
        appointment_time WITH &&
    ) WHERE (status = 'scheduled')
);

-- ---------------------------------------------------------------------
-- Clinical records
-- ---------------------------------------------------------------------
CREATE TABLE medical_records (
    record_id       SERIAL PRIMARY KEY,
    patient_id      INTEGER NOT NULL REFERENCES patients(patient_id) ON DELETE CASCADE,
    doctor_id       INTEGER NOT NULL REFERENCES doctors(doctor_id),
    appointment_id  INTEGER REFERENCES appointments(appointment_id),
    visit_date      DATE NOT NULL DEFAULT CURRENT_DATE,
    diagnosis       VARCHAR(200) NOT NULL,
    treatment_notes TEXT,
    created_at      TIMESTAMP NOT NULL DEFAULT now()
);

CREATE TABLE prescriptions (
    prescription_id SERIAL PRIMARY KEY,
    record_id       INTEGER NOT NULL REFERENCES medical_records(record_id) ON DELETE CASCADE,
    medication      VARCHAR(120) NOT NULL,
    dosage          VARCHAR(60) NOT NULL,
    duration_days   INTEGER NOT NULL CHECK (duration_days > 0)
);

-- ---------------------------------------------------------------------
-- Admissions (inpatient stays, distinct from outpatient appointments)
-- ---------------------------------------------------------------------
CREATE TABLE admissions (
    admission_id    SERIAL PRIMARY KEY,
    patient_id      INTEGER NOT NULL REFERENCES patients(patient_id) ON DELETE CASCADE,
    doctor_id       INTEGER NOT NULL REFERENCES doctors(doctor_id),
    room_id         INTEGER NOT NULL REFERENCES rooms(room_id),
    admit_date      TIMESTAMP NOT NULL DEFAULT now(),
    discharge_date  TIMESTAMP,
    CHECK (discharge_date IS NULL OR discharge_date > admit_date)
);

-- Only one active (undischarged) admission per room at a time
CREATE UNIQUE INDEX uq_admissions_room_active
    ON admissions(room_id)
    WHERE discharge_date IS NULL;

-- ---------------------------------------------------------------------
-- Billing
-- ---------------------------------------------------------------------
CREATE TABLE billing (
    bill_id         SERIAL PRIMARY KEY,
    patient_id      INTEGER NOT NULL REFERENCES patients(patient_id) ON DELETE CASCADE,
    appointment_id  INTEGER REFERENCES appointments(appointment_id),
    admission_id    INTEGER REFERENCES admissions(admission_id),
    amount          NUMERIC(10,2) NOT NULL CHECK (amount >= 0),
    status          VARCHAR(20) NOT NULL DEFAULT 'pending'
                    CHECK (status IN ('pending','paid','waived','refunded')),
    billing_date    TIMESTAMP NOT NULL DEFAULT now(),
    payment_method  VARCHAR(20) CHECK (payment_method IN ('cash','card','insurance')),
    CHECK (appointment_id IS NOT NULL OR admission_id IS NOT NULL)
);

-- ---------------------------------------------------------------------
-- Audit trail for medical record edits (compliance requirement in most
-- real EHR systems: every change to clinical notes must be traceable)
-- ---------------------------------------------------------------------
CREATE TABLE medical_records_audit (
    audit_id        SERIAL PRIMARY KEY,
    record_id       INTEGER NOT NULL,
    changed_field   VARCHAR(50) NOT NULL,
    old_value       TEXT,
    new_value       TEXT,
    changed_at      TIMESTAMP NOT NULL DEFAULT now()
);
