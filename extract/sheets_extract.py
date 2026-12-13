"""Extract the 4 Google Sheets trackers to the raw S3 layer.

Each sheet is shared (Viewer) with the pipeline's service account. The extractor lists
the spreadsheets it can see through the Drive API (optionally inside one folder) and
matches each to an entity by file name, so replacing a sheet needs no config change.

Sheets are static, so each run is a full snapshot. Column names are normalised to
snake_case; values stay strings so nothing is lost before dbt cleans them.
"""

from __future__ import annotations

import argparse
import logging
import os
from datetime import datetime, timezone

import gspread
import pandas as pd

from extract.common import add_metadata, to_snake_case, write_raw_parquet

log = logging.getLogger("sheets_extract")

SOURCE = "google_sheets"
SA_FILE = os.environ.get("GOOGLE_SERVICE_ACCOUNT_FILE", "credentials/google_service_account.json")
# Optional: restrict discovery to one Drive folder. Empty = every spreadsheet shared
# with the service account (it can only ever see what was explicitly shared with it).
FOLDER_ID = os.environ.get("GOOGLE_SHEETS_FOLDER_ID") or None

# entity -> keyword that must appear in the spreadsheet's file name (case-insensitive).
# Keywords tolerate the source's own typo ('restuarant').
ENTITY_KEYWORDS = {
    "courier_shifts": "courier_shift",
    "promos": "promo",
    "commission_contracts": "commission",
    "support_refunds": "refund",
}

SPREADSHEET_MIME = "application/vnd.google-apps.spreadsheet"


def find_sheets(gc: gspread.Client) -> dict[str, str]:
    """Return {entity: spreadsheet_id} for the Google Sheets shared with the service account."""
    files = gc.list_spreadsheet_files(folder_id=FOLDER_ID)
    found: dict[str, str] = {}
    for entity, keyword in ENTITY_KEYWORDS.items():
        matches = [f for f in files if keyword in f["name"].lower().replace(" ", "_")]
        if len(matches) != 1:
            names = [f["name"] for f in files]
            raise RuntimeError(f"{entity}: expected 1 sheet matching '{keyword}', found {len(matches)} in {names}")
        found[entity] = matches[0]["id"]
        log.info("%s -> '%s' (%s)", entity, matches[0]["name"], matches[0]["id"])
    return found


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
    gc = gspread.service_account(filename=SA_FILE)
    sheet_ids = find_sheets(gc)
    for entity in entities:
        df = read_sheet(gc, sheet_ids[entity])
        df = add_metadata(df, f"gsheets.{entity}", run_id)
        write_raw_parquet(df, SOURCE, entity, run_id, load_date)
        log.info("%s: %s rows extracted", entity, len(df))


if __name__ == "__main__":
    now = datetime.now(timezone.utc)
    p = argparse.ArgumentParser()
    p.add_argument("--entities", nargs="*", default=list(ENTITY_KEYWORDS))
    p.add_argument("--run-id", default=now.strftime("manual__%Y%m%dT%H%M%S"))
    p.add_argument("--load-date", default=now.strftime("%Y-%m-%d"))
    a = p.parse_args()
    main(a.entities, a.run_id, a.load_date)
