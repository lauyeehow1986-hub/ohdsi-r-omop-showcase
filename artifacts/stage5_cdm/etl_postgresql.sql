-- Compiled by rrabbit 0.2.0 (dialect: postgresql | CDM 5.4)

-- DAG execution order: person -> visit_occurrence -> condition_occurrence -> drug_exposure -> procedure_occurrence -> measurement -> image_occurrence



CREATE TABLE IF NOT EXISTS "person" (
  "person_id" BIGINT,
  "gender_concept_id" INTEGER,
  "year_of_birth" INTEGER,
  "month_of_birth" INTEGER,
  "day_of_birth" INTEGER,
  "birth_datetime" TIMESTAMP,
  "race_concept_id" INTEGER,
  "ethnicity_concept_id" INTEGER,
  "location_id" BIGINT,
  "provider_id" BIGINT,
  "care_site_id" BIGINT,
  "person_source_value" VARCHAR(50),
  "gender_source_value" VARCHAR(50),
  "gender_source_concept_id" INTEGER,
  "race_source_value" VARCHAR(50),
  "race_source_concept_id" INTEGER,
  "ethnicity_source_value" VARCHAR(50),
  "ethnicity_source_concept_id" INTEGER
);

CREATE TABLE IF NOT EXISTS "visit_occurrence" (
  "visit_occurrence_id" BIGINT,
  "person_id" BIGINT,
  "visit_concept_id" INTEGER,
  "visit_start_date" DATE,
  "visit_start_datetime" TIMESTAMP,
  "visit_end_date" DATE,
  "visit_end_datetime" TIMESTAMP,
  "visit_type_concept_id" INTEGER,
  "provider_id" BIGINT,
  "care_site_id" BIGINT,
  "visit_source_value" VARCHAR(50),
  "visit_source_concept_id" INTEGER,
  "admitted_from_concept_id" INTEGER,
  "admitted_from_source_value" VARCHAR(50),
  "discharged_to_concept_id" INTEGER,
  "discharged_to_source_value" VARCHAR(50),
  "preceding_visit_occurrence_id" BIGINT
);

CREATE TABLE IF NOT EXISTS "condition_occurrence" (
  "condition_occurrence_id" BIGINT,
  "person_id" BIGINT,
  "condition_concept_id" INTEGER,
  "condition_start_date" DATE,
  "condition_start_datetime" TIMESTAMP,
  "condition_end_date" DATE,
  "condition_end_datetime" TIMESTAMP,
  "condition_type_concept_id" INTEGER,
  "condition_status_concept_id" INTEGER,
  "stop_reason" VARCHAR(20),
  "provider_id" BIGINT,
  "visit_occurrence_id" BIGINT,
  "visit_detail_id" BIGINT,
  "condition_source_value" VARCHAR(50),
  "condition_source_concept_id" INTEGER,
  "condition_status_source_value" VARCHAR(50)
);

CREATE TABLE IF NOT EXISTS "drug_exposure" (
  "drug_exposure_id" BIGINT,
  "person_id" BIGINT,
  "drug_concept_id" INTEGER,
  "drug_exposure_start_date" DATE,
  "drug_exposure_start_datetime" TIMESTAMP,
  "drug_exposure_end_date" DATE,
  "drug_exposure_end_datetime" TIMESTAMP,
  "verbatim_end_date" DATE,
  "drug_type_concept_id" INTEGER,
  "stop_reason" VARCHAR(20),
  "refills" INTEGER,
  "quantity" DOUBLE PRECISION,
  "days_supply" INTEGER,
  "sig" VARCHAR(2000),
  "route_concept_id" INTEGER,
  "lot_number" VARCHAR(50),
  "provider_id" BIGINT,
  "visit_occurrence_id" BIGINT,
  "visit_detail_id" BIGINT,
  "drug_source_value" VARCHAR(50),
  "drug_source_concept_id" INTEGER,
  "route_source_value" VARCHAR(50),
  "dose_unit_source_value" VARCHAR(50)
);

CREATE TABLE IF NOT EXISTS "procedure_occurrence" (
  "procedure_occurrence_id" BIGINT,
  "person_id" BIGINT,
  "procedure_concept_id" INTEGER,
  "procedure_date" DATE,
  "procedure_datetime" TIMESTAMP,
  "procedure_end_date" DATE,
  "procedure_end_datetime" TIMESTAMP,
  "procedure_type_concept_id" INTEGER,
  "modifier_concept_id" INTEGER,
  "quantity" INTEGER,
  "provider_id" BIGINT,
  "visit_occurrence_id" BIGINT,
  "visit_detail_id" BIGINT,
  "procedure_source_value" VARCHAR(50),
  "procedure_source_concept_id" INTEGER,
  "modifier_source_value" VARCHAR(50)
);

