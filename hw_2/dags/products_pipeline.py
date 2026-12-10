from datetime import datetime, timedelta

from airflow.decorators import dag, task
from airflow.models.param import Param
from airflow.operators.bash import BashOperator

from etl import check_data_quality, extract_to_stg, transform_stg_to_ods


@dag(
    dag_id="products_stg_to_ods",
    start_date=datetime(2026, 1, 1),
    schedule=None,
    catchup=False,
    default_args={
        "owner": "de_hw2",
        "retries": 2,
        "retry_delay": timedelta(seconds=30),
    },
    params={
        "batch_id": Param("batch_2026_01", type="string"),
        "source_mode": Param("sample", enum=["sample", "api"]),
    },
    tags=["hw2", "products", "dbt", "scd2"],
)
def products_pipeline():
    @task
    def extract(params=None):
        return extract_to_stg(
            batch_id=params["batch_id"],
            source_mode=params["source_mode"],
        )

    @task
    def transform(extract_info: dict):
        return transform_stg_to_ods(
            batch_id=extract_info["batch_id"],
            source_mode=extract_info["source_mode"],
        )

    @task(retries=0)
    def dq_check(transform_info: dict):
        return check_data_quality(batch_id=transform_info["batch_id"])

    dbt_build = BashOperator(
        task_id="dbt_build",
        bash_command="/opt/dbt-venv/bin/dbt build --project-dir /opt/airflow/dbt --profiles-dir /opt/airflow/dbt",
        retries=0,
    )

    stg_info = extract()
    ods_info = transform(stg_info)
    dq_ok = dq_check(ods_info)
    dq_ok >> dbt_build


products_pipeline()
