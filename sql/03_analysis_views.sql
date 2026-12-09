-- ============================================================================
-- 03_analysis_views.sql
-- Purpose: Curated T-SQL analytical views powering the BC Emergency Department
--          Wait Times Tableau dashboard (base dataset, regional YoY trends,
--          and hospital-level bottleneck rankings).
-- Target:  Microsoft SQL Server (T-SQL)
-- ============================================================================

USE HealthcareAnalytics;
GO

-- ----------------------------------------------------------------------------
-- VIEW 1: Base Curated BC ED Wait Times View
-- Separates Facility and Health region rows cleanly; filters out CIHI 'Suppressed'
-- rows via TRY_CAST without coercing missing values to zero.
-- ----------------------------------------------------------------------------
DROP VIEW IF EXISTS dbo.vw_bc_ed_wait_times;
GO

CREATE VIEW dbo.vw_bc_ed_wait_times AS
SELECT
    Place_or_organization                                           AS Entity_Name,
    REPLACE(Region, N' (B.C.)', N'')                                AS Health_Authority,
    Reporting_level,
    Indicator,
    Time_frame,
    Metric,
    TRY_CAST(Metric_value AS DECIMAL(10, 2))                        AS Wait_Time_Hours,
    Unit_of_measure,
    Refresh_date
FROM dbo.staging_cihi_wait_times
WHERE Province_territory = N'British Columbia'
  AND Reporting_level IN (N'Facility', N'Health region')
  AND TRY_CAST(Metric_value AS DECIMAL(10, 2)) IS NOT NULL;
GO

-- ----------------------------------------------------------------------------
-- VIEW 2: BC Regional Health Authority Year-over-Year Wait Time Trends
-- Uses CTE + LAG() + FIRST_VALUE() window functions to quantify YoY and 5-year shifts.
-- ----------------------------------------------------------------------------
DROP VIEW IF EXISTS dbo.vw_bc_ed_regional_yoy;
GO

CREATE VIEW dbo.vw_bc_ed_regional_yoy AS
WITH Regional_Base AS (
    SELECT
        Health_Authority,
        Indicator,
        Time_frame,
        Wait_Time_Hours,
        Unit_of_measure,
        LAG(Wait_Time_Hours) OVER (
            PARTITION BY Health_Authority, Indicator
            ORDER BY Time_frame
        ) AS Prior_Year_Hours,
        FIRST_VALUE(Wait_Time_Hours) OVER (
            PARTITION BY Health_Authority, Indicator
            ORDER BY Time_frame
        ) AS First_Reported_FY_Hours
    FROM dbo.vw_bc_ed_wait_times
    WHERE Reporting_level = N'Health region'
)
SELECT
    Health_Authority,
    Indicator,
    Time_frame,
    Wait_Time_Hours,
    Prior_Year_Hours,
    CAST(Wait_Time_Hours - Prior_Year_Hours AS DECIMAL(10, 2))          AS YoY_Delta_Hours,
    CAST(
        (Wait_Time_Hours - Prior_Year_Hours) * 100.0
        / NULLIF(Prior_Year_Hours, 0)
        AS DECIMAL(10, 1)
    )                                                                   AS YoY_Delta_Pct,
    CAST(Wait_Time_Hours - First_Reported_FY_Hours AS DECIMAL(10, 2))   AS Change_Since_Baseline_Hours,
    Unit_of_measure
FROM Regional_Base;
GO

-- ----------------------------------------------------------------------------
-- VIEW 3: Hospital-Level Bottleneck Rankings vs. Regional Benchmark
-- Uses DENSE_RANK() + LEFT JOIN to Health region benchmarks to surface outliers.
-- ----------------------------------------------------------------------------
DROP VIEW IF EXISTS dbo.vw_bc_ed_hospital_bottlenecks;
GO

CREATE VIEW dbo.vw_bc_ed_hospital_bottlenecks AS
WITH Hospital_Ranked AS (
    SELECT
        f.Time_frame,
        f.Health_Authority,
        REPLACE(f.Entity_Name, N' (B.C.)', N'')                         AS Hospital_Name,
        f.Indicator,
        f.Wait_Time_Hours                                               AS Hospital_Wait_Hours,
        r.Wait_Time_Hours                                               AS Regional_Benchmark_Hours,
        CAST(f.Wait_Time_Hours - r.Wait_Time_Hours AS DECIMAL(10, 2))   AS Gap_Vs_Region_Hours,
        DENSE_RANK() OVER (
            PARTITION BY f.Time_frame, f.Indicator
            ORDER BY f.Wait_Time_Hours DESC
        )                                                               AS Provincial_Wait_Rank
    FROM dbo.vw_bc_ed_wait_times f
    LEFT JOIN dbo.vw_bc_ed_wait_times r
        ON f.Health_Authority = r.Health_Authority
       AND f.Time_frame       = r.Time_frame
       AND f.Indicator        = r.Indicator
       AND r.Reporting_level  = N'Health region'
    WHERE f.Reporting_level = N'Facility'
)
SELECT
    Time_frame,
    Provincial_Wait_Rank,
    Health_Authority,
    Hospital_Name,
    Indicator,
    Hospital_Wait_Hours,
    Regional_Benchmark_Hours,
    Gap_Vs_Region_Hours,
    CASE WHEN Provincial_Wait_Rank <= 8 THEN 1 ELSE 0 END AS Is_Top_8_Longest_Wait
FROM Hospital_Ranked;
GO

-- Verification previews (latest fiscal year regional benchmarks & top 10 longest-wait hospitals)
SELECT *
FROM dbo.vw_bc_ed_regional_yoy
WHERE Time_frame = N'2025-2026'
ORDER BY Wait_Time_Hours DESC;

SELECT TOP 10 *
FROM dbo.vw_bc_ed_hospital_bottlenecks
WHERE Time_frame = N'2025-2026'
ORDER BY Provincial_Wait_Rank ASC, Hospital_Name ASC;
GO