CREATE TABLE IF NOT EXISTS "measurement" (
  "measurement_id" BIGINT,
  "person_id" BIGINT,
  "measurement_concept_id" INTEGER,
  "measurement_date" DATE,
  "measurement_datetime" TIMESTAMP,
  "measurement_time" VARCHAR(10),
  "measurement_type_concept_id" INTEGER,
  "operator_concept_id" INTEGER,
  "value_as_number" DOUBLE PRECISION,
  "value_as_concept_id" INTEGER,
  "unit_concept_id" INTEGER,
  "range_low" DOUBLE PRECISION,
  "range_high" DOUBLE PRECISION,
  "provider_id" BIGINT,
  "visit_occurrence_id" BIGINT,
  "visit_detail_id" BIGINT,
  "measurement_source_value" VARCHAR(50),
  "measurement_source_concept_id" INTEGER,
  "unit_source_value" VARCHAR(50),
  "unit_source_concept_id" INTEGER,
  "value_source_value" VARCHAR(50)
);

CREATE TABLE IF NOT EXISTS "image_occurrence" (
  "image_occurrence_id" BIGINT,
  "person_id" BIGINT,
  "procedure_occurrence_id" BIGINT,
  "visit_occurrence_id" BIGINT,
  "anatomic_site_concept_id" INTEGER,
  "modality_concept_id" INTEGER,
  "image_occurrence_date" DATE,
  "image_study_uid" VARCHAR(255),
  "image_series_uid" VARCHAR(255),
  "local_path" VARCHAR(500)
);

CREATE TABLE IF NOT EXISTS "observation_period" (
  "observation_period_id" BIGINT,
  "person_id" BIGINT,
  "observation_period_start_date" DATE,
  "observation_period_end_date" DATE,
  "period_type_concept_id" INTEGER
);

CREATE TABLE IF NOT EXISTS "condition_era" (
  "condition_era_id" BIGINT,
  "person_id" BIGINT,
  "condition_concept_id" INTEGER,
  "condition_era_start_date" DATE,
  "condition_era_end_date" DATE,
  "condition_occurrence_count" INTEGER
);

CREATE TABLE IF NOT EXISTS "drug_era" (
  "drug_era_id" BIGINT,
  "person_id" BIGINT,
  "drug_concept_id" INTEGER,
  "drug_era_start_date" DATE,
  "drug_era_end_date" DATE,
  "drug_exposure_count" INTEGER,
  "gap_days" INTEGER
);

CREATE TABLE IF NOT EXISTS "cdm_source" (
  "cdm_source_name" VARCHAR(255),
  "cdm_source_abbreviation" VARCHAR(25),
  "cdm_holder" VARCHAR(255),
  "source_description" VARCHAR(2000),
  "source_documentation_reference" VARCHAR(255),
  "cdm_etl_reference" VARCHAR(255),
  "source_release_date" DATE,
  "cdm_release_date" DATE,
  "cdm_version" VARCHAR(10),
  "cdm_version_concept_id" INTEGER,
  "vocabulary_version" VARCHAR(20)
);

INSERT INTO "person" ("person_id", "gender_concept_id", "year_of_birth", "month_of_birth", "day_of_birth", "race_concept_id", "ethnicity_concept_id", "gender_source_value")
SELECT
  CAST(src.person_id AS BIGINT) AS "person_id",
  CASE WHEN UPPER(src.GENDER) = 'M' THEN 8507 WHEN UPPER(src.GENDER) = 'F' THEN 8532 ELSE 0 END AS "gender_concept_id",
  EXTRACT(YEAR FROM CAST(src.birth_date AS DATE)) AS "year_of_birth",
  EXTRACT(MONTH FROM CAST(src.birth_date AS DATE)) AS "month_of_birth",
  EXTRACT(DAY FROM CAST(src.birth_date AS DATE)) AS "day_of_birth",
  CASE WHEN LOWER(src.RACE) = 'white' THEN 8527 WHEN LOWER(src.RACE) = 'black' THEN 8516 WHEN LOWER(src.RACE) = 'asian' THEN 8515 ELSE 0 END AS "race_concept_id",
  CASE WHEN LOWER(src.ETHNICITY) = 'hispanic' THEN 38003563 ELSE 38003564 END AS "ethnicity_concept_id",
  src.GENDER AS "gender_source_value"
FROM "patients_clean" AS src;

