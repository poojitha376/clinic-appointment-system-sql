-- =====================================================================
-- Clinic Appointment & Patient Records System — Indexes
-- =====================================================================
SET search_path TO clinic;

-- Foreign-key lookups
CREATE INDEX idx_doctors_department_id        ON doctors(department_id);
CREATE INDEX idx_appointments_patient_id      ON appointments(patient_id);
CREATE INDEX idx_appointments_doctor_id       ON appointments(doctor_id);
CREATE INDEX idx_medical_records_patient_id   ON medical_records(patient_id);
CREATE INDEX idx_medical_records_doctor_id    ON medical_records(doctor_id);
CREATE INDEX idx_prescriptions_record_id      ON prescriptions(record_id);
CREATE INDEX idx_admissions_patient_id        ON admissions(patient_id);
CREATE INDEX idx_billing_patient_id           ON billing(patient_id);

-- Doctor's daily schedule lookup (range queries against appointment_time)
CREATE INDEX idx_appointments_time_gist
    ON appointments USING gist (appointment_time);

-- Fast "who's currently admitted" lookup
CREATE INDEX idx_admissions_active
    ON admissions(room_id)
    WHERE discharge_date IS NULL;

-- Outstanding balances
CREATE INDEX idx_billing_pending
    ON billing(patient_id)
    WHERE status = 'pending';

-- Case-insensitive patient name search
CREATE INDEX idx_patients_last_name_lower ON patients(lower(last_name));
