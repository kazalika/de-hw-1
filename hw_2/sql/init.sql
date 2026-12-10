CREATE SCHEMA IF NOT EXISTS stg;
CREATE SCHEMA IF NOT EXISTS ods;
CREATE SCHEMA IF NOT EXISTS dds;
CREATE SCHEMA IF NOT EXISTS meta;

CREATE TABLE IF NOT EXISTS stg.products_raw (
    id SERIAL PRIMARY KEY,
    batch_id TEXT NOT NULL,
    product_id INTEGER NOT NULL,
    raw_payload JSONB NOT NULL,
    loaded_at TIMESTAMP NOT NULL DEFAULT NOW(),
    CONSTRAINT stg_products_raw_batch_product_key UNIQUE (batch_id, product_id)
);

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
    payload_hash TEXT NOT NULL,
    last_batch_id TEXT NOT NULL,
    updated_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS meta.batch_runs (
    run_id SERIAL PRIMARY KEY,
    batch_id TEXT NOT NULL,
    source_mode TEXT NOT NULL,
    stg_rows INTEGER NOT NULL,
    ods_inserted INTEGER NOT NULL,
    ods_updated INTEGER NOT NULL,
    ods_skipped INTEGER NOT NULL,
    processed_at TIMESTAMP NOT NULL DEFAULT NOW()
);
