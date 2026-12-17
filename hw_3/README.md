# ДЗ-3. Аналитическая витрина и дашборд

Продолжение [ДЗ-2](../hw_2/README.md). В ДЗ-2 каталог товаров DummyJSON был собран в `ods.products` и `dds.dds_products_history`. Здесь на базе подготовленной выборки `ods.products` (`sample_data/ods_products.csv`, 25 актуальных товаров после `batch_2026_01` и `batch_2026_02`) строятся аналитические витрины слоя `dm`, автопроверки и дашборд на Streamlit.

## Потребитель и вопросы

**Потребитель:** категорийный менеджер каталога интернет-магазина.

Вопросы, на которые отвечают витрина и дашборд:
1. Какова общая стоимость складских остатков (полная и со скидкой) и сколько товаров в каждой категории?
2. В каких категориях есть риск дефицита (`stock < 15`) и какие средние рейтинг и скидка по категориям?
3. Какие конкретные товары формируют основную часть стоимости склада?

## Архитектура и проектирование витрин

```mermaid
flowchart LR
    CSV["sample_data/ods_products.csv"] --> ODS["ods.products"]
    ODS --> BUILD["sql/build_marts.sql"]
    BUILD --> DET["dm.products_detail"]
    DET --> SUM["dm.category_summary"]
    DET --> CHK["sql/check_marts.sql"]
    SUM --> CHK
    DET --> BI["Streamlit Dashboard"]
    SUM --> BI
```

**Физическая реализация и обновление:** обе витрины — физические таблицы (`TABLE`) в схеме `dm` PostgreSQL. Таблицы выбраны вместо `VIEW`, чтобы BI-инструмент быстро читал уже рассчитанные поля и агрегаты при переключении фильтров. Обновление — полный пересчёт (`TRUNCATE` + `INSERT` внутри одной транзакции в `sql/build_marts.sql`), повторный запуск на том же входе даёт те же строки и суммы.

**Фильтр включения:** в витрину попадают только валидные товары (`price > 0`, `stock >= 0`, непустые `title` и `category`).

### 1. Детальная витрина — `dm.products_detail`

- **Гранулярность:** 1 строка = 1 товар.
- **Ключ:** `product_id` (`PRIMARY KEY`).
- **Измерения:** `category`, `brand`, `stock_status` (`low` если `stock < 15`, `medium` если `15..50`, `high` если `> 50`).
- **Показатели и формулы:**
  - `price` (USD) — базовая цена.
  - `discount_percentage` (%) — скидка (`COALESCE(discount_percentage, 0)`).
  - `discounted_price` (USD) = `ROUND(price * (1 - discount_percentage / 100.0), 2)`.
  - `stock` (шт.) — остаток на складе.
  - `inventory_value` (USD) = `ROUND(price * stock, 2)`.
  - `discounted_inventory_value` (USD) = `ROUND(discounted_price * stock, 2)`.
  - `rating` (баллы 0..5).

### 2. Агрегированная витрина — `dm.category_summary`

- **Гранулярность:** 1 строка = 1 категория (`category`).
- **Ключ:** `category` (`PRIMARY KEY`).
- **Показатели:**
  - `products_count` (шт.) = `COUNT(*)`.
  - `brands_count` (шт.) = `COUNT(DISTINCT brand)`.
  - `total_stock` (шт.) = `SUM(stock)`.
  - `low_stock_products` (шт.) = `COUNT(*) FILTER (WHERE stock_status = 'low')`.
  - `inventory_value` (USD) = `SUM(inventory_value)`.
  - `discounted_inventory_value` (USD) = `SUM(discounted_inventory_value)`.
  - `weighted_avg_price` (USD) = `ROUND(SUM(price * stock) / NULLIF(SUM(stock), 0), 2)` — средневзвешенная цена по остаткам (считается из деталей, без «среднего от средних»).
  - `avg_rating` (0..5) = `ROUND(AVG(rating), 2)`.
  - `avg_discount_pct` (%) = `ROUND(AVG(discount_percentage), 2)`.

## Как запустить

```bash
cd hw_3
cp .env.example .env
docker compose up -d --build --wait
```

При старте:
1. `postgres` создаёт и наполняет `ods.products` из `sample_data/ods_products.csv` (`sql/init_ods.sql`).
2. `marts-init` запускает `scripts/run_marts.py` — строит витрины (`sql/build_marts.sql`) и прогоняет проверки (`sql/check_marts.sql`).
3. `dashboard` поднимает Streamlit-дашборд на `http://localhost:8501` с прямым подключением к PostgreSQL (`dm.products_detail` и `dm.category_summary`).

Повторный пересчёт витрин и проверок на тех же данных:

```bash
docker compose exec -T dashboard python /app/scripts/run_marts.py
```

Проверка витрин в PostgreSQL:

```bash
docker compose exec -T postgres psql -U de_user -d analytics -c "SELECT * FROM dm.category_summary ORDER BY discounted_inventory_value DESC;"
docker compose exec -T postgres psql -U de_user -d analytics -c "SELECT COUNT(*) AS rows, COUNT(DISTINCT product_id) AS unique_ids, SUM(stock) AS total_stock, SUM(discounted_inventory_value) AS total_disc_value FROM dm.products_detail;"
```

## Дашборд

Реализован в `dashboard/app.py` (Streamlit), читает `dm.products_detail` и `dm.category_summary` напрямую из PostgreSQL.

