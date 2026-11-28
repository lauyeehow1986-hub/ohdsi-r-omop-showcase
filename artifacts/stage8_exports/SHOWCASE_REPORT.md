# OHDSI Pure-R + Singapore Harmonized OMOP CDM v5.4 End-to-End Showcase

This reproducible showcase runs all 8 stages of [`/ohdsi-r-omop-orchestrator`](https://github.com/lauyeehow1986-hub/ohdsi-r-omop-showcase#architecture) and [`/sg-omop-cdm-harmonizer`](https://github.com/lauyeehow1986-hub/ohdsi-r-omop-showcase#singapore-pdpa--hib-harmonization) using the three pure-R packages (**`rwhiterabbit`**, **`rusagi`**, **`rrabbit`**) plus **live Tier-3 `omophub` MCP** escalation on the open-source **Synthea EHR dataset** (`16` tables, `471,836` rows) and **OHDSI Eunomia ATHENA** vocabularies.

## 8-Stage Execution Summary

| Stage | Engine / Tooling | Key Verified Result |
| :--- | :--- | :--- |
| **1. Extract & Pseudonymize** | HMAC-SHA256 Vault (`OMOP_HMAC_SALT`) | `1171` patients pseudonymized in `29.48s` (`pseudonym_vault.csv` isolated from CDM) |
| **2. Safe Profile** | `rwhiterabbit` (`wr_pii_profile('sg')`, `min_cell=10`) | `16` tables (`471,836` rows) scanned in `22.85s`; `64` PII fields redacted; `SSN` extraction refused |
| **3. Clean & UCUM Normalize** | MCP `clean_and_audit_clinical_csv` | Drugs `42,989 -> 42,937` (`52` quarantined: `44` supplies, `8` dupes); Labs `299,697 -> 299,133` (`564` quarantined: `63` post-death >60d, `59` negative, `442` dupes; `148,653` UCUM normalized) |
| **4. Hybrid Automap (Offline `rusagi` + Live `omophub` MCP)** | `rusagi` (`sg` preset, `0.70` gate) + Tier-3 `omophub` MCP | Term coverage lifted **`516/526` (`98.1%`) -> `525/526` (`99.8%`)** across all 5 vocabularies; `S1234567A` NRIC -> `PHI_BLOCKED` (zero PHI sent to OMOPHub) |
| **5. Visit Stitch, CDM v5.4 & SG Harmonizer** | `rrabbit` + 24h Stitch + `/sg-omop-cdm-harmonizer` | `53,346` encounters -> `50,169` stitched visits (`3,177` collapsed); `450,939` CDM dry-run rows (`0` NULL / `0` orphans); all 6 SG assertion & HIB SHI enclave checks passed (`43.83s`) |
| **6. DQD + ACHILLES + Drift** | Blocking 16-check DQD + Official **OHDSI `DataQualityDashboard` 2.9.1** | **16 / 16 blocking PASS**; Official OHDSI DQD **`1,171 / 1,186` (`98.74%` evaluated, `99.37%` overall, `0` errors, `0` `fkDomain` violations)** in `249.4s`; persistent DB `18.262 MB` |
| **7. Phenotype & Cohorts** | Computable 365d Prior Obs Cohorts | Acute Respiratory `n = 997` (`89.97 / 1,000 PY`); Cardiometabolic `n = 459` (`28.87 / 1,000 PY`); overlap `n = 411` (`0.16s`) |
| **8. Disclosure & HealthDCAT-AP** | MCP `apply_small_cell_suppression(10)` + `generate_healthdcat_ap` | **`4` small strata (`5`, `8`) masked to `<10`** in `cohort_table1_suppressed.csv`; EHDS HealthDCAT-AP Release 8 JSON-LD emitted |

## Hybrid Tier-3 `omophub` MCP Escalations & Clinician HITL Overrides (20 Terms)

> **Zero-PHI Outbound DLP & k-Anonymity Guarantee:** Only aggregate non-PHI `source_code` and `source_label` strings surviving Stage 2 `min_cell_count = 10` were sent to `omophub` MCP. Zero patient IDs, zero dates, zero NRICs (`S1234567A` blocked at Stage 4), and zero clinical notes left local storage. Non-standard OMOP source concepts traversed `Maps to` relationships to verified Standard concepts (`standard_concept = 'S'`), while Clinician HITL review overrode compact-Eunomia fuzzy mismatches (`US`, `CR`, `metoprolol`, `Childbirth`, `DALY`).

| Reason | Source Vocab | Source Code | Source Label | Target Concept ID | Standard OMOP Name | Vocab / Domain | Method |
| :--- | :--- | :--- | :--- | ---: | :--- | :--- | :--- |
| `unmapped_in_eunomia` | `SYNTHEA_COND` | `15777000` | Prediabetes | **`37018196`** | Prediabetes | SNOMED / Condition | `get_concept_by_code+map_concept` |
| `unmapped_in_eunomia` | `SYNTHEA_DRUG` | `746030` | Atenolol 50 MG / Chlorthalidone 25 MG Oral Tablet | **`19127663`** | atenolol 50 MG / chlorthalidone 25 MG Oral Tablet [Tenoretic] | RxNorm / Drug | `get_concept_by_code` |
| `unmapped_in_eunomia` | `SYNTHEA_PROC` | `16335031000119103` | 16335031000119103 | **`36713048`** | High resolution computed tomography of chest without contrast | SNOMED / Procedure | `get_concept_by_code` |
| `unmapped_in_eunomia` | `SYNTHEA_PROC` | `169690007` | Rubella screening | **`4195645`** | Rubella screening test | SNOMED / Measurement | `get_concept_by_code+map_concept` |
| `unmapped_in_eunomia` | `SYNTHEA_PROC` | `434158009` | Transthoracic three dimensional ultrasonography of heart (procedure) | **`4199235`** | Transthoracic three dimensional ultrasonography of heart | SNOMED / Procedure | `get_concept_by_code` |
| `unmapped_in_eunomia` | `SYNTHEA_PROC` | `65588006` | Premature birth of newborn | **`36675035`** | Prematurity of infant | SNOMED / Condition | `get_concept_by_code+map_concept` |
| `unmapped_in_eunomia` | `SYNTHEA_MEAS` | `33914-3` | Glomerular filtration rate/1.73 sq M.predicted | **`46236952`** | Glomerular filtration rate [Volume Rate/Area] in Serum, Plasma or Blood by Creatinine-based formula (MDRD)/1.73 sq M | LOINC / Measurement | `get_concept_by_code+map_concept` |
| `unmapped_in_eunomia` | `SYNTHEA_MOD` | `DX` | Digital Radiography | **`4178367`** | Radiographic imaging procedure | SNOMED / Procedure | `semantic_search` |
| `unmapped_in_eunomia` | `SYNTHEA_MEAS` | `QALY` | QALY | **`4158643`** | Quality adjusted life years | SNOMED / Measurement | `search_concepts+semantic_search` |
| `unmapped_in_eunomia` | `SYNTHEA_MEAS` | `QOLS` | QOLS | **`4169330`** | Quality of life scale | SNOMED / Measurement | `search_concepts+semantic_search` |
| `hitl_override_fuzzy_drift` | `SYNTHEA_MOD` | `US` | Ultrasound | **`4037672`** | Ultrasonography | SNOMED / Procedure | `search_concepts+get_concept` |
| `hitl_override_fuzzy_drift` | `SYNTHEA_MOD` | `CR` | Computed Radiography | **`4056681`** | Plain X-ray | SNOMED / Procedure | `search_concepts+get_concept` |
| `hitl_override_fuzzy_drift` | `SYNTHEA_MEAS` | `DALY` | DALY | **`0`** | UNMAPPED_NO_OMOP_STANDARD |  /  | `search_concepts+semantic_search` |
| `hitl_override_fuzzy_drift` | `SYNTHEA_DRUG` | `999967` | amlodipine 5 MG / hydrochlorothiazide 12.5 MG / olmesartan medoxomil 20 MG Oral Tablet | **`40224172`** | amlodipine 5 MG / hydrochlorothiazide 12.5 MG / olmesartan medoxomil 20 MG Oral Tablet | RxNorm / Drug | `get_concept_by_code` |
| `hitl_override_fuzzy_drift` | `SYNTHEA_DRUG` | `429503` | Hydrochlorothiazide 12.5 MG | **`19106768`** | hydrochlorothiazide 12.5 MG Oral Tablet | RxNorm / Drug | `get_concept_by_code` |
| `hitl_override_fuzzy_drift` | `SYNTHEA_DRUG` | `866414` | 24 HR metoprolol succinate 100 MG Extended Release Oral Tablet | **`40166825`** | 24 HR metoprolol succinate 100 MG Extended Release Oral Tablet [Toprol] | RxNorm / Drug | `get_concept_by_code` |
| `hitl_override_fuzzy_drift` | `SYNTHEA_DRUG` | `235389` | Mestranol / Norethynodrel [Enovid] | **`40062928`** | mestranol / norethynodrel Oral Tablet | RxNorm / Drug | `get_concept_by_code+search_concepts` |
| `hitl_override_fuzzy_drift` | `SYNTHEA_PROC` | `167271000` | Urine protein test | **`4211845`** | Urine protein measurement | SNOMED / Measurement | `get_concept_by_code+map_concept` |
| `hitl_override_fuzzy_drift` | `SYNTHEA_PROC` | `66348005` | Childbirth | **`4128030`** | Delivery procedure | SNOMED / Procedure | `search_concepts` |
| `hitl_override_fuzzy_drift` | `SYNTHEA_PROC` | `433236007` | Transthoracic echocardiography | **`4335825`** | Transthoracic echocardiography | SNOMED / Procedure | `get_concept_by_code` |

## Before vs. After Source-Domain Standard Concept Coverage

| Synthea Source Domain | Total Clean Rows | Before (Clinically Valid Offline) | After (+ Live `omophub` MCP & HITL) | Newly Mapped Rows |
| :--- | ---: | ---: | ---: | ---: |
| `condition_occurrence` | 8,377 | 8,060 (`96.2%`) | **8,377 (`100.0%`)** | **+317** |
| `drug_exposure` | 42,937 | 35,056 (`81.7%`) | **42,937 (`100.0%`)** | **+7,881** |
| `procedure_occurrence` | 34,981 | 33,618 (`96.1%`) | **34,981 (`100.0%`)** | **+1,363** |
| `measurement` | 299,133 | 264,625 (`88.5%`) | **289,033 (`96.6%`)** | **+24,408** |
| `image_occurrence` | 855 | 328 (`38.4%`) | **855 (`100.0%`)** | **+527** |
| **Total Across 5 Source Domains** | **386,283** | **341,687 (`88.5%`)** | **376,183 (`97.4%`)** | **+34,496** |

## Post-`fkDomain` Routing OMOP CDM v5.4 Table Distribution

> Every clinical event was routed to its strict OMOP concept `domain_id` table (`0` `fkDomain` cross-domain violations across 386,286 rows; `13,809` Observation-domain findings moved cleanly into `observation`, incl. `3` SG-MEDIATOR harmonizer rows).

| OMOP CDM v5.4 Table | Post-Routing Rows | Mapped (`concept_id > 0`) | Coverage |
| :--- | ---: | ---: | ---: |
| `condition_occurrence` | 7,761 | 7,761 | **`100.00%`** |
| `drug_exposure` | 42,937 | 42,937 | **`100.00%`** |
| `procedure_occurrence` | 27,246 | 27,246 | **`100.00%`** |
| `measurement` | 293,678 | 283,578 | **`96.56%`** |
| `observation` | 13,809 | 13,809 | **`100.00%`** |
| `image_occurrence` | 855 | 855 | **`100.00%`** |
| **Total Across 6 Clinical/Imaging Tables** | **386,286** | **376,186** | **`97.39%`** |

## Official OHDSI `DataQualityDashboard` v2.9.1 Verification (CDM v5.4, `249.39s`)

- **Overall Evaluated Score:** **`1,171 / 1,186` (`98.74%`)** passed (`99.37%` incl. `1,198` N/A checks) with **`0` SQL execution errors** and **`0` `fkDomain` / PK / FK / required-column violations**.

| Category | Total | Evaluated | Passed | Failed | Not Applicable | Errors | Pass % (Evaluated) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Completeness** | 502 | 287 | 286 | 1 | 215 | 0 | **`99.65%`** |
| **Conformance** | 1,069 | 714 | 713 | 1 | 355 | 0 | **`99.86%`** |
| **Plausibility** | 813 | 185 | 172 | 13 | 628 | 0 | **`92.97%`** |

## 51-Term Uncoded Free-Text SG Benchmark (Zero Source Codes + `phi_action` Comparison)

| Strategy | Clinical Correct (48) | Clinical Accuracy | Total incl. Guards (51) | Runtime |
| :--- | ---: | ---: | ---: | ---: |
| **Raw Lexical Baseline (Usagi-style)** | 9 / 48 | **`18.8%`** | 12 / 51 (`23.5%`) | `0.14s` |
| **Offline rusagi v0.2.1 (SG Air-Gapped)** | 40 / 48 | **`83.3%`** | 43 / 51 (`84.3%`) | `0.11s` |
| **Hybrid rusagi v0.2.1 + OMOPHub MCP** | 46 / 48 | **`95.8%`** | 49 / 51 (`96.1%`) | `0.15s` |

## Disclosure-Controlled Cohort Table 1 (`min_cell_count = 10` PDPA/TRUST)

| Cohort | Sex | Race | Person Count (Suppressed) | Mean Age |
| :--- | :--- | :--- | :--- | :--- |
| Acute Respiratory | Female | White | **422** | 36.6 |
| Acute Respiratory | Male | White | **394** | 36.1 |
| Acute Respiratory | Male | Black | **47** | 38.9 |
| Acute Respiratory | Female | Black | **43** | 34.3 |
| Acute Respiratory | Male | Asian | **40** | 36.1 |
| Acute Respiratory | Female | Asian | **38** | 41.3 |
| Acute Respiratory | Male | Other | **<10** | 54.5 |
| Acute Respiratory | Female | Other | **<10** | 34.6 |
| Cardiometabolic | Female | White | **208** | 26.3 |
| Cardiometabolic | Male | White | **156** | 26.4 |
| Cardiometabolic | Female | Asian | **24** | 33.0 |
| Cardiometabolic | Female | Black | **22** | 23.5 |
| Cardiometabolic | Male | Asian | **21** | 25.9 |
| Cardiometabolic | Male | Black | **15** | 25.9 |
| Cardiometabolic | Male | Other | **<10** | 29.6 |
| Cardiometabolic | Female | Other | **<10** | 29.0 |

