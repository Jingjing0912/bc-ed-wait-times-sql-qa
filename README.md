# BC Emergency Department Wait Times — SQL ETL, Data Quality & Tableau Analytics

[![Tableau Public Dashboard](https://img.shields.io/badge/Tableau%20Public-Live%20Interactive%20Dashboard-E97627?logo=tableau&logoColor=white)](https://public.tableau.com/app/profile/jingjing.zhang6933/viz/BCEmergencyDepartmentWaitTimesDashboard/BCEmergencyDepartmentWaitTimesAnalytics)
[![MS SQL Server](https://img.shields.io/badge/MS%20SQL%20Server-T--SQL-CC2927?logo=microsoftsqlserver&logoColor=white)](#repository-structure)
[![Python](https://img.shields.io/badge/Python-Pandas%20ETL-3776AB?logo=python&logoColor=white)](#repository-structure)

End-to-end **Python + Microsoft SQL Server (T-SQL) + Tableau** analytics pipeline transforming **5 fiscal years (`FY 2021–2022` to `FY 2025–2026`)** of publicly reported Canadian Institute for Health Information (CIHI) Emergency Department (ED) wait-time data across **30 British Columbia hospitals and 6 BC Health Authorities (180 total records)** into validated relational staging tables, reusable T-SQL quality assurance scripts, and an interactive benchmarking dashboard.

> **Live Interactive Dashboard:** [BC Emergency Department Wait Times Dashboard (Tableau Public)](https://public.tableau.com/app/profile/jingjing.zhang6933/viz/BCEmergencyDepartmentWaitTimesDashboard/BCEmergencyDepartmentWaitTimesAnalytics)

---

## Architecture & Data Pipeline

```mermaid
flowchart LR
    A["Raw CIHI Extract<br/>data/cihi_ed_data.csv<br/>(180 BC rows, 5 FYs)"] --> B["python/clean_data.py<br/>Header & dash normalization,<br/>Suppressed/null audit, UTF-16 export"]
    B --> C["sql/01_create_tables.sql<br/>Typed NVARCHAR staging table,<br/>nonclustered index & BULK INSERT"]
    C --> D["sql/02_reconciliation_qa.sql<br/>6 reusable T-SQL QA gates<br/>(completeness, 14 Suppressed rows, dupes, YoY)"]
    D --> E["sql/03_analysis_views.sql<br/>Curated BC views using CTEs,<br/>LAG() YoY & DENSE_RANK() rankings"]
    E --> F["Tableau Public Dashboard<br/>Regional KPIs, 5-year trends &<br/>hospital bottleneck rankings"]
```

---

## Verified Analytical Findings (British Columbia, FY 2021–2022 to 2025–2026)

**Indicator:** *Emergency Department Wait Time for Physician Initial Assessment* (`90th percentile`, in `Hours`)

### 1. Regional Health Authority Benchmarks (90th Percentile, Hours)

| BC Health Authority | FY 2021–2022 | FY 2022–2023 | FY 2023–2024 | FY 2024–2025 | FY 2025–2026 | 5-Year Shift |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Island Health** | 3.2 | 3.9 | 4.7 | 5.7 | **5.6** | +2.4 hrs |
| **Fraser Health** | 3.8 | 4.5 | 4.9 | 5.8 | **5.5** | +1.7 hrs |
| **PHSA** | *Suppressed* | 5.4 | 5.0 | 5.6 | **4.7** | -0.7 hrs *(vs. FY 22–23)* |
| **Vancouver Coastal Health** | 3.0 | 3.5 | 3.5 | 3.4 | **3.4** | +0.4 hrs |
| **Interior Health** | *Suppressed* | *Suppressed* | *Suppressed* | *Suppressed* | *Suppressed* | — |
| **Northern Health** | *Suppressed* | *Suppressed* | *Suppressed* | *Suppressed* | *Suppressed* | — |

### 2. Hospital Bottleneck Concentration (FY 2025–2026)

* **6 of BC's 8 longest-wait hospitals** are concentrated in **Fraser Health**, led provincially by **Abbotsford Regional Hospital and Cancer Centre (8.7 hrs)**, followed by Island Health's **Victoria General (8.4 hrs)** and **Royal Jubilee (7.3 hrs)**, then Fraser Health's **Eagle Ridge (6.2 hrs)**, **Langley Memorial (6.1 hrs)**, **Royal Columbian (6.1 hrs)**, **Peace Arch (6.0 hrs)**, and **Mission Memorial (5.5 hrs)**.
* **Regional Disparity:** Fraser Health's regional 90th-percentile wait time (**5.5 hrs** in FY 2025–2026; down slightly from **5.8 hrs** in FY 2024–2025, up sharply from **3.8 hrs** in FY 2021–2022) remains **2.1 hours higher** than Vancouver Coastal Health (**3.4 hrs**).

---

## Real-World Data Quality Challenges Solved

1. **Non-Numeric CIHI Suppression (`14` of `180` rows = `'Suppressed'`):** Raw CIHI records contain literal `'Suppressed'` strings (e.g., Interior Health and Northern Health regional aggregates across all 5 years, Burnaby Hospital in FY 2021–2023, and BC Children's Hospital / PHSA in FY 2021–2022). Using `TRY_CAST(Metric_value AS DECIMAL(10, 2))` combined with `sql/02_reconciliation_qa.sql` audits every suppressed entry explicitly rather than failing on load or coercing suppressed values to `0.0`.
2. **Unicode Encoding & Special Characters in SQL Server `BULK INSERT`:** Raw UTF-8 CIHI exports include Unicode en-dashes (`2021–2022`), em-dashes, and curly apostrophes (e.g., `BC Children’s Hospital`). `python/clean_data.py` normalizes fiscal-year hyphens and exports a clean UTF-16 CSV for lossless SQL Server staging.
3. **Non-Additive Quantile Guardrail:** Because 90th-percentile wait times are non-additive order statistics, facility figures cannot be summed or averaged to reproduce Health Authority totals. `sql/02_reconciliation_qa.sql` enforces strict separation between `Reporting_level = 'Facility'` (`150` rows) and `Reporting_level = 'Health region'` (`30` rows), validating completeness, grain uniqueness, regional key alignment, and YoY anomaly bounds instead.

---

## Repository Structure

```text
bc-ed-wait-times-sql-qa/
├── README.md                      # Project overview, architecture, verified findings & setup
├── requirements.txt               # Python dependency (pandas)
├── .gitignore                     # Excludes .venv/, local SQL Server .mdf/.ldf binaries & temp CSVs
├── data/
│   └── cihi_ed_data.csv           # Public CIHI BC extract (180 rows, FY 2021–2022 to 2025–2026)
├── docs/
│   └── DATA_DICTIONARY.md         # 17-column staging schema, 3 curated views & metric guardrails
├── python/
│   └── clean_data.py              # Text/header normalization, pre-load QA profile & UTF-16 export
└── sql/
    ├── 01_create_tables.sql       # HealthcareAnalytics DB, NVARCHAR staging schema, index & BULK INSERT
    ├── 02_reconciliation_qa.sql   # 6 reusable T-SQL QA checks & Pass/Fail publication gate
    └── 03_analysis_views.sql      # Curated BI views (CTEs, LAG YoY deltas, DENSE_RANK bottlenecks)
```

---

## How to Reproduce Locally

1. **Install Python dependency & run ETL preprocessing:**
   ```bash
   pip install -r requirements.txt
   python python/clean_data.py
   ```
   *(Reads `data/cihi_ed_data.csv`, prints the pre-load QA audit summary, and writes `data/cihi_ed_data_utf16.csv` for SQL Server.)*

2. **Execute the T-SQL pipeline in Microsoft SQL Server** (SSMS, Azure Data Studio, or SQL Server Docker container mounting `data/` to `/var/opt/mssql/data/`):
   1. `sql/01_create_tables.sql` — Creates `HealthcareAnalytics`, builds `dbo.staging_cihi_wait_times` with a nonclustered index, and bulk-loads all 180 rows.
   2. `sql/02_reconciliation_qa.sql` — Runs all 6 reconciliation and anomaly checks (verifying 180 staged rows, 166 numeric + 14 `'Suppressed'`, 0 duplicate grain keys, 0 orphan health regions, and YoY facility swings `>= 1.5 hrs`).
   3. `sql/03_analysis_views.sql` — Creates curated analytical views (`dbo.vw_bc_ed_wait_times`, `dbo.vw_bc_ed_regional_yoy`, `dbo.vw_bc_ed_hospital_bottlenecks`) powering Tableau.

---

## Author

**Jingjing Zhang** — Data & Business Intelligence Analyst (Burnaby, BC)  
[GitHub](https://github.com/Jingjing0912) · [LinkedIn](https://www.linkedin.com/in/jingjing-zhang-data) · [Tableau Public](https://public.tableau.com/app/profile/jingjing.zhang6933)
