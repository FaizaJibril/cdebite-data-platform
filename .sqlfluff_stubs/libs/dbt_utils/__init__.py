"""Lint-only stand-in for dbt_utils macros used in models."""


def date_spine(**kwargs):
    return "select '2026-01-01'::date as date_day"
