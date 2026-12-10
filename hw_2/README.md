# ДЗ-2. Слои хранилища и оркестрация пайплайна в Airflow

Продолжение [ДЗ-1](../README.md). В первом задании каталог товаров из DummyJSON грузился один раз из ноутбука в `stg.products`. Здесь пайплайн перенесён в Apache Airflow, добавлены слои `ods` и `dds` (SCD2 через dbt), инкрементальная загрузка по пакетам и автоматические проверки качества данных.

## Источник

Тот же формат каталога товаров DummyJSON Products (`id`, `title`, `description`, `category`, `price`, `discountPercentage`, `rating`, `stock`, `brand`, `sku`).

Для воспроизводимых запусков и проверки инкремента в `sample_data/` лежат фиксированные JSON-пакеты:
- `batch_2026_01.json` — 20 товаров (id 1..20), есть пробелы/регистр в `category` и товары без `brand`.
- `batch_2026_02.json` — 10 товаров: 5 новых (id 21..25), 2 обновлённых (у id=1 поменялась `price` `9.99 -> 11.49`, у id=2 поменялся `stock` `34 -> 20`) и 3 без изменений (id 3..5).
- `batch_bad.json` — 2 битых товара (отрицательная цена, пустой `title`, отрицательный `stock`, рейтинг > 5) для проверки падения DQ.

Также в DAG можно передать `source_mode="api"` — тогда данные забираются напрямую из `https://dummyjson.com/products`.

## Архитектура и слои

```mermaid
flowchart LR
    SRC["sample_data / DummyJSON API"] --> EXT["extract"]
    EXT --> STG["stg.products_raw"]
    STG --> TR["transform"]
    TR --> ODS["ods.products"]
    TR --> META["meta.batch_runs"]
    ODS --> DQ["dq_check"]
    DQ --> DBT["dbt_build (view + snapshot + table + test)"]
    DBT --> DDS["dds.dds_products_history (SCD2)"]
```

Схемы `stg`, `ods`, `dds`, `meta` создаются в Postgres (база `raw_data`) скриптом `sql/init.sql`.

### 1. Слой STG — `stg.products_raw`

Назначение: хранение сырых входных пакетов без преобразований.  
Гранулярность: 1 строка = 1 товар в конкретном пакете.  
Ключ: `id` (PK), `UNIQUE (batch_id, product_id)`.  
Обновление: накопление пакетов по `batch_id`. При повторе того же `batch_id` строки обновляются через `ON CONFLICT (batch_id, product_id) DO UPDATE`, дубли не появляются.

| Поле | Тип | Описание |
| :--- | :--- | :--- |
| `id` | `SERIAL PRIMARY KEY` | суррогатный ключ |
| `batch_id` | `TEXT NOT NULL` | идентификатор пакета |
| `product_id` | `INTEGER NOT NULL` | бизнес-ключ товара |
| `raw_payload` | `JSONB NOT NULL` | исходный JSON товара |
| `loaded_at` | `TIMESTAMP NOT NULL` | время загрузки |

### 2. Слой ODS — `ods.products`

Назначение: очищенные и типизированные актуальные данные по товарам (обрезка пробелов, `category` в нижнем регистре, пустой `brand` заменяется на `Unknown`, приведение числовых типов).  
Гранулярность: 1 строка = 1 товар.  
Ключ: `product_id` (`PRIMARY KEY`).  
Обновление: инкрементальный upsert только для новых или изменившихся строк.

| Поле | Тип | Описание |
| :--- | :--- | :--- |
| `product_id` | `INTEGER PRIMARY KEY` | бизнес-ключ товара |
| `title` | `TEXT NOT NULL` | название |
| `description` | `TEXT` | описание |
| `category` | `TEXT NOT NULL` | категория в lower-case |
| `price` | `NUMERIC(12, 2) NOT NULL` | цена |
| `discount_percentage` | `NUMERIC(5, 2)` | скидка % |
| `rating` | `NUMERIC(3, 2)` | рейтинг |
| `stock` | `INTEGER NOT NULL` | остаток |
| `brand` | `TEXT NOT NULL` | бренд (`Unknown` если пусто) |
| `sku` | `TEXT` | артикул |
| `payload_hash` | `TEXT NOT NULL` | MD5-хеш бизнес-полей |
| `last_batch_id` | `TEXT NOT NULL` | пакет последнего обновления |
| `updated_at` | `TIMESTAMP NOT NULL` | время обновления |

