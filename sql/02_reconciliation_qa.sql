-- ============================================================================
-- 02_reconciliation_qa.sql
-- Purpose: Reusable T-SQL reconciliation and data-quality validation suite
--          executed prior to publishing BC ED wait-time views to Tableau.
-- Note:    CIHI 90th-percentile ED wait times are non-additive quantiles;
--          checks verify fiscal-year completeness, CIHI suppression flags,
--          grain uniqueness, Facility-to-Health-Region integrity, and YoY
--          anomaly bounds rather than additive roll-up totals.
-- ============================================================================

USE HealthcareAnalytics;
GO

-- ----------------------------------------------------------------------------
-- CHECK 1: Fiscal-Year & Reporting-Level Completeness
-- Expected: 30 Facility rows + 6 Health region rows per fiscal year (180 total).
-- ----------------------------------------------------------------------------
SELECT
    Time_frame,
    Reporting_level,
    COUNT(*)                                                                    AS Total_Rows,
    SUM(CASE WHEN TRY_CAST(Metric_value AS DECIMAL(10, 2)) IS NOT NULL
             THEN 1 ELSE 0 END)                                                 AS Valid_Numeric_Rows,
    SUM(CASE WHEN LOWER(LTRIM(RTRIM(ISNULL(Metric_value, N'')))) = N'suppressed'
             THEN 1 ELSE 0 END)                                                 AS Suppressed_Rows,
    COUNT(DISTINCT Place_or_organization)                                       AS Distinct_Entities
FROM dbo.staging_cihi_wait_times
WHERE Province_territory = N'British Columbia'
  AND Reporting_level IN (N'Facility', N'Health region')
GROUP BY Time_frame, Reporting_level
ORDER BY Time_frame, Reporting_level;
GO

-- ----------------------------------------------------------------------------
-- CHECK 2: Non-Numeric / Suppressed Value Audit (TRY_CAST Failure Detection)
-- Surfaces all 14 CIHI 'Suppressed' rows and flags any unexpected strings.
-- ----------------------------------------------------------------------------
SELECT
    Time_frame,
    Reporting_level,
    Region                                                                      AS Health_Authority,
    Place_or_organization                                                       AS Entity_Name,
    Metric_value                                                                AS Raw_NonNumeric_Value
FROM dbo.staging_cihi_wait_times
WHERE Province_territory = N'British Columbia'
  AND TRY_CAST(Metric_value AS DECIMAL(10, 2)) IS NULL
ORDER BY Time_frame, Reporting_level, Region, Place_or_organization;
GO

-- ----------------------------------------------------------------------------
-- CHECK 3: Duplicate Grain-Key Detection (Expected: 0 Rows)
-- Ensures no duplicate records distort rankings or multi-year trends.
-- ----------------------------------------------------------------------------
SELECT
    Province_territory,
    Region,
    Place_or_organization,
    Reporting_level,
    Indicator,
    Indicator_segment,
    Segment_value,
    Time_frame,
    Metric,
    COUNT(*) AS Duplicate_Count
FROM dbo.staging_cihi_wait_times
WHERE Province_territory = N'British Columbia'
GROUP BY
    Province_territory,
    Region,
    Place_or_organization,
    Reporting_level,
    Indicator,
    Indicator_segment,
    Segment_value,
    Time_frame,
    Metric
HAVING COUNT(*) > 1
ORDER BY Duplicate_Count DESC;
GO

-- ----------------------------------------------------------------------------
-- CHECK 4: Facility-to-Health-Region Referential Integrity Audit
-- Verifies every BC facility maps cleanly to an existing Health region row
-- in the same fiscal year (also notes whether the regional benchmark is Suppressed).
-- ----------------------------------------------------------------------------
WITH Regional_Lookup AS (
    SELECT DISTINCT
        Region,
        Time_frame,
        CASE WHEN TRY_CAST(Metric_value AS DECIMAL(10, 2)) IS NULL
             THEN N'Suppressed' ELSE N'Numeric' END AS Region_Benchmark_Status
    FROM dbo.staging_cihi_wait_times
    WHERE Province_territory = N'British Columbia'
      AND Reporting_level = N'Health region'
),
Facility_Rows AS (
    SELECT DISTINCT
        Region,
        Place_or_organization,
        Time_frame
    FROM dbo.staging_cihi_wait_times
    WHERE Province_territory = N'British Columbia'
      AND Reporting_level = N'Facility'
)
SELECT
    f.Time_frame,
    f.Region                                        AS Facility_Health_Authority,
    COUNT(DISTINCT f.Place_or_organization)         AS Facility_Count,
    ISNULL(r.Region_Benchmark_Status, N'MISSING')   AS Regional_Benchmark_Status
FROM Facility_Rows f
LEFT JOIN Regional_Lookup r
    ON f.Region     = r.Region
   AND f.Time_frame = r.Time_frame
