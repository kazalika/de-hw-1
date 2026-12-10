{% snapshot products_scd2_snapshot %}

{{
    config(
        target_schema='dds',
        unique_key='product_id',
        strategy='check',
        check_cols=['title', 'category', 'price', 'discount_percentage', 'rating', 'stock', 'brand']
    )
}}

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
    last_batch_id
FROM {{ ref('stg_ods_products') }}

{% endsnapshot %}
