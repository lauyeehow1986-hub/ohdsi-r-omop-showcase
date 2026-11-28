# OMOP ETL Specification: showcase_sg_synthea_cdm_v54 (CDM 5.4)

- **Execution Order (DAG):** `person -> visit_occurrence -> condition_occurrence -> drug_exposure -> procedure_occurrence -> measurement -> image_occurrence`
- **Governance Status:** Valid = `TRUE` | Errors = `0` | Warnings = `0` | PII Findings = `0`

## Table Dependency Graph

```mermaid
flowchart LR
  src_patients_clean["patients_clean"] --> person["person"]
  src_stitched_visits["stitched_visits"] --> visit_occurrence["visit_occurrence"]
  src_conditions_clean["conditions_clean"] --> condition_occurrence["condition_occurrence"]
  src_medications_clean["medications_clean"] --> drug_exposure["drug_exposure"]
  src_procedures_clean["procedures_clean"] --> procedure_occurrence["procedure_occurrence"]
  src_observations_clean["observations_clean"] --> measurement["measurement"]
  src_imaging_clean["imaging_clean"] --> image_occurrence["image_occurrence"]
  person -.->|person_id| visit_occurrence
  person -.->|person_id| condition_occurrence
  visit_occurrence -.->|visit_occurrence_id| condition_occurrence
  person -.->|person_id| drug_exposure
  visit_occurrence -.->|visit_occurrence_id| drug_exposure
  person -.->|person_id| procedure_occurrence
  visit_occurrence -.->|visit_occurrence_id| procedure_occurrence
  person -.->|person_id| measurement
  visit_occurrence -.->|visit_occurrence_id| measurement
  person -.->|person_id| image_occurrence
  procedure_occurrence -.->|procedure_occurrence_id| image_occurrence
  visit_occurrence -.->|visit_occurrence_id| image_occurrence
```

## Table & Field Mappings

### `patients_clean` -> `person`
> HMAC-pseudonymized person_id; zero raw PII columns mapped

| Target Field | Source Field | SQL Expression | Completed |
| :--- | :--- | :--- | :--- |
| `person_id` | `person_id` | `CAST(src.person_id AS BIGINT)` | Yes |
| `gender_concept_id` | `GENDER` | `CASE WHEN UPPER(src.GENDER) = 'M' THEN 8507 WHEN UPPER(src.GENDER) = 'F' THEN 8532 ELSE 0 END` | Yes |
| `year_of_birth` | `birth_date` | `EXTRACT(YEAR FROM CAST(src.birth_date AS DATE))` | Yes |
| `month_of_birth` | `birth_date` | `EXTRACT(MONTH FROM CAST(src.birth_date AS DATE))` | Yes |
| `day_of_birth` | `birth_date` | `EXTRACT(DAY FROM CAST(src.birth_date AS DATE))` | Yes |
| `race_concept_id` | `RACE` | `CASE WHEN LOWER(src.RACE) = 'white' THEN 8527 WHEN LOWER(src.RACE) = 'black' THEN 8516 WHEN LOWER(src.RACE) = 'asian' THEN 8515 ELSE 0 END` | Yes |
| `ethnicity_concept_id` | `ETHNICITY` | `CASE WHEN LOWER(src.ETHNICITY) = 'hispanic' THEN 38003563 ELSE 38003564 END` | Yes |
| `gender_source_value` | `GENDER` | `src.GENDER` | Yes |

### `stitched_visits` -> `visit_occurrence`
> 24-hour collapsed hospital episodes

| Target Field | Source Field | SQL Expression | Completed |
| :--- | :--- | :--- | :--- |
| `visit_occurrence_id` | `visit_occurrence_id` | `CAST(src.visit_occurrence_id AS BIGINT)` | Yes |
| `person_id` | `person_id` | `CAST(src.person_id AS BIGINT)` | Yes |
| `visit_concept_id` | `visit_class` | `CASE WHEN LOWER(src.visit_class) = 'inpatient' THEN 9201 WHEN LOWER(src.visit_class) = 'emergency' THEN 9203 ELSE 9202 END` | Yes |
| `visit_start_date` | `visit_start_date` | `CAST(src.visit_start_date AS DATE)` | Yes |
| `visit_end_date` | `visit_end_date` | `CAST(src.visit_end_date AS DATE)` | Yes |
| `visit_type_concept_id` | `(const)` | `32817` | Yes |
| `visit_source_value` | `visit_class` | `src.visit_class` | Yes |

### `conditions_clean` -> `condition_occurrence`
> Resolve diagnoses via rusagi STCM

