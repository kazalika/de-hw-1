DROP TABLE IF EXISTS dm.products_detail_bench;

CREATE TABLE dm.products_detail_bench AS
SELECT
    row_number() OVER () AS product_id,
    d.title || ' #' || g AS title,
    d.category,
    d.brand,
    d.price,
    d.stock,
    d.stock_status,
    ROUND((d.discounted_inventory_value + (g % 500))::NUMERIC, 2) AS discounted_inventory_value,
    d.rating
FROM dm.products_detail d
CROSS JOIN generate_series(1, 2000) AS g;

ANALYZE dm.products_detail_bench;

\echo '=== BEFORE INDEX (Seq Scan + Sort) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT product_id, title, discounted_inventory_value
FROM dm.products_detail_bench
WHERE category = 'fragrances' AND stock_status = 'low'
ORDER BY discounted_inventory_value DESC
LIMIT 10;

CREATE INDEX idx_bench_cat_status_val
    ON dm.products_detail_bench (category, stock_status, discounted_inventory_value DESC);

ANALYZE dm.products_detail_bench;

\echo '=== AFTER COMPOSITE INDEX (Index Scan, no Sort) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT product_id, title, discounted_inventory_value
FROM dm.products_detail_bench
WHERE category = 'fragrances' AND stock_status = 'low'
ORDER BY discounted_inventory_value DESC
LIMIT 10;

DROP TABLE dm.products_detail_bench;
