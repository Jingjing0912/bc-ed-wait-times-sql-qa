"""
ETL preprocessing script for publicly reported CIHI Emergency Department wait-time extracts.

Purpose:
1. Normalize source column names to align cleanly with `dbo.staging_cihi_wait_times`.
2. Normalize Unicode en-dashes in fiscal-year labels (e.g., `2025–2026` -> `2025-2026`)
   while preserving accented/special Canadian hospital names via UTF-16 output so
   Microsoft SQL Server BULK INSERT loads without garbled characters.
3. Run pre-load data quality profiling (row count, reporting-level breakdown,
   numeric vs. CIHI 'Suppressed' counts, and duplicate grain-key check).
4. Write a clean UTF-16 CSV ready for `sql/01_create_tables.sql`.

Usage:
    python python/clean_data.py
    python python/clean_data.py --input data/cihi_ed_data.csv --output data/cihi_ed_data_utf16.csv
"""

from __future__ import annotations

import argparse
from pathlib import Path
import pandas as pd

EXPECTED_COLUMNS = [
    "Place_or_organization",
    "Province_territory",
    "Region",
    "Reporting_level",
    "Indicator",
    "Measure_type",
    "Indicator_segment",
    "Segment_value",
    "Time_scale",
    "Time_frame",
    "Metric",
    "Main_metric",
    "Metric_value",
    "Unit_of_measure",
    "Confidence_interval_lower_limit",
    "Confidence_interval_upper_limit",
    "Refresh_date",
]

GRAIN_KEY_COLUMNS = [
    "Province_territory",
    "Region",
    "Place_or_organization",
    "Reporting_level",
    "Indicator",
    "Indicator_segment",
    "Segment_value",
    "Time_frame",
    "Metric",
]


def normalize_column_name(col: str) -> str:
    """Convert raw CIHI CSV headers to clean SQL staging column names."""
    cleaned = col.strip().replace("/", "_").replace("-", "_").replace(" ", "_")
    while "__" in cleaned:
        cleaned = cleaned.replace("__", "_")
    aliases = {
        "Place_organization": "Place_or_organization",
        "Province_or_territory": "Province_territory",
    }
    return aliases.get(cleaned, cleaned)


def clean_text_values(df: pd.DataFrame) -> pd.DataFrame:
    """Trim whitespace and normalize fiscal-year en-dashes to standard ASCII hyphens."""
    df = df.copy()
    for col in df.columns:
        df[col] = (
            df[col]
            .astype("string")
            .str.replace("\u00a0", " ", regex=False)
            .str.strip()
        )
    if "Time_frame" in df.columns:
        df["Time_frame"] = (
            df["Time_frame"]
            .str.replace("\u2013", "-", regex=False)  # en-dash -> ASCII hyphen
            .str.replace("\u2014", "-", regex=False)  # em-dash -> ASCII hyphen
        )
    return df


def profile_dataframe(df: pd.DataFrame) -> dict[str, int]:
    """Compute pre-load quality metrics for logging and reconciliation."""
    numeric_vals = pd.to_numeric(df["Metric_value"], errors="coerce")
    suppressed_mask = df["Metric_value"].fillna("").str.lower().eq("suppressed")
    available_grain = [c for c in GRAIN_KEY_COLUMNS if c in df.columns]

    return {
        "total_rows": len(df),
        "bc_rows": int(df["Province_territory"].eq("British Columbia").sum()),
        "facility_rows": int(df["Reporting_level"].eq("Facility").sum()),
        "health_region_rows": int(df["Reporting_level"].eq("Health region").sum()),
        "valid_numeric_rows": int(numeric_vals.notna().sum()),
        "suppressed_rows": int(suppressed_mask.sum()),
        "duplicate_grain_rows": int(df.duplicated(subset=available_grain).sum()),
    }


def run_etl(input_path: Path, output_path: Path) -> None:
    """Read raw UTF-8 CIHI CSV, normalize text/headers, log QA summary, and export UTF-16 CSV."""
    if not input_path.exists():
        raise FileNotFoundError(f"Input CIHI CSV not found: {input_path}")

    df = pd.read_csv(input_path, encoding="utf-8-sig", dtype="string")
    df.columns = [normalize_column_name(c) for c in df.columns]
    df = clean_text_values(df)

    missing_cols = [c for c in EXPECTED_COLUMNS if c not in df.columns]
    if missing_cols:
        raise ValueError(f"Source extract is missing expected columns: {missing_cols}")

    stats = profile_dataframe(df)
    print("=== CIHI ED Wait Times Pre-Load Audit Summary ===")
    for key, value in stats.items():
        print(f"  {key}: {value:,}")

    if stats["duplicate_grain_rows"] > 0:
        print(f"[WARN] Detected {stats['duplicate_grain_rows']} duplicate grain rows.")

    output_path.parent.mkdir(parents=True, exist_ok=True)
    # Export UTF-16 so SQL Server BULK INSERT preserves special characters in Canadian hospital names
    df.to_csv(output_path, encoding="utf-16", index=False)
    print(f"[OK] Wrote cleaned UTF-16 extract to: {output_path}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Clean and profile CIHI ED wait-time CSV before MS SQL Server BULK INSERT."
    )
    parser.add_argument(
        "--input",
        type=Path,
        default=Path("data/cihi_ed_data.csv"),
        help="Path to raw UTF-8 CIHI CSV extract.",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("data/cihi_ed_data_utf16.csv"),
        help="Destination path for cleaned UTF-16 CSV.",
    )
    return parser.parse_args()


if __name__ == "__main__":
    args = parse_args()
    run_etl(args.input, args.output)
