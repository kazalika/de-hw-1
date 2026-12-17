SELECT
    'detail_unique_pk' AS check_name,
    COUNT(*) - COUNT(DISTINCT product_id) AS failed_rows
FROM dm.products_detail

UNION ALL

SELECT
    'category_unique_pk' AS check_name,
    COUNT(*) - COUNT(DISTINCT category) AS failed_rows
FROM dm.category_summary

UNION ALL

SELECT
    'detail_not_null_and_valid' AS check_name,
    COUNT(*) AS failed_rows
FROM dm.products_detail
WHERE product_id IS NULL
   OR title IS NULL OR BTRIM(title) = ''
   OR category IS NULL OR BTRIM(category) = ''
   OR price <= 0
   OR discounted_price <= 0
   OR stock < 0

UNION ALL

SELECT
    'reconcile_summary_vs_detail' AS check_name,
    CASE
        WHEN (SELECT COUNT(*) FROM dm.products_detail) = (SELECT SUM(products_count) FROM dm.category_summary)
         AND (SELECT SUM(stock) FROM dm.products_detail) = (SELECT SUM(total_stock) FROM dm.category_summary)
         AND (SELECT SUM(inventory_value) FROM dm.products_detail) = (SELECT SUM(inventory_value) FROM dm.category_summary)
         AND (SELECT SUM(discounted_inventory_value) FROM dm.products_detail) = (SELECT SUM(discounted_inventory_value) FROM dm.category_summary)
        THEN 0
        ELSE 1
    END AS failed_rows

UNION ALL

SELECT
    'reconcile_detail_vs_ods' AS check_name,
    CASE
        WHEN (SELECT COUNT(*) FROM dm.products_detail) = (SELECT COUNT(*) FROM ods.products WHERE price > 0 AND stock >= 0)
         AND (SELECT SUM(stock) FROM dm.products_detail) = (SELECT SUM(stock) FROM ods.products WHERE price > 0 AND stock >= 0)
         AND (SELECT SUM(inventory_value) FROM dm.products_detail) = (SELECT ROUND(SUM(price * stock), 2) FROM ods.products WHERE price > 0 AND stock >= 0)
        THEN 0
        ELSE 1
    END AS failed_rows;
