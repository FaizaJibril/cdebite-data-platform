"""Extract the 4 Google Sheets trackers to the raw S3 layer.

Sheets are static, so each run is a full snapshot. Column names are normalised to
snake_case (sheets often have 'Promo Code ', 'Commission %', etc.); values are kept
as strings so nothing is lost before dbt cleans them.
"""

from __future__ import annotations

import argparse
import json
import logging
import os
from datetime import datetime, timezone

import gspread
import pandas as pd

from extract.common import add_metadata, to_snake_case, write_raw_parquet

log = logging.getLogger("sheets_extract")

SOURCE = "google_sheets"
SA_FILE = os.environ.get("GOOGLE_SERVICE_ACCOUNT_FILE", "credentials/google_service_account.json")

# entity name -> spreadsheet ID. Set GOOGLE_SHEETS as JSON in .env, e.g.
# GOOGLE_SHEETS={"promotions": "1AbC...", "restaurant_contracts": "1XyZ..."}
SHEETS: dict[str, str] = json.loads(os.environ.get("GOOGLE_SHEETS", "{}"))


def read_sheet(gc: gspread.Client, spreadsheet_id: str) -> pd.DataFrame:
    ws = gc.open_by_key(spreadsheet_id).sheet1
    rows = ws.get_all_values()
    if not rows:
        return pd.DataFrame()
    header = [to_snake_case(h) or f"column_{i}" for i, h in enumerate(rows[0])]
    df = pd.DataFrame(rows[1:], columns=header)
    df = df.replace("", pd.NA).dropna(how="all")  # drop fully blank rows
    return df.astype("string")


def main(entities: list[str], run_id: str, load_date: str) -> None:
    if not SHEETS:
        raise SystemExit("GOOGLE_SHEETS is not set in .env")
    gc = gspread.service_account(filename=SA_FILE)
    for entity in entities:
        df = read_sheet(gc, SHEETS[entity])
        df = add_metadata(df, f"gsheets.{entity}", run_id)
        write_raw_parquet(df, SOURCE, entity, run_id, load_date)
        log.info("%s: %s rows extracted", entity, len(df))


if __name__ == "__main__":
    now = datetime.now(timezone.utc)
    p = argparse.ArgumentParser()
    p.add_argument("--entities", nargs="*", default=list(SHEETS))
    p.add_argument("--run-id", default=now.strftime("manual__%Y%m%dT%H%M%S"))
    p.add_argument("--load-date", default=now.strftime("%Y-%m-%d"))
    a = p.parse_args()
    main(a.entities, a.run_id, a.load_date)