| Target Field | Source Field | SQL Expression | Completed |
| :--- | :--- | :--- | :--- |
| `condition_occurrence_id` | `(const)` | `ROW_NUMBER() OVER ()` | Yes |
| `person_id` | `person_id` | `CAST(src.person_id AS BIGINT)` | Yes |
| `visit_occurrence_id` | `visit_occurrence_id` | `CAST(src.visit_occurrence_id AS BIGINT)` | Yes |
| `condition_concept_id` | `dx_code` | `COALESCE(stcm.target_concept_id, 0)` | Yes |
| `condition_start_date` | `start_date` | `CAST(src.start_date AS DATE)` | Yes |
| `condition_end_date` | `end_date` | `TRY_CAST(NULLIF(src.end_date, '') AS DATE)` | Yes |
| `condition_type_concept_id` | `(const)` | `32817` | Yes |
| `condition_source_value` | `dx_code` | `src.dx_code` | Yes |

### `medications_clean` -> `drug_exposure`
> Stage-3 cleaned drugs (consumables removed) mapped via rusagi STCM

| Target Field | Source Field | SQL Expression | Completed |
| :--- | :--- | :--- | :--- |
| `drug_exposure_id` | `(const)` | `ROW_NUMBER() OVER ()` | Yes |
| `person_id` | `person_id` | `CAST(src.person_id AS BIGINT)` | Yes |
| `visit_occurrence_id` | `visit_occurrence_id` | `CAST(src.visit_occurrence_id AS BIGINT)` | Yes |
| `drug_concept_id` | `rx_code` | `COALESCE(stcm.target_concept_id, 0)` | Yes |
| `drug_exposure_start_date` | `start_date` | `CAST(src.start_date AS DATE)` | Yes |
| `drug_exposure_end_date` | `stop_date` | `CAST(src.stop_date AS DATE)` | Yes |
| `drug_type_concept_id` | `(const)` | `32817` | Yes |
| `drug_source_value` | `rx_code` | `src.rx_code` | Yes |

### `procedures_clean` -> `procedure_occurrence`
> Resolve procedures via rusagi STCM

| Target Field | Source Field | SQL Expression | Completed |
| :--- | :--- | :--- | :--- |
| `procedure_occurrence_id` | `(const)` | `ROW_NUMBER() OVER ()` | Yes |
| `person_id` | `person_id` | `CAST(src.person_id AS BIGINT)` | Yes |
| `visit_occurrence_id` | `visit_occurrence_id` | `CAST(src.visit_occurrence_id AS BIGINT)` | Yes |
| `procedure_concept_id` | `proc_code` | `COALESCE(stcm.target_concept_id, 0)` | Yes |
| `procedure_date` | `proc_date` | `CAST(src.proc_date AS DATE)` | Yes |
| `procedure_type_concept_id` | `(const)` | `32817` | Yes |
| `procedure_source_value` | `proc_code` | `src.proc_code` | Yes |

### `observations_clean` -> `measurement`
> Stage-3 cleaned & UCUM-standardized measurements via rusagi STCM

| Target Field | Source Field | SQL Expression | Completed |
| :--- | :--- | :--- | :--- |
| `measurement_id` | `(const)` | `ROW_NUMBER() OVER ()` | Yes |
| `person_id` | `person_id` | `CAST(src.person_id AS BIGINT)` | Yes |
| `visit_occurrence_id` | `visit_occurrence_id` | `CAST(src.visit_occurrence_id AS BIGINT)` | Yes |
| `measurement_concept_id` | `meas_code` | `COALESCE(stcm.target_concept_id, 0)` | Yes |
| `measurement_date` | `meas_date` | `CAST(src.meas_date AS DATE)` | Yes |
| `measurement_type_concept_id` | `(const)` | `32817` | Yes |
| `value_as_number` | `value_as_number` | `TRY_CAST(src.value_as_number AS DOUBLE)` | Yes |
| `unit_concept_id` | `unit_concept_id` | `TRY_CAST(src.unit_concept_id AS INTEGER)` | Yes |
| `unit_source_value` | `unit_source_value` | `CAST(substr(src.unit_source_value, 1, 50) AS VARCHAR)` | Yes |
| `value_source_value` | `value_raw` | `CAST(substr(src.value_raw, 1, 50) AS VARCHAR)` | Yes |
| `measurement_source_value` | `meas_code` | `src.meas_code` | Yes |

### `imaging_clean` -> `image_occurrence`
> MI-CDM image_occurrence

| Target Field | Source Field | SQL Expression | Completed |
| :--- | :--- | :--- | :--- |
| `image_occurrence_id` | `image_occurrence_id` | `CAST(src.image_occurrence_id AS BIGINT)` | Yes |
| `person_id` | `person_id` | `CAST(src.person_id AS BIGINT)` | Yes |
| `visit_occurrence_id` | `visit_occurrence_id` | `CAST(src.visit_occurrence_id AS BIGINT)` | Yes |
| `modality_concept_id` | `modality_code` | `COALESCE(stcm.target_concept_id, 0)` | Yes |
| `image_occurrence_date` | `image_date` | `CAST(src.image_date AS DATE)` | Yes |
| `image_study_uid` | `study_uid` | `src.study_uid` | Yes |