GROUP BY f.Time_frame, f.Region, r.Region_Benchmark_Status
ORDER BY f.Time_frame, f.Region;
GO

-- ----------------------------------------------------------------------------
-- CHECK 5: Year-over-Year Extreme Swing / Anomaly Flagging (LAG Window Function)
-- Flags single-year facility wait-time swings >= 1.50 hours for manual review.
-- ----------------------------------------------------------------------------
WITH Facility_Series AS (
    SELECT
        Region                                              AS Health_Authority,
        Place_or_organization                               AS Hospital_Name,
        Indicator,
        Time_frame,
        TRY_CAST(Metric_value AS DECIMAL(10, 2))            AS Wait_Time_Hours,
        LAG(TRY_CAST(Metric_value AS DECIMAL(10, 2))) OVER (
            PARTITION BY Region, Place_or_organization, Indicator
            ORDER BY Time_frame
        )                                                   AS Prior_Year_Hours
    FROM dbo.staging_cihi_wait_times
    WHERE Province_territory = N'British Columbia'
      AND Reporting_level = N'Facility'
      AND TRY_CAST(Metric_value AS DECIMAL(10, 2)) IS NOT NULL
)
SELECT
    Health_Authority,
    Hospital_Name,
    Time_frame,
    Prior_Year_Hours,
    Wait_Time_Hours,
    CAST(Wait_Time_Hours - Prior_Year_Hours AS DECIMAL(10, 2)) AS YoY_Change_Hours
FROM Facility_Series
WHERE Prior_Year_Hours IS NOT NULL
  AND ABS(Wait_Time_Hours - Prior_Year_Hours) >= 1.50
ORDER BY ABS(Wait_Time_Hours - Prior_Year_Hours) DESC, Time_frame;
GO

-- ----------------------------------------------------------------------------
-- CHECK 6: Consolidated Pre-Publication QA Gate Summary
-- ----------------------------------------------------------------------------
WITH Dupe_Check AS (
    SELECT COUNT(*) AS Issue_Count
    FROM (
        SELECT 1 AS x
        FROM dbo.staging_cihi_wait_times
        WHERE Province_territory = N'British Columbia'
        GROUP BY
            Province_territory, Region, Place_or_organization, Reporting_level,
            Indicator, Indicator_segment, Segment_value, Time_frame, Metric
        HAVING COUNT(*) > 1
    ) d
),
Unexpected_Text AS (
    SELECT COUNT(*) AS Issue_Count
    FROM dbo.staging_cihi_wait_times
    WHERE Province_territory = N'British Columbia'
      AND TRY_CAST(Metric_value AS DECIMAL(10, 2)) IS NULL
      AND LOWER(LTRIM(RTRIM(ISNULL(Metric_value, N'')))) <> N'suppressed'
),
Out_Of_Range AS (
    SELECT COUNT(*) AS Issue_Count
    FROM dbo.staging_cihi_wait_times
    WHERE Province_territory = N'British Columbia'
      AND TRY_CAST(Metric_value AS DECIMAL(10, 2)) IS NOT NULL
      AND (TRY_CAST(Metric_value AS DECIMAL(10, 2)) <= 0
           OR TRY_CAST(Metric_value AS DECIMAL(10, 2)) > 48)
),
Orphan_Regions AS (
    SELECT COUNT(*) AS Issue_Count
    FROM dbo.staging_cihi_wait_times f
    LEFT JOIN dbo.staging_cihi_wait_times r
        ON f.Region = r.Region
       AND f.Time_frame = r.Time_frame
       AND r.Reporting_level = N'Health region'
    WHERE f.Province_territory = N'British Columbia'
      AND f.Reporting_level = N'Facility'
      AND r.Region IS NULL
)
SELECT 'Duplicate Grain Keys'                   AS QA_Rule, Issue_Count,
       CASE WHEN Issue_Count = 0 THEN 'PASS' ELSE 'FAIL' END AS QA_Status FROM Dupe_Check
UNION ALL
SELECT 'Unexpected Non-Numeric (Non-Suppressed)' AS QA_Rule, Issue_Count,
       CASE WHEN Issue_Count = 0 THEN 'PASS' ELSE 'FAIL' END AS QA_Status FROM Unexpected_Text
UNION ALL
SELECT 'Out-of-Bounds Wait Time (<=0 or >48h)'  AS QA_Rule, Issue_Count,
       CASE WHEN Issue_Count = 0 THEN 'PASS' ELSE 'FAIL' END AS QA_Status FROM Out_Of_Range
UNION ALL
SELECT 'Orphan Facility Health Regions'         AS QA_Rule, Issue_Count,
       CASE WHEN Issue_Count = 0 THEN 'PASS' ELSE 'FAIL' END AS QA_Status FROM Orphan_Regions;
GO
