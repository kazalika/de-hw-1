-- Step 1: upsert changed/new rows into dm.products_detail
WITH delta_detail AS (
    SELECT
        p.product_id,
        p.title,
        p.category,
        p.brand,
        p.sku,
        p.price,
        COALESCE(p.discount_percentage, 0.00) AS discount_percentage,
        ROUND(p.price * (1 - COALESCE(p.discount_percentage, 0.00) / 100.0), 2) AS discounted_price,
        p.stock,
        CASE
            WHEN p.stock < 15 THEN 'low'
            WHEN p.stock <= 50 THEN 'medium'
            ELSE 'high'
        END AS stock_status,
        ROUND(p.price * p.stock, 2) AS inventory_value,
        ROUND(ROUND(p.price * (1 - COALESCE(p.discount_percentage, 0.00) / 100.0), 2) * p.stock, 2) AS discounted_inventory_value,
        p.rating,
        p.last_batch_id
    FROM ods.products p
    WHERE p.last_batch_id = %(batch_id)s
      AND p.price > 0
      AND p.stock >= 0
      AND BTRIM(p.title) <> ''
      AND BTRIM(p.category) <> ''
),
upserted_detail AS (
    INSERT INTO dm.products_detail (
        product_id, title, category, brand, sku,
        price, discount_percentage, discounted_price,
        stock, stock_status, inventory_value, discounted_inventory_value,
        rating, last_batch_id, refreshed_at
    )
    SELECT
        product_id, title, category, brand, sku,
        price, discount_percentage, discounted_price,
        stock, stock_status, inventory_value, discounted_inventory_value,
        rating, last_batch_id, NOW()
    FROM delta_detail
    ON CONFLICT (product_id) DO UPDATE SET
        title = EXCLUDED.title,
        category = EXCLUDED.category,
        brand = EXCLUDED.brand,
        sku = EXCLUDED.sku,
        price = EXCLUDED.price,
        discount_percentage = EXCLUDED.discount_percentage,
        discounted_price = EXCLUDED.discounted_price,
        stock = EXCLUDED.stock,
        stock_status = EXCLUDED.stock_status,
        inventory_value = EXCLUDED.inventory_value,
        discounted_inventory_value = EXCLUDED.discounted_inventory_value,
        rating = EXCLUDED.rating,
        last_batch_id = EXCLUDED.last_batch_id,
        refreshed_at = NOW()
    WHERE dm.products_detail.price IS DISTINCT FROM EXCLUDED.price
       OR dm.products_detail.stock IS DISTINCT FROM EXCLUDED.stock
       OR dm.products_detail.discount_percentage IS DISTINCT FROM EXCLUDED.discount_percentage
       OR dm.products_detail.title IS DISTINCT FROM EXCLUDED.title
       OR dm.products_detail.category IS DISTINCT FROM EXCLUDED.category
    RETURNING category, (xmax = 0) AS inserted
)
SELECT
    (SELECT COUNT(*) FROM delta_detail) AS delta_rows,
    COUNT(*) FILTER (WHERE inserted) AS detail_inserted,
    COUNT(*) FILTER (WHERE NOT inserted) AS detail_updated,
    COALESCE(ARRAY_AGG(DISTINCT category), ARRAY[]::TEXT[]) AS affected_categories
FROM upserted_detail;
