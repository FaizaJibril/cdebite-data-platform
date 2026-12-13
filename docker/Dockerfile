# CDEBite pipeline image: Airflow + extractors + dbt, all code baked in.
FROM apache/airflow:3.4.1-python3.12

# dbt lives in its own virtualenv so its dependencies never clash with Airflow's.
USER root
RUN python -m venv /opt/dbt-venv \
    && /opt/dbt-venv/bin/pip install --no-cache-dir "dbt-core>=1.10,<1.13" "dbt-snowflake>=1.10,<1.13" \
    && chown -R airflow: /opt/dbt-venv
USER airflow

# Install with Airflow's official constraints so our packages never upgrade
# Airflow's own dependencies to untested versions.
ARG AIRFLOW_VERSION=3.4.1
ARG PYTHON_VERSION=3.12
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir "apache-airflow==${AIRFLOW_VERSION}" -r /tmp/requirements.txt \
    --constraint "https://raw.githubusercontent.com/apache/airflow/constraints-${AIRFLOW_VERSION}/constraints-${PYTHON_VERSION}.txt"

ENV PROJECT_DIR=/opt/airflow/project \
    DBT_BIN=/opt/dbt-venv/bin/dbt \
    DBT_PROFILES_DIR=/opt/airflow/project/dbt \
    PYTHONPATH=/opt/airflow/project

COPY --chown=airflow:0 extract/ /opt/airflow/project/extract/
COPY --chown=airflow:0 dbt/ /opt/airflow/project/dbt/
COPY --chown=airflow:0 dags/ /opt/airflow/dags/
