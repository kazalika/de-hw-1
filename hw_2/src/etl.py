import json
import logging
import os
from pathlib import Path
from typing import Any

import requests
from airflow.providers.postgres.hooks.postgres import PostgresHook
from psycopg2.extras import execute_values

logger = logging.getLogger(__name__)

BASE_DIR = Path("/opt/airflow")
SAMPLE_DIR = BASE_DIR / "sample_data"
SQL_DIR = BASE_DIR / "sql"
CONN_ID = "dwh_postgres"


def _fetch_from_api() -> list[dict[str, Any]]:
    base_url = os.environ.get("API_BASE_URL", "https://dummyjson.com").rstrip("/")
    page_size = int(os.environ.get("API_PAGE_SIZE", "30"))
    products: list[dict[str, Any]] = []
    skip = 0

    while True:
        resp = requests.get(
            f"{base_url}/products",
            params={"limit": page_size, "skip": skip},
            timeout=30,
        )
        resp.raise_for_status()
        payload = resp.json()
        page = payload.get("products", [])
        if not page:
            break
        products.extend(page)
        skip += len(page)
        if skip >= payload.get("total", len(products)):
            break

    return products


def _load_sample_batch(batch_id: str) -> list[dict[str, Any]]:
    path = SAMPLE_DIR / f"{batch_id}.json"
    if not path.exists():
        raise FileNotFoundError(f"Sample batch file not found: {path}")
    with path.open("r", encoding="utf-8") as f:
        data = json.load(f)
    return data["products"]


def extract_to_stg(batch_id: str, source_mode: str = "sample") -> dict[str, Any]:
    if source_mode == "api":
        products = _fetch_from_api()
    elif source_mode == "sample":
        products = _load_sample_batch(batch_id)
    else:
        raise ValueError(f"Unsupported source_mode: {source_mode}")

    logger.info("Extracted %d products for batch_id=%s (source_mode=%s)", len(products), batch_id, source_mode)

    rows = [(batch_id, int(item["id"]), json.dumps(item)) for item in products]

    hook = PostgresHook(postgres_conn_id=CONN_ID)
    with hook.get_conn() as conn:
        with conn.cursor() as cur:
            execute_values(
                cur,
                """
                INSERT INTO stg.products_raw (batch_id, product_id, raw_payload, loaded_at)
                VALUES %s
                ON CONFLICT (batch_id, product_id) DO UPDATE SET
                    raw_payload = EXCLUDED.raw_payload,
                    loaded_at = NOW()
                """,
                rows,
                template="(%s, %s, %s::jsonb, NOW())",
            )
        conn.commit()

    logger.info("Loaded %d rows into stg.products_raw for batch_id=%s", len(rows), batch_id)
    return {"batch_id": batch_id, "source_mode": source_mode, "stg_rows": len(rows)}


def transform_stg_to_ods(batch_id: str, source_mode: str = "sample") -> dict[str, Any]:
    sql_path = SQL_DIR / "transform_stg_to_ods.sql"
    transform_sql = sql_path.read_text(encoding="utf-8")

    hook = PostgresHook(postgres_conn_id=CONN_ID)
    with hook.get_conn() as conn:
        with conn.cursor() as cur:
            cur.execute(transform_sql, {"batch_id": batch_id})
            total_stg, inserted_cnt, updated_cnt = cur.fetchone()
            skipped_cnt = total_stg - inserted_cnt - updated_cnt

            cur.execute(
                """
                INSERT INTO meta.batch_runs (
                    batch_id, source_mode, stg_rows, ods_inserted, ods_updated, ods_skipped
                )
                VALUES (%s, %s, %s, %s, %s, %s)
                """,
                (batch_id, source_mode, total_stg, inserted_cnt, updated_cnt, skipped_cnt),
            )
        conn.commit()

    result = {
        "batch_id": batch_id,
        "stg_rows": total_stg,
        "ods_inserted": inserted_cnt,
        "ods_updated": updated_cnt,
        "ods_skipped": skipped_cnt,
    }
    logger.info("Transform stg -> ods finished: %s", result)
    return result


def check_data_quality(batch_id: str) -> dict[str, int]:
    sql_path = SQL_DIR / "dq_checks.sql"
    dq_sql = sql_path.read_text(encoding="utf-8")

    hook = PostgresHook(postgres_conn_id=CONN_ID)
    with hook.get_conn() as conn:
        with conn.cursor() as cur:
            cur.execute(dq_sql)
            rows = cur.fetchall()

    results = {check_name: int(failed_rows) for check_name, failed_rows in rows}
    logger.info("DQ check results after batch_id=%s: %s", batch_id, results)

    failed = {name: cnt for name, cnt in results.items() if cnt > 0}
    if failed:
        raise ValueError(f"Data quality checks failed for batch_id={batch_id}: {failed}")

    return results
