import csv
import os
import sys
from pathlib import Path

import psycopg2

ROOT_DIR = Path(__file__).resolve().parent.parent
SQL_DIR = ROOT_DIR / "sql"
SAMPLE_DIR = ROOT_DIR / "sample_data"


def get_conn():
    return psycopg2.connect(
        host=os.environ.get("POSTGRES_HOST", "localhost"),
        port=int(os.environ.get("POSTGRES_PORT", "5432")),
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        dbname=os.environ["POSTGRES_DB"],
    )


def main() -> None:
    batch_id = sys.argv[1] if len(sys.argv) > 1 else "batch_2026_03"
    delta_path = SAMPLE_DIR / "ods_delta.csv"
    inc_detail_sql = (SQL_DIR / "incremental_update.sql").read_text(encoding="utf-8")
    inc_summary_sql = (SQL_DIR / "incremental_summary.sql").read_text(encoding="utf-8")
    check_sql = (SQL_DIR / "check_marts.sql").read_text(encoding="utf-8")

    with delta_path.open("r", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))

    with get_conn() as conn:
        with conn.cursor() as cur:
            for r in rows:
                cur.execute(
                    """
                    INSERT INTO ods.products (
                        product_id, title, description, category, price,
                        discount_percentage, rating, stock, brand, sku, last_batch_id, updated_at
                    )
                    VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, NOW())
                    ON CONFLICT (product_id) DO UPDATE SET
                        title = EXCLUDED.title,
                        description = EXCLUDED.description,
                        category = EXCLUDED.category,
                        price = EXCLUDED.price,
                        discount_percentage = EXCLUDED.discount_percentage,
                        rating = EXCLUDED.rating,
                        stock = EXCLUDED.stock,
                        brand = EXCLUDED.brand,
                        sku = EXCLUDED.sku,
                        last_batch_id = EXCLUDED.last_batch_id,
                        updated_at = NOW();
                    """,
                    (
                        int(r["product_id"]),
                        r["title"],
                        r["description"],
                        r["category"],
                        r["price"],
                        r["discount_percentage"],
                        r["rating"],
                        int(r["stock"]),
                        r["brand"],
                        r["sku"],
                        batch_id,
                    ),
                )

            cur.execute(inc_detail_sql, {"batch_id": batch_id})
            delta_rows, inserted, updated, affected_categories = cur.fetchone()

            if affected_categories:
                cur.execute(inc_summary_sql, {"categories": affected_categories})

            print(
                f"Incremental update ({batch_id}): delta_rows={delta_rows}, "
                f"detail_inserted={inserted}, detail_updated={updated}, "
                f"affected_categories={affected_categories}"
            )

            cur.execute(check_sql)
            checks = cur.fetchall()
        conn.commit()

    failed = [(name, cnt) for name, cnt in checks if cnt > 0]
    for name, cnt in checks:
        print(f"[{'PASS' if cnt == 0 else 'FAIL'}] {name}: failed_rows={cnt}")
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
