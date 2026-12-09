# Data Dictionary — BC Emergency Department Wait Times Pipeline

**Source:** Canadian Institute for Health Information (CIHI) publicly reported Emergency Department (ED) wait-time dataset  
**Indicator:** *Emergency Department Wait Time for Physician Initial Assessment* (`90th percentile`, `Hours`)  
**Scope:** British Columbia (`Province_territory = 'British Columbia'`), 30 Hospitals (`Facility`, 150 rows) + 6 Health Authorities (`Health region`, 30 rows) = **180 total rows**  
**Fiscal Years:** `2021-2022` through `2025-2026` (5 fiscal years; refresh date `2026-09-21`)  
**Database Engine:** Microsoft SQL Server (`HealthcareAnalytics`)

---

## 1. Staging Table: `dbo.staging_cihi_wait_times`

| Column Name | SQL Type | Role | Description & Observed Values |
| :--- | :--- | :--- | :--- |
| `Place_or_organization` | `NVARCHAR(255)` | Entity Key | Hospital name (for `Facility` rows, e.g., `Abbotsford Regional Hospital and Cancer Centre (B.C.)`) or Health Authority name (for `Health region` rows) |
| `Province_territory` | `NVARCHAR(100)` | Geography Key | Province label (`'British Columbia'` across all 180 BC extract rows) |
| `Region` | `NVARCHAR(150)` | Regional Key | BC Health Authority (`Fraser Health (B.C.)`, `Island Health (B.C.)`, `Vancouver Coastal Health (B.C.)`, `Interior Health (B.C.)`, `Northern Health (B.C.)`, `Provincial Health Services Authority (B.C.)`) |
| `Reporting_level` | `NVARCHAR(50)` | Grain Level | Exact CIHI hierarchy level: `'Facility'` (150 rows) or `'Health region'` (30 rows) — strictly separated in all analytical views |
| `Indicator` | `NVARCHAR(255)` | Metric Key | `'Emergency Department Wait Time for Physician Initial Assessment'` |
| `Measure_type` | `NVARCHAR(100)` | Attribute | `'Indicator'` |
| `Indicator_segment` | `NVARCHAR(150)` | Segment Key | Stratification dimension (`'Not applicable'` for overall indicator) |
| `Segment_value` | `NVARCHAR(150)` | Segment Value | Subgroup label (`'Not applicable'` for overall indicator) |
| `Time_scale` | `NVARCHAR(50)` | Time Attribute | `'Fiscal year'` |
| `Time_frame` | `NVARCHAR(50)` | Time Key | `'2021-2022'` through `'2025-2026'` (raw Unicode en-dashes `–` normalized to ASCII `-` in `python/clean_data.py`) |
| `Metric` | `NVARCHAR(150)` | Sub-metric Key | `'90th percentile'` |
| `Main_metric` | `NVARCHAR(50)` | Flag | `'Yes'` |
| `Metric_value` | `NVARCHAR(50)` | Raw Measure | String value: 166 numeric hour values (`1.5`–`8.7`) and 14 literal `'Suppressed'` rows |
| `Unit_of_measure` | `NVARCHAR(50)` | Unit | `'Hours'` |
| `Confidence_interval_lower_limit` | `NVARCHAR(50)` | Raw CI Bound | Blank / `NULL` for 90th-percentile indicator |
| `Confidence_interval_upper_limit` | `NVARCHAR(50)` | Raw CI Bound | Blank / `NULL` for 90th-percentile indicator |
| `Refresh_date` | `NVARCHAR(50)` | Metadata | CIHI data refresh date (`'2026-09-21'`) |

---

## 2. Curated Analytical Views (`sql/03_analysis_views.sql`)

| View Name | Grain | Key Derived Columns |
| :--- | :--- | :--- |
| `dbo.vw_bc_ed_wait_times` | Valid numeric BC rows (`166` rows: `147` Facility + `19` Health region) | `Health_Authority` (cleaned of ` (B.C.)` suffix), `Wait_Time_Hours` (`DECIMAL(10,2)` via `TRY_CAST`) |
| `dbo.vw_bc_ed_regional_yoy` | Health Authority × Fiscal Year (`19` numeric regional rows) | `Prior_Year_Hours` (`LAG`), `YoY_Delta_Hours`, `YoY_Delta_Pct` (`NULLIF` safe division), `Change_Since_Baseline_Hours` (`FIRST_VALUE`) |
| `dbo.vw_bc_ed_hospital_bottlenecks` | Hospital × Fiscal Year (`147` numeric facility rows) | `Regional_Benchmark_Hours` (`LEFT JOIN` on `Health_Authority` & `Time_frame`), `Gap_Vs_Region_Hours`, `Provincial_Wait_Rank` (`DENSE_RANK`), `Is_Top_8_Longest_Wait` |

---

## 3. Data Quality & Methodological Guardrails

* **CIHI Suppression (`14` rows):** `'Suppressed'` occurs when CIHI suppresses incomplete or small-sample regional/site reporting (all 5 years for Interior Health and Northern Health regional totals; FY 2021–2023 for Burnaby Hospital; FY 2021–2022 for PHSA and BC Children's Hospital). Views filter suppressed records cleanly via `TRY_CAST(...) IS NOT NULL` instead of replacing with `0`.
* **Non-Additive Quantiles:** 90th-percentile wait times are order statistics and cannot be summed or averaged across hospitals to calculate a Health Authority figure. Always query `Reporting_level = 'Health region'` directly for official regional benchmarks.
