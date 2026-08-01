-- =====================================================================
-- Clinic Appointment & Patient Records System — Triggers
-- =====================================================================
SET search_path TO clinic;

-- ---------------------------------------------------------------------
-- New scheduled appointments must start in the future
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_fn_validate_appointment_time()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status = 'scheduled' AND lower(NEW.appointment_time) < now() THEN
        RAISE EXCEPTION 'Cannot schedule an appointment in the past (%)', lower(NEW.appointment_time);
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_appointments_validate_time
    BEFORE INSERT ON appointments
    FOR EACH ROW
    EXECUTE FUNCTION trg_fn_validate_appointment_time();

-- ---------------------------------------------------------------------
-- Keep rooms.is_occupied in sync with active admissions
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_fn_admissions_room_occupancy()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' AND NEW.discharge_date IS NULL THEN
        UPDATE rooms SET is_occupied = TRUE WHERE room_id = NEW.room_id;
    ELSIF TG_OP = 'UPDATE' AND OLD.discharge_date IS NULL AND NEW.discharge_date IS NOT NULL THEN
        UPDATE rooms SET is_occupied = FALSE WHERE room_id = NEW.room_id;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_admissions_room_occupancy
    AFTER INSERT OR UPDATE OF discharge_date ON admissions
    FOR EACH ROW
    EXECUTE FUNCTION trg_fn_admissions_room_occupancy();

-- ---------------------------------------------------------------------
-- Audit trail: log every change to a medical record's diagnosis or
-- treatment notes (compliance requirement — clinical notes must have a
-- traceable edit history).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_fn_audit_medical_record()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.diagnosis IS DISTINCT FROM OLD.diagnosis THEN
        INSERT INTO medical_records_audit (record_id, changed_field, old_value, new_value)
        VALUES (OLD.record_id, 'diagnosis', OLD.diagnosis, NEW.diagnosis);
    END IF;
    IF NEW.treatment_notes IS DISTINCT FROM OLD.treatment_notes THEN
        INSERT INTO medical_records_audit (record_id, changed_field, old_value, new_value)
        VALUES (OLD.record_id, 'treatment_notes', OLD.treatment_notes, NEW.treatment_notes);
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_medical_records_audit
    AFTER UPDATE ON medical_records
    FOR EACH ROW
    EXECUTE FUNCTION trg_fn_audit_medical_record();

-- ---------------------------------------------------------------------
-- Guard: a room used for an appointment must actually be a consultation
-- room (wards/ICU/operating rooms are for admissions, not outpatient visits)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_fn_validate_appointment_room()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.room_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM rooms WHERE room_id = NEW.room_id AND room_type = 'consultation'
    ) THEN
        RAISE EXCEPTION 'Room % is not a consultation room', NEW.room_id;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_appointments_validate_room
    BEFORE INSERT OR UPDATE OF room_id ON appointments
    FOR EACH ROW
    EXECUTE FUNCTION trg_fn_validate_appointment_room();
