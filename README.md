# Clinic Appointment & Patient Records System

A complete PostgreSQL database for a multi-department outpatient clinic —
scheduling, inpatient admissions, clinical records, prescriptions, and
billing — with the business rules that make healthcare scheduling hard
enforced at the database layer, not just in application code.

Companion project to [retail-sales-analytics-sql](https://github.com/poojitha376/retail-sales-analytics-sql);
together they cover two different flavors of relational design: high-volume
transactional retail vs. constraint-heavy scheduling/records management.

## Data model

```mermaid
erDiagram
    PATIENTS ||--o{ APPOINTMENTS : books
    DOCTORS ||--o{ APPOINTMENTS : sees
    ROOMS ||--o{ APPOINTMENTS : hosts
    DEPARTMENTS ||--o{ DOCTORS : employs
    PATIENTS ||--o{ MEDICAL_RECORDS : has
    DOCTORS ||--o{ MEDICAL_RECORDS : writes
    APPOINTMENTS ||--o| MEDICAL_RECORDS : produces
    MEDICAL_RECORDS ||--o{ PRESCRIPTIONS : includes
    MEDICAL_RECORDS ||--o{ MEDICAL_RECORDS_AUDIT : tracked_by
    PATIENTS ||--o{ ADMISSIONS : "admitted for"
    ROOMS ||--o{ ADMISSIONS : houses
    DOCTORS ||--o{ ADMISSIONS : attends
    PATIENTS ||--o{ BILLING : owes
    APPOINTMENTS ||--o| BILLING : generates
    ADMISSIONS ||--o| BILLING : generates

    PATIENTS {
        int patient_id PK
        varchar email UK
        date date_of_birth
    }
    DOCTORS {
        int doctor_id PK
        varchar specialty
        int department_id FK
    }
    APPOINTMENTS {
        int appointment_id PK
        int patient_id FK
        int doctor_id FK
        tstzrange appointment_time
        varchar status
    }
    ADMISSIONS {
        int admission_id PK
        int patient_id FK
        int room_id FK
        timestamp admit_date
        timestamp discharge_date
    }
    BILLING {
        int bill_id PK
        numeric amount
        varchar status
    }
```

## Highlights

- **Double-booking is impossible by construction** — `appointments` has a
  PostgreSQL `EXCLUDE` constraint (via `btree_gist`) on
  `(doctor_id, appointment_time)` using range overlap (`&&`), scoped to
  `status = 'scheduled'`. No amount of application-level race conditions
  can create an overlapping booking; the database itself rejects it.
- **Time as a range type** — `appointment_time TSTZRANGE` instead of
  separate start/end columns, which is what makes the exclusion constraint
  (and clean overlap queries) possible.
- **One active admission per room** — a partial unique index
  (`WHERE discharge_date IS NULL`) prevents two patients from being
  simultaneously assigned to the same bed.
- **Compliance-style audit trail** — updating a medical record's diagnosis
  or treatment notes automatically writes the old/new values to
  `medical_records_audit` via trigger; nothing is silently overwritten.
- **Room occupancy kept consistent by trigger**, not by remembering to
  update it in every code path that admits/discharges a patient.
- **Transactional procedures** — `sp_book_appointment` turns the raw
  `23P01` exclusion-violation error into a readable message;
  `sp_complete_appointment` files the visit's clinical note atomically with
  the status change; `sp_discharge_patient` frees the bed as part of
  discharge.
- **Analytical showcase** (`sql/07_analytical_queries.sql`) — busiest
  doctor per department (`RANK`), no-show rate trends, gap analysis between
  a doctor's appointments (`LAG`), 30-day readmission detection (self-join
  on date ranges), and revenue collection rates.

## Project layout

```
sql/
  01_schema.sql                    Tables, constraints, exclusion/partial-unique indexes
  02_seed_data.sql                  ~10 doctors, 300 patients, ~3-4k appointments, admissions, billing
  03_indexes.sql                    FK, GiST, and partial indexes
  04_views.sql                      Daily schedule, workload, visit history, revenue, utilization
  05_functions_and_procedures.sql   sp_book_appointment, sp_complete_appointment, sp_discharge_patient
  06_triggers.sql                   Time validation, room occupancy sync, medical record audit trail
  07_analytical_queries.sql         Read-only exploratory queries
docker-compose.yml
```

Files run in numeric order — seed data loads before the live triggers
exist, so historical appointments aren't re-validated against rules (like
"can't book in the past") meant only for new bookings.

## Running it

Requires Docker.

```bash
docker compose up -d
```

Postgres runs every file in `sql/` in order on first start. Then connect:

```bash
docker exec -it clinic_appointment_db psql -U clinic_admin -d clinic
```

```sql
SET search_path TO clinic;
SELECT * FROM vw_department_workload;
SELECT * FROM vw_current_admissions;
```

### Try the booking procedure — and watch the double-booking guard work

```sql
CALL sp_book_appointment(
    p_patient_id => 1,
    p_doctor_id  => 1,
    p_room_id    => 1,
    p_start_time => now() + interval '1 day',
    p_reason     => 'Follow-up visit'
);

-- Booking the same doctor for an overlapping slot raises a clear error:
CALL sp_book_appointment(1, 1, 1, now() + interval '1 day' + interval '10 minutes');
```

## Tech

PostgreSQL 14+, `btree_gist` extension, range types (`TSTZRANGE`),
`EXCLUDE` constraints, partial unique indexes, `PL/pgSQL`.

## License

MIT — see [LICENSE](LICENSE).
