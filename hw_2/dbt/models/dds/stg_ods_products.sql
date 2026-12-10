{{ config(materialized='view') }}

SELECT
    product_id,
    title,
    description,
    category,
    price,
    discount_percentage,
    rating,
    stock,
    brand,
    sku,
    last_batch_id,
    updated_at
FROM {{ source('ods', 'products') }}