Карточки на дашборде:
1. **KPI-блок:** число товаров (шт., `COUNT DISTINCT`), общий остаток (шт.), стоимость остатков со скидкой (USD), средневзвешенная цена (USD, `SUM(price * stock) / SUM(stock)`), товары с низким остатком (<15 шт.) и средний рейтинг (0..5).
2. **График 1:** стоимость остатков со скидкой по категориям (USD).
3. **График 2:** распределение остатков по статусу `stock_status` (шт.).
4. **Таблицы:** сводка по категориям (`dm.category_summary`) и детальная таблица товаров (`dm.products_detail`).

Фильтры в боковой панели:
- `Категория` — пересчитывает KPI, оба графика, сводку и детальную таблицу.
- `Статус остатка (stock_status)` — фильтрует KPI, оба графика и детальную таблицу.

Скриншоты:
- Все категории: [evidence/dashboard_all.png](evidence/dashboard_all.png)
- С фильтром `category IN ('beauty', 'fragrances')`: [evidence/dashboard_filtered.png](evidence/dashboard_filtered.png)

## Проверки, повтор и сверка BI с SQL

Полный вывод прогонов и запросов сохранён в [evidence/marts_and_checks.txt](evidence/marts_and_checks.txt).

### Автоматические проверки (`sql/check_marts.sql`)

Все 5 проверок выполняются при каждом запуске `scripts/run_marts.py` (при провале скрипт завершается с кодом `1`):
- `detail_unique_pk` — уникальность `product_id` в `dm.products_detail` (`PASS`, 0).
- `category_unique_pk` — уникальность `category` в `dm.category_summary` (`PASS`, 0).
- `detail_not_null_and_valid` — обязательные поля и положительные цены/остатки (`PASS`, 0).
- `reconcile_summary_vs_detail` — равенство итогов `dm.category_summary` и `dm.products_detail` по числу товаров, остаткам и стоимостям (`PASS`, 0).
- `reconcile_detail_vs_ods` — равенство числа валидных строк, остатков и `SUM(price * stock)` между `dm.products_detail` и `ods.products` (`PASS`, 0).

### Повторный запуск

| Запуск | Строк `dm.products_detail` | Уникальных `product_id` | Строк `dm.category_summary` | Общий остаток (шт.) | Стоимость со скидкой (USD) |
| :--- | ---: | ---: | ---: | ---: | ---: |
| 1-й (`marts-init`) | 25 | 25 | 4 | 1 421 | 344 845.26 |
| 2-й (повтор `run_marts.py`) | 25 | 25 | 4 | 1 421 | 344 845.26 |

### Сверка показателей BI с SQL

| Срез (фильтр) | Товаров (шт.) | Остаток (шт.) | Стоимость со скидкой (USD) | Средневзв. цена (USD) | Средний рейтинг | Низкий остаток (шт.) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Все категории (SQL = BI) | 25 | 1 421 | 344 845.26 | 274.30 | 3.83 | 5 |
| `category IN ('beauty', 'fragrances')` (SQL = BI) | 10 | 658 | 25 962.88 | 45.79 | 3.79 | 1 |

## Дополнительная часть

### 1. Инкрементальное обновление витрин

Реализовано в `scripts/run_incremental.py`, `sql/incremental_update.sql` и `sql/incremental_summary.sql` на пакете `sample_data/ods_delta.csv` (`batch_2026_03`: 1 новый товар `id=26` в `beauty`, изменение цены `id=1` в `beauty` и остатка `id=6` в `fragrances`):

```bash
docker compose exec -T dashboard python /app/scripts/run_incremental.py batch_2026_03
```

Как работает:
- в `dm.products_detail` делается upsert только строк с `last_batch_id = batch_2026_03`, если изменились значения;
- в `dm.category_summary` пересчитываются только затронутые категории (`beauty` и `fragrances`), а `furniture` и `groceries` не пересчитываются (их `refreshed_at` остаётся прежним).

Результат ([evidence/incremental_update.txt](evidence/incremental_update.txt)):
- 1-й запуск дельты: `detail_inserted=1, detail_updated=2, affected_categories=['beauty', 'fragrances']`, всего 26 товаров, 1 444 шт., `$345,694.23`, все 5 проверок `PASS`.
- Повтор дельты: `detail_inserted=0, detail_updated=0, affected_categories=[]`, итоги не изменились, все 5 проверок `PASS`.

### 2. Оптимизация запроса (`EXPLAIN ANALYZE`)

Для частого фильтра дашборда (выбор топ-10 товаров по `discounted_inventory_value DESC` с фильтрацией по `category` и `stock_status`) в `dm.products_detail` добавлен составной индекс `(category, stock_status, discounted_inventory_value DESC)`.

Чтобы получить показательный план (на 25 строках Postgres всегда делает `Seq Scan`), эффект замерен на масштабированной копии витрины из 52 000 строк (`sql/benchmark_optimization.sql`):

```bash
docker compose exec -T postgres psql -U de_user -d analytics < sql/benchmark_optimization.sql
```

Результат ([evidence/optimization_explain.txt](evidence/optimization_explain.txt)):

| Вариант | План | Прочитано буферов (`BUFFERS`) | Время выполнения |
| :--- | :--- | ---: | ---: |
| До индекса | `Seq Scan` + `Sort` (50 000 строк отброшено фильтром) | 737 (`shared hit=737`) | 3.680 ms |
| После составного индекса | `Index Scan` по `idx_bench_cat_status_val` (без `Sort`) | 13 (`hit=10, read=3`) | 0.055 ms |