INSERT INTO "visit_occurrence" ("visit_occurrence_id", "person_id", "visit_concept_id", "visit_start_date", "visit_end_date", "visit_type_concept_id", "visit_source_value")
SELECT
  CAST(src.visit_occurrence_id AS BIGINT) AS "visit_occurrence_id",
  CAST(src.person_id AS BIGINT) AS "person_id",
  CASE WHEN LOWER(src.visit_class) = 'inpatient' THEN 9201 WHEN LOWER(src.visit_class) = 'emergency' THEN 9203 ELSE 9202 END AS "visit_concept_id",
  CAST(src.visit_start_date AS DATE) AS "visit_start_date",
  CAST(src.visit_end_date AS DATE) AS "visit_end_date",
  32817 AS "visit_type_concept_id",
  src.visit_class AS "visit_source_value"
FROM "stitched_visits" AS src;

INSERT INTO "condition_occurrence" ("condition_occurrence_id", "person_id", "visit_occurrence_id", "condition_concept_id", "condition_start_date", "condition_end_date", "condition_type_concept_id", "condition_source_value")
SELECT
  ROW_NUMBER() OVER () AS "condition_occurrence_id",
  CAST(src.person_id AS BIGINT) AS "person_id",
  CAST(src.visit_occurrence_id AS BIGINT) AS "visit_occurrence_id",
  COALESCE(stcm.target_concept_id, 0) AS "condition_concept_id",
  CAST(src.start_date AS DATE) AS "condition_start_date",
  TRY_CAST(NULLIF(src.end_date, '') AS DATE) AS "condition_end_date",
  32817 AS "condition_type_concept_id",
  src.dx_code AS "condition_source_value"
FROM "conditions_clean" AS src
LEFT JOIN "stcm" AS stcm
  ON CAST(src."dx_code" AS VARCHAR) = CAST(stcm.source_code AS VARCHAR)
  AND stcm.source_vocabulary_id = 'SYNTHEA_COND';

INSERT INTO "drug_exposure" ("drug_exposure_id", "person_id", "visit_occurrence_id", "drug_concept_id", "drug_exposure_start_date", "drug_exposure_end_date", "drug_type_concept_id", "drug_source_value")
SELECT
  ROW_NUMBER() OVER () AS "drug_exposure_id",
  CAST(src.person_id AS BIGINT) AS "person_id",
  CAST(src.visit_occurrence_id AS BIGINT) AS "visit_occurrence_id",
  COALESCE(stcm.target_concept_id, 0) AS "drug_concept_id",
  CAST(src.start_date AS DATE) AS "drug_exposure_start_date",
  CAST(src.stop_date AS DATE) AS "drug_exposure_end_date",
  32817 AS "drug_type_concept_id",
  src.rx_code AS "drug_source_value"
FROM "medications_clean" AS src
LEFT JOIN "stcm" AS stcm
  ON CAST(src."rx_code" AS VARCHAR) = CAST(stcm.source_code AS VARCHAR)
  AND stcm.source_vocabulary_id = 'SYNTHEA_DRUG';

INSERT INTO "procedure_occurrence" ("procedure_occurrence_id", "person_id", "visit_occurrence_id", "procedure_concept_id", "procedure_date", "procedure_type_concept_id", "procedure_source_value")
SELECT
  ROW_NUMBER() OVER () AS "procedure_occurrence_id",
  CAST(src.person_id AS BIGINT) AS "person_id",
  CAST(src.visit_occurrence_id AS BIGINT) AS "visit_occurrence_id",
  COALESCE(stcm.target_concept_id, 0) AS "procedure_concept_id",
  CAST(src.proc_date AS DATE) AS "procedure_date",
  32817 AS "procedure_type_concept_id",
  src.proc_code AS "procedure_source_value"
FROM "procedures_clean" AS src
LEFT JOIN "stcm" AS stcm
  ON CAST(src."proc_code" AS VARCHAR) = CAST(stcm.source_code AS VARCHAR)
  AND stcm.source_vocabulary_id = 'SYNTHEA_PROC';

INSERT INTO "measurement" ("measurement_id", "person_id", "visit_occurrence_id", "measurement_concept_id", "measurement_date", "measurement_type_concept_id", "value_as_number", "unit_concept_id", "unit_source_value", "value_source_value", "measurement_source_value")
SELECT
  ROW_NUMBER() OVER () AS "measurement_id",
  CAST(src.person_id AS BIGINT) AS "person_id",
  CAST(src.visit_occurrence_id AS BIGINT) AS "visit_occurrence_id",
  COALESCE(stcm.target_concept_id, 0) AS "measurement_concept_id",
  CAST(src.meas_date AS DATE) AS "measurement_date",
  32817 AS "measurement_type_concept_id",
  TRY_CAST(src.value_as_number AS DOUBLE) AS "value_as_number",
  TRY_CAST(src.unit_concept_id AS INTEGER) AS "unit_concept_id",
  CAST(substr(src.unit_source_value, 1, 50) AS VARCHAR) AS "unit_source_value",
  CAST(substr(src.value_raw, 1, 50) AS VARCHAR) AS "value_source_value",
  src.meas_code AS "measurement_source_value"
