-- =====================================================================
-- Clinic Appointment & Patient Records System — Functions & Procedures
-- =====================================================================
SET search_path TO clinic;

-- ---------------------------------------------------------------------
-- fn_doctor_is_available: true if the doctor has no scheduled
-- appointment overlapping the given time range
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_doctor_is_available(p_doctor_id INTEGER, p_time TSTZRANGE)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
AS $$
    SELECT NOT EXISTS (
        SELECT 1 FROM appointments
        WHERE doctor_id = p_doctor_id
          AND status = 'scheduled'
          AND appointment_time && p_time
    );
$$;

-- ---------------------------------------------------------------------
-- sp_book_appointment: books an appointment, translating the low-level
-- EXCLUDE constraint violation (23P01) into a clear application error.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_book_appointment(
    p_patient_id INTEGER,
    p_doctor_id  INTEGER,
    p_room_id    INTEGER,
    p_start_time TIMESTAMPTZ,
    p_duration   INTERVAL DEFAULT INTERVAL '30 minutes',
    p_reason     VARCHAR DEFAULT NULL,
    INOUT p_appointment_id INTEGER DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO appointments (patient_id, doctor_id, room_id, appointment_time, reason)
    VALUES (
        p_patient_id, p_doctor_id, p_room_id,
        tstzrange(p_start_time, p_start_time + p_duration, '[)'),
        p_reason
    )
    RETURNING appointment_id INTO p_appointment_id;
EXCEPTION
    WHEN exclusion_violation THEN
        RAISE EXCEPTION 'Doctor % is already booked for an overlapping time slot starting at %',
            p_doctor_id, p_start_time
        USING ERRCODE = '23P01';
END;
$$;

-- ---------------------------------------------------------------------
-- sp_complete_appointment: marks an appointment completed and files the
-- clinical note in one transaction.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_complete_appointment(
    p_appointment_id INTEGER,
    p_diagnosis      VARCHAR,
    p_treatment_notes TEXT DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_patient_id INTEGER;
    v_doctor_id  INTEGER;
BEGIN
    SELECT patient_id, doctor_id INTO v_patient_id, v_doctor_id
    FROM appointments WHERE appointment_id = p_appointment_id AND status = 'scheduled'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Appointment % is not in a scheduled state', p_appointment_id;
    END IF;

    UPDATE appointments SET status = 'completed' WHERE appointment_id = p_appointment_id;

    INSERT INTO medical_records (patient_id, doctor_id, appointment_id, diagnosis, treatment_notes)
    VALUES (v_patient_id, v_doctor_id, p_appointment_id, p_diagnosis, p_treatment_notes);
END;
$$;

-- ---------------------------------------------------------------------
-- sp_discharge_patient: discharges a patient and frees the room
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_discharge_patient(p_admission_id INTEGER)
LANGUAGE plpgsql
AS $$
DECLARE
    v_room_id INTEGER;
BEGIN
    SELECT room_id INTO v_room_id
    FROM admissions WHERE admission_id = p_admission_id AND discharge_date IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Admission % is not currently active', p_admission_id;
    END IF;

    UPDATE admissions SET discharge_date = now() WHERE admission_id = p_admission_id;
    -- Room occupancy itself is kept in sync by trg_admissions_room_occupancy (06_triggers.sql)
END;
$$;
