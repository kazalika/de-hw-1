SELECT
    'unique_product_id' AS check_name,
    COUNT(*) - COUNT(DISTINCT product_id) AS failed_rows
FROM ods.products

UNION ALL

SELECT
    'not_null_required' AS check_name,
    COUNT(*) AS failed_rows
FROM ods.products
WHERE product_id IS NULL
   OR title IS NULL OR BTRIM(title) = ''
   OR category IS NULL OR BTRIM(category) = ''
   OR price IS NULL
   OR stock IS NULL

UNION ALL

SELECT
    'valid_ranges' AS check_name,
    COUNT(*) AS failed_rows
FROM ods.products
WHERE price <= 0
   OR stock < 0
   OR (rating IS NOT NULL AND (rating < 0 OR rating > 5))
   OR (discount_percentage IS NOT NULL AND (discount_percentage < 0 OR discount_percentage > 100));
