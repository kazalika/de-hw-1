-- Step 2: recompute dm.category_summary ONLY for affected categories
INSERT INTO dm.category_summary (
    category, products_count, brands_count, total_stock, low_stock_products,
    inventory_value, discounted_inventory_value, weighted_avg_price,
    avg_rating, avg_discount_pct, refreshed_at
)
SELECT
    d.category,
    COUNT(*) AS products_count,
    COUNT(DISTINCT d.brand) AS brands_count,
    SUM(d.stock) AS total_stock,
    COUNT(*) FILTER (WHERE d.stock_status = 'low') AS low_stock_products,
    ROUND(SUM(d.inventory_value), 2) AS inventory_value,
    ROUND(SUM(d.discounted_inventory_value), 2) AS discounted_inventory_value,
    ROUND(SUM(d.price * d.stock) / NULLIF(SUM(d.stock), 0), 2) AS weighted_avg_price,
    ROUND(AVG(d.rating), 2) AS avg_rating,
    ROUND(AVG(d.discount_percentage), 2) AS avg_discount_pct,
    NOW()
FROM dm.products_detail d
WHERE d.category = ANY(%(categories)s)
GROUP BY d.category
ON CONFLICT (category) DO UPDATE SET
    products_count = EXCLUDED.products_count,
    brands_count = EXCLUDED.brands_count,
    total_stock = EXCLUDED.total_stock,
    low_stock_products = EXCLUDED.low_stock_products,
    inventory_value = EXCLUDED.inventory_value,
    discounted_inventory_value = EXCLUDED.discounted_inventory_value,
    weighted_avg_price = EXCLUDED.weighted_avg_price,
    avg_rating = EXCLUDED.avg_rating,
    avg_discount_pct = EXCLUDED.avg_discount_pct,
    refreshed_at = NOW();
