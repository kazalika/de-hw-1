WITH cleaned AS (
    SELECT
        r.batch_id,
        r.product_id,
        BTRIM(COALESCE(r.raw_payload->>'title', '')) AS title,
        NULLIF(BTRIM(COALESCE(r.raw_payload->>'description', '')), '') AS description,
        LOWER(BTRIM(COALESCE(r.raw_payload->>'category', ''))) AS category,
        (r.raw_payload->>'price')::NUMERIC(12, 2) AS price,
        NULLIF(r.raw_payload->>'discountPercentage', '')::NUMERIC(5, 2) AS discount_percentage,
        NULLIF(r.raw_payload->>'rating', '')::NUMERIC(3, 2) AS rating,
        (r.raw_payload->>'stock')::INTEGER AS stock,
        COALESCE(NULLIF(BTRIM(COALESCE(r.raw_payload->>'brand', '')), ''), 'Unknown') AS brand,
        NULLIF(BTRIM(COALESCE(r.raw_payload->>'sku', '')), '') AS sku
    FROM stg.products_raw r
    WHERE r.batch_id = %(batch_id)s
),
hashed AS (
    SELECT
        *,
        MD5(
            CONCAT_WS('|',
                title,
                COALESCE(description, ''),
                category,
                price::TEXT,
                COALESCE(discount_percentage::TEXT, ''),
                COALESCE(rating::TEXT, ''),
                stock::TEXT,
                brand,
                COALESCE(sku, '')
            )
        ) AS payload_hash
    FROM cleaned
),
upserted AS (
    INSERT INTO ods.products (
        product_id, title, description, category, price,
        discount_percentage, rating, stock, brand, sku,
        payload_hash, last_batch_id, updated_at
    )
    SELECT
        product_id, title, description, category, price,
        discount_percentage, rating, stock, brand, sku,
        payload_hash, batch_id, NOW()
    FROM hashed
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
        payload_hash = EXCLUDED.payload_hash,
        last_batch_id = EXCLUDED.last_batch_id,
        updated_at = NOW()
    WHERE ods.products.payload_hash IS DISTINCT FROM EXCLUDED.payload_hash
      AND EXCLUDED.last_batch_id >= ods.products.last_batch_id
    RETURNING (xmax = 0) AS inserted
)
SELECT
    (SELECT COUNT(*) FROM hashed) AS total_stg,
    COUNT(*) FILTER (WHERE inserted) AS inserted_cnt,
    COUNT(*) FILTER (WHERE NOT inserted) AS updated_cnt
FROM upserted;
