import os

import matplotlib.pyplot as plt
import pandas as pd
import psycopg2
import streamlit as st

st.set_page_config(page_title="Каталог товаров — витрина DM", layout="wide")


def load_data() -> tuple[pd.DataFrame, pd.DataFrame]:
    conn = psycopg2.connect(
        host=os.environ.get("POSTGRES_HOST", "postgres"),
        port=int(os.environ.get("POSTGRES_PORT", "5432")),
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        dbname=os.environ["POSTGRES_DB"],
    )
    try:
        detail = pd.read_sql("SELECT * FROM dm.products_detail ORDER BY discounted_inventory_value DESC;", conn)
        summary = pd.read_sql("SELECT * FROM dm.category_summary ORDER BY discounted_inventory_value DESC;", conn)
        return detail, summary
    finally:
        conn.close()


st.title("Аналитика каталога товаров (слой DM)")
st.caption("Источник: PostgreSQL `dm.products_detail` и `dm.category_summary` (данные из ДЗ-2, DummyJSON)")

detail_df, summary_df = load_data()

all_categories = sorted(detail_df["category"].unique().tolist())
all_statuses = ["low", "medium", "high"]

qp_cat = st.query_params.get("category", "")
default_categories = [c for c in qp_cat.split(",") if c in all_categories] or all_categories

st.sidebar.header("Фильтры")
selected_categories = st.sidebar.multiselect("Категория", options=all_categories, default=default_categories)
selected_statuses = st.sidebar.multiselect("Статус остатка (stock_status)", options=all_statuses, default=all_statuses)

filtered_detail = detail_df[
    detail_df["category"].isin(selected_categories) & detail_df["stock_status"].isin(selected_statuses)
].copy()

filtered_summary = summary_df[summary_df["category"].isin(selected_categories)].copy()

# Карточка 1: KPI
total_products = int(filtered_detail["product_id"].nunique())
total_stock = int(filtered_detail["stock"].sum())
total_disc_value = float(filtered_detail["discounted_inventory_value"].sum())
weighted_avg_price = (
    float((filtered_detail["price"] * filtered_detail["stock"]).sum() / total_stock)
    if total_stock > 0
    else 0.0
)
avg_rating = float(filtered_detail["rating"].mean()) if len(filtered_detail) > 0 else 0.0
low_stock_cnt = int((filtered_detail["stock_status"] == "low").sum())

c1, c2, c3, c4, c5, c6 = st.columns(6)
c1.metric("Товаров (шт.)", f"{total_products}")
c2.metric("Остаток (шт.)", f"{total_stock:,}")
c3.metric("Стоимость со скидкой (USD)", f"${total_disc_value:,.2f}")
c4.metric("Средневзв. цена (USD)", f"${weighted_avg_price:,.2f}")
c5.metric("Средний рейтинг", f"{avg_rating:.2f}")
c6.metric("Низкий остаток (<15)", f"{low_stock_cnt} шт.")

st.divider()

# Карточка 2 и 3: Графики по категориям и по статусу остатков
col_left, col_right = st.columns(2)

with col_left:
    st.subheader("Стоимость остатков со скидкой по категориям (USD)")
    cat_chart = (
        filtered_detail.groupby("category", as_index=False)["discounted_inventory_value"]
        .sum()
        .sort_values("discounted_inventory_value", ascending=False)
    )
    fig1, ax1 = plt.subplots(figsize=(6, 3.5))
    ax1.bar(cat_chart["category"], cat_chart["discounted_inventory_value"], color="#4C78A8")
    ax1.set_ylabel("USD")
    ax1.grid(axis="y", linestyle="--", alpha=0.4)
    fig1.tight_layout()
    st.pyplot(fig1)

with col_right:
    st.subheader("Распределение остатков по статусу (шт.)")
    status_chart = (
        filtered_detail.groupby("stock_status", as_index=False)["stock"]
        .sum()
        .set_index("stock_status")
        .reindex(["low", "medium", "high"])
        .fillna(0)
        .reset_index()
    )
    fig2, ax2 = plt.subplots(figsize=(6, 3.5))
    ax2.bar(status_chart["stock_status"], status_chart["stock"], color=["#E45756", "#F58518", "#54A24B"])
    ax2.set_ylabel("шт.")
    ax2.grid(axis="y", linestyle="--", alpha=0.4)
    fig2.tight_layout()
    st.pyplot(fig2)

# Карточка 4: Сводка по категориям и топ-10 товаров
st.subheader("Сводка по категориям (`dm.category_summary`)")
st.table(
    filtered_summary[
        [
            "category",
            "products_count",
            "brands_count",
            "total_stock",
            "low_stock_products",
            "inventory_value",
            "discounted_inventory_value",
            "weighted_avg_price",
            "avg_rating",
            "avg_discount_pct",
        ]
    ]
)

st.subheader("Топ товаров по стоимости остатков со скидкой (`dm.products_detail`)")
st.table(
    filtered_detail[
        [
            "product_id",
            "title",
            "category",
            "brand",
            "price",
            "discounted_price",
            "stock",
            "stock_status",
            "discounted_inventory_value",
            "rating",
        ]
    ].head(10)
)
