CREATE SCHEMA IF NOT EXISTS ods;
CREATE SCHEMA IF NOT EXISTS dm;

CREATE TABLE IF NOT EXISTS ods.products (
    product_id INTEGER PRIMARY KEY,
    title TEXT NOT NULL,
    description TEXT,
    category TEXT NOT NULL,
    price NUMERIC(12, 2) NOT NULL,
    discount_percentage NUMERIC(5, 2),
    rating NUMERIC(3, 2),
    stock INTEGER NOT NULL,
    brand TEXT NOT NULL,
    sku TEXT,
    last_batch_id TEXT NOT NULL,
    updated_at TIMESTAMP NOT NULL DEFAULT NOW()
);

TRUNCATE TABLE ods.products;

COPY ods.products (
    product_id, title, description, category, price,
    discount_percentage, rating, stock, brand, sku, last_batch_id
)
FROM '/sample_data/ods_products.csv'
WITH (FORMAT csv, HEADER true);