FROM "observations_clean" AS src
LEFT JOIN "stcm" AS stcm
  ON CAST(src."meas_code" AS VARCHAR) = CAST(stcm.source_code AS VARCHAR)
  AND stcm.source_vocabulary_id = 'SYNTHEA_MEAS';

INSERT INTO "image_occurrence" ("image_occurrence_id", "person_id", "visit_occurrence_id", "modality_concept_id", "image_occurrence_date", "image_study_uid")
SELECT
  CAST(src.image_occurrence_id AS BIGINT) AS "image_occurrence_id",
  CAST(src.person_id AS BIGINT) AS "person_id",
  CAST(src.visit_occurrence_id AS BIGINT) AS "visit_occurrence_id",
  COALESCE(stcm.target_concept_id, 0) AS "modality_concept_id",
  CAST(src.image_date AS DATE) AS "image_occurrence_date",
  src.study_uid AS "image_study_uid"
FROM "imaging_clean" AS src
LEFT JOIN "stcm" AS stcm
  ON CAST(src."modality_code" AS VARCHAR) = CAST(stcm.source_code AS VARCHAR)
  AND stcm.source_vocabulary_id = 'SYNTHEA_MOD';

INSERT INTO "observation_period" (observation_period_id, person_id, observation_period_start_date, observation_period_end_date, period_type_concept_id)
SELECT ROW_NUMBER() OVER (ORDER BY person_id), person_id, MIN(d1), MAX(d2), 32817
FROM (
  SELECT person_id, visit_start_date AS d1, COALESCE(visit_end_date, visit_start_date) AS d2 FROM "visit_occurrence"
  UNION ALL
  SELECT person_id, condition_start_date AS d1, COALESCE(condition_end_date, condition_start_date) AS d2 FROM "condition_occurrence"
  UNION ALL
  SELECT person_id, drug_exposure_start_date AS d1, COALESCE(drug_exposure_end_date, drug_exposure_start_date) AS d2 FROM "drug_exposure"
  UNION ALL
  SELECT person_id, procedure_date AS d1, COALESCE(procedure_end_date, procedure_date) AS d2 FROM "procedure_occurrence"
  UNION ALL
  SELECT person_id, measurement_date AS d1, measurement_date AS d2 FROM "measurement"
) AS obs_span
GROUP BY person_id;

INSERT INTO "condition_era" (condition_era_id, person_id, condition_concept_id, condition_era_start_date, condition_era_end_date, condition_occurrence_count)
SELECT ROW_NUMBER() OVER (ORDER BY person_id, condition_concept_id), person_id, condition_concept_id, MIN(condition_start_date), MAX(COALESCE(condition_end_date, condition_start_date)), CAST(COUNT(*) AS INTEGER)
FROM "condition_occurrence"
WHERE condition_concept_id > 0
GROUP BY person_id, condition_concept_id;

INSERT INTO "drug_era" (drug_era_id, person_id, drug_concept_id, drug_era_start_date, drug_era_end_date, drug_exposure_count, gap_days)
SELECT ROW_NUMBER() OVER (ORDER BY person_id, drug_concept_id), person_id, drug_concept_id, MIN(drug_exposure_start_date), MAX(COALESCE(drug_exposure_end_date, drug_exposure_start_date)), CAST(COUNT(*) AS INTEGER), 0
FROM "drug_exposure"
WHERE drug_concept_id > 0
GROUP BY person_id, drug_concept_id;

INSERT INTO "cdm_source" (cdm_source_name, cdm_source_abbreviation, cdm_holder, source_description, cdm_etl_reference, source_release_date, cdm_release_date, cdm_version, cdm_version_concept_id, vocabulary_version)
SELECT 'showcase_sg_synthea_cdm_v54', 'RRABBIT', 'OHDSI Pure-R Toolchain', 'Compiled by rrabbit 0.2.0', 'https://github.com/lauyeehow1986-hub/rrabbit', CAST('2026-11-29' AS DATE), CAST('2026-11-29' AS DATE), 'v5.4', 756265, 'v5.0';
