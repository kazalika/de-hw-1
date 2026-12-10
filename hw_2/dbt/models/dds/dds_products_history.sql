{{ config(materialized='table') }}

SELECT
    dbt_scd_id AS version_id,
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
    dbt_valid_from AS valid_from,
    dbt_valid_to AS valid_to,
    (dbt_valid_to IS NULL) AS is_current
FROM {{ ref('products_scd2_snapshot') }}
