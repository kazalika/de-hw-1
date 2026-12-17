BEGIN;

CREATE SCHEMA IF NOT EXISTS dm;

CREATE TABLE IF NOT EXISTS dm.products_detail (
    product_id INTEGER PRIMARY KEY,
    title TEXT NOT NULL,
    category TEXT NOT NULL,
    brand TEXT NOT NULL,
    sku TEXT,
    price NUMERIC(12, 2) NOT NULL,
    discount_percentage NUMERIC(5, 2) NOT NULL,
    discounted_price NUMERIC(12, 2) NOT NULL,
    stock INTEGER NOT NULL,
    stock_status TEXT NOT NULL,
    inventory_value NUMERIC(14, 2) NOT NULL,
    discounted_inventory_value NUMERIC(14, 2) NOT NULL,
    rating NUMERIC(3, 2),
    last_batch_id TEXT NOT NULL,
    refreshed_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_dm_products_detail_cat_status_val
    ON dm.products_detail (category, stock_status, discounted_inventory_value DESC);

CREATE TABLE IF NOT EXISTS dm.category_summary (
    category TEXT PRIMARY KEY,
    products_count INTEGER NOT NULL,
    brands_count INTEGER NOT NULL,
    total_stock INTEGER NOT NULL,
    low_stock_products INTEGER NOT NULL,
    inventory_value NUMERIC(14, 2) NOT NULL,
    discounted_inventory_value NUMERIC(14, 2) NOT NULL,
    weighted_avg_price NUMERIC(12, 2) NOT NULL,
    avg_rating NUMERIC(3, 2),
    avg_discount_pct NUMERIC(5, 2) NOT NULL,
    refreshed_at TIMESTAMP NOT NULL DEFAULT NOW()
);

TRUNCATE TABLE dm.products_detail;

INSERT INTO dm.products_detail (
    product_id, title, category, brand, sku,
    price, discount_percentage, discounted_price,
    stock, stock_status, inventory_value, discounted_inventory_value,
    rating, last_batch_id, refreshed_at
)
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
    p.last_batch_id,
    NOW()
FROM ods.products p
WHERE p.price > 0
  AND p.stock >= 0
  AND BTRIM(p.title) <> ''
  AND BTRIM(p.category) <> '';

TRUNCATE TABLE dm.category_summary;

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
GROUP BY d.category;

COMMIT;