### 3. Слой DDS (SCD2) — `dds.dds_products_history`

Назначение: история изменений товаров (SCD Type 2), строится проектом dbt (`dbt/`).  
Гранулярность: 1 строка = 1 версия товара за интервал `[valid_from, valid_to)`.  
Ключ: `version_id` (суррогатный ключ версии), бизнес-ключ `product_id`.  
Обновление: `dbt snapshot` (`strategy='check'` по бизнес-атрибутам) закрывает предыдущую версию (`valid_to = NOW()`, `is_current = false`) и открывает новую (`valid_to = NULL`, `is_current = true`).

Границы истории задаются временем выполнения снимка в Postgres (`dbt_valid_from` / `dbt_valid_to`, UTC). Удаления не применяются (`invalidate_hard_deletes` не включён), потому что источник отдаёт частичные пакеты / append-update каталог без флагов удаления.

### 4. Служебная таблица — `meta.batch_runs`

Хранит журнал и прогресс обработанных пакетов: `run_id`, `batch_id`, `source_mode`, `stg_rows`, `ods_inserted`, `ods_updated`, `ods_skipped`, `processed_at`.

## DAG Airflow и dbt

DAG `products_stg_to_ods` (`dags/products_pipeline.py`), четыре последовательные задачи:
1. `extract` — читает пакет (`sample` или `api`) и грузит в `stg.products_raw`.
2. `transform` — выполняет `sql/transform_stg_to_ods.sql`, переносит изменения в `ods.products` и пишет статистику в `meta.batch_runs`.
3. `dq_check` — выполняет `sql/dq_checks.sql`, при нарушении правил падает с `ValueError` (`state = failed`) и не пускает битые данные в `dds`.
4. `dbt_build` (`BashOperator`) — запускает `dbt build` для проекта `dbt/`:
   - `stg_ods_products` (`view`) — читает `source('ods', 'products')`;
   - `products_scd2_snapshot` (`snapshot`) — строит SCD2 по `ref('stg_ods_products')`;
   - `dds_products_history` (`table`) — финальная историческая таблица по `ref('products_scd2_snapshot')` с `valid_from`, `valid_to`, `is_current`;
   - тесты `unique` и `not_null` из `dbt/models/dds/schema.yml`.

Подключение к Postgres для Python-задач хранится в Airflow Connection `dwh_postgres` (создаётся в `airflow-init` из `.env`), для dbt — в `dbt/profiles.yml` через `env_var(...)`.

## Способ загрузки (инкрементальная)

Инкремент реализован на переходе `stg.products_raw -> ods.products` (`sql/transform_stg_to_ods.sql`):
- **Ключ:** `product_id`.
- **Отбор изменений:** для каждой очищенной строки пакета считается MD5 `payload_hash` по бизнес-полям. В `ods.products` выполняется `INSERT ... ON CONFLICT (product_id) DO UPDATE ... WHERE ods.products.payload_hash IS DISTINCT FROM EXCLUDED.payload_hash`. Неизменившиеся строки пропускаются.
- **Хранение прогресса:** `meta.batch_runs` (история запусков и счётчики inserted/updated/skipped) и `last_batch_id` в `ods.products`.
- **Обновления:** применяются, если `payload_hash` изменился.
- **Опоздавшие записи:** в `WHERE` стоит проверка `EXCLUDED.last_batch_id >= ods.products.last_batch_id`, поэтому более старый пакет не перезатрёт более новое состояние товара.
- **Удаления:** источник не отдаёт флаги удаления и работает как append/update, поэтому строки из `ods.products` автоматически не удаляются.

## Как запустить

```bash
cd hw_2
cp .env.example .env
docker compose up -d --build --wait
```

Airflow UI будет доступен на `http://localhost:18080` (`admin` / `admin` из `.env`).

Запуск DAG на пакетах через CLI (или в UI через Trigger DAG w/ config):

```bash
# 1. Первый пакет (20 товаров)
docker compose exec -T airflow-scheduler airflow dags trigger products_stg_to_ods \
  --run-id run_batch_2026_01 \
  --conf '{"batch_id": "batch_2026_01", "source_mode": "sample"}'

# 2. Второй пакет (5 новых, 2 обновлённых, 3 без изменений)
docker compose exec -T airflow-scheduler airflow dags trigger products_stg_to_ods \
  --run-id run_batch_2026_02 \
  --conf '{"batch_id": "batch_2026_02", "source_mode": "sample"}'

# 3. Повтор второго пакета (проверка идемпотентности ODS и SCD2)
docker compose exec -T airflow-scheduler airflow dags trigger products_stg_to_ods \
  --run-id run_batch_2026_02_repeat \
  --conf '{"batch_id": "batch_2026_02", "source_mode": "sample"}'
```

Команды проверки слоёв:

```bash
# STG
docker compose exec -T postgres psql -U de_user -d raw_data -c "SELECT batch_id, COUNT(*) FROM stg.products_raw GROUP BY batch_id ORDER BY batch_id;"

# ODS
docker compose exec -T postgres psql -U de_user -d raw_data -c "SELECT COUNT(*) AS ods_rows, COUNT(DISTINCT product_id) AS unique_ids FROM ods.products;"

# DDS (SCD2 история)
docker compose exec -T postgres psql -U de_user -d raw_data -c "SELECT product_id, price, stock, last_batch_id, valid_from, valid_to, is_current FROM dds.dds_products_history WHERE product_id IN (1, 2, 3, 21) ORDER BY product_id, valid_from;"

# Журнал запусков
docker compose exec -T postgres psql -U de_user -d raw_data -c "SELECT run_id, batch_id, stg_rows, ods_inserted, ods_updated, ods_skipped FROM meta.batch_runs ORDER BY run_id;"
```

## Проверки качества данных

Скрипт `sql/dq_checks.sql` запускается задачей `dq_check` при каждом прогоне DAG:
1. `unique_product_id` — отсутствие дублей по `product_id` в `ods.products`.
2. `not_null_required` — `product_id`, `title`, `category`, `price`, `stock` не `NULL` и строки не пустые.
3. `valid_ranges` — `price > 0`, `stock >= 0`, `rating` в `[0, 5]`, `discount_percentage` в `[0, 100]`.

Дополнительно при `dbt build` выполняются dbt-тесты `unique` и `not_null` на моделях `stg_ods_products` и `dds_products_history`.

Проверка падения на битых данных:

```bash
docker compose exec -T airflow-scheduler airflow dags trigger products_stg_to_ods \
  --run-id run_batch_bad \
  --conf '{"batch_id": "batch_bad", "source_mode": "sample"}'
```

## Результаты запусков и проверок

Полные логи и выводы SQL сохранены в `evidence/airflow_runs.log` и `evidence/sql_checks.txt`.

### Инкремент, повтор и SCD2

| Запуск | `batch_id` | STG строк | ODS inserted / updated / skipped | Всего в `ods.products` | Версий в `dds_products_history` (актуальных) | Статус DAG |
| :--- | :--- | ---: | :--- | ---: | ---: | :--- |
| `run_batch_2026_01` | `batch_2026_01` | 20 | `20 / 0 / 0` | 20 | 20 (20) | `success` |
| `run_batch_2026_02` | `batch_2026_02` | 10 | `5 / 2 / 3` | 25 | 27 (25) | `success` |
| `run_batch_2026_02_repeat` | `batch_2026_02` | 10 | `0 / 0 / 10` | 25 | 27 (25) | `success` |

- Повтор `batch_2026_02` не добавил дублей ни в STG (20 + 10), ни в ODS (25 строк, 25 уникальных `product_id`), ни в SCD2 (`INSERT 0 0`, осталось 27 версий и 25 актуальных).
- У товаров `id=1` (`price` 9.99 -> 11.49) и `id=2` (`stock` 34 -> 20) прежняя версия закрыта (`is_current = f`, проставлен `valid_to`), создана новая (`is_current = t`, `valid_to = NULL`). Проверки инвариантов SCD2: `multi_current_products = 0`, `overlapping_intervals = 0`.
- В `dbt build` на каждом успешном запуске прошло 10 из 10 шагов (`PASS=10 WARN=0 ERROR=0`).

### Проверка качества (успех и ошибка)

- На `batch_2026_01` и `batch_2026_02`: `{'unique_product_id': 0, 'not_null_required': 0, 'valid_ranges': 0}` -> `dq_check` = `success`.
- На `batch_bad`: `{'unique_product_id': 0, 'not_null_required': 1, 'valid_ranges': 2}` -> `dq_check` упала с `ValueError` (`failed`), `dbt_build` получил `upstream_failed`, битые строки не попали в `dds`. После проверки тестовые битые строки удалены из `stg` и `ods`.
