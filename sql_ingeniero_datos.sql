/*
===============================================================================
PLANTILLA SQL PARA RETOS DE INGENIERO DE DATOS
===============================================================================

Dialect principal: PostgreSQL 15+
Tambien es adaptable a BigQuery, Snowflake, Redshift, SQL Server o Databricks SQL.

Que cubre esta plantilla:
1. Modelo raw/staging/warehouse.
2. Limpieza y tipado de datos.
3. Deduplicacion con ROW_NUMBER.
4. Validaciones de calidad de datos.
5. Carga incremental con watermark.
6. Upsert/MERGE.
7. Modelo dimensional: dimensiones y hechos.
8. Slowly Changing Dimension Type 2.
9. Consultas analiticas con CTEs y window functions.
10. Particionamiento, indices y optimizacion.
11. Checks de reconciliacion.
12. Ejemplos frecuentes en entrevistas.

Contexto de ejemplo:
Un negocio e-commerce recibe ordenes, clientes, items y pagos desde fuentes raw.
El objetivo es construir tablas limpias para analitica y reporting.

===============================================================================
*/


/*
===============================================================================
0. LIMPIEZA OPCIONAL DEL ENTORNO
===============================================================================
*/

DROP SCHEMA IF EXISTS raw CASCADE;
DROP SCHEMA IF EXISTS staging CASCADE;
DROP SCHEMA IF EXISTS warehouse CASCADE;
DROP SCHEMA IF EXISTS audit CASCADE;

CREATE SCHEMA raw;
CREATE SCHEMA staging;
CREATE SCHEMA warehouse;
CREATE SCHEMA audit;


/*
===============================================================================
1. TABLAS RAW
===============================================================================

En la capa raw normalmente se guarda la informacion casi como llega desde la fuente:
- Campos como texto.
- Sin demasiadas restricciones.
- Con metadatos de ingestion.
- Manteniendo trazabilidad del archivo, batch o sistema origen.
*/

CREATE TABLE raw.customers_raw (
    source_customer_id     TEXT,
    full_name              TEXT,
    email                  TEXT,
    phone                  TEXT,
    country                TEXT,
    city                   TEXT,
    created_at             TEXT,
    updated_at             TEXT,
    source_system          TEXT,
    ingestion_batch_id     TEXT,
    ingested_at            TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE raw.orders_raw (
    source_order_id        TEXT,
    source_customer_id     TEXT,
    order_status           TEXT,
    order_created_at       TEXT,
    order_updated_at       TEXT,
    currency               TEXT,
    total_amount           TEXT,
    source_system          TEXT,
    ingestion_batch_id     TEXT,
    ingested_at            TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE raw.order_items_raw (
    source_order_item_id   TEXT,
    source_order_id        TEXT,
    source_product_id      TEXT,
    product_name           TEXT,
    category               TEXT,
    quantity               TEXT,
    unit_price             TEXT,
    discount_amount        TEXT,
    ingestion_batch_id     TEXT,
    ingested_at            TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE raw.payments_raw (
    source_payment_id      TEXT,
    source_order_id        TEXT,
    payment_method         TEXT,
    payment_status         TEXT,
    amount                 TEXT,
    paid_at                TEXT,
    ingestion_batch_id     TEXT,
    ingested_at            TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);


/*
===============================================================================
2. DATOS DE EJEMPLO
===============================================================================
*/

INSERT INTO raw.customers_raw
(source_customer_id, full_name, email, phone, country, city, created_at, updated_at, source_system, ingestion_batch_id)
VALUES
('C001', 'Ana Torres', 'ANA.TORRES@EMAIL.COM', '3001111111', 'CO', 'Bogota', '2024-01-05 10:00:00', '2024-01-05 10:00:00', 'crm', 'batch_001'),
('C002', 'Luis Perez', 'luis.perez@email.com', '3002222222', 'CO', 'Medellin', '2024-01-06 11:00:00', '2024-03-02 12:10:00', 'crm', 'batch_001'),
('C003', 'Maria Gomez', 'maria.gomez@email.com', '3003333333', 'MX', 'CDMX', '2024-02-01 08:20:00', '2024-02-01 08:20:00', 'crm', 'batch_001'),
('C002', 'Luis Perez', 'luis.perez@email.com', '3002222222', 'CO', 'Medellin', '2024-01-06 11:00:00', '2024-03-02 12:10:00', 'crm', 'batch_002');

INSERT INTO raw.orders_raw
(source_order_id, source_customer_id, order_status, order_created_at, order_updated_at, currency, total_amount, source_system, ingestion_batch_id)
VALUES
('O1001', 'C001', 'paid',      '2024-03-01 09:00:00', '2024-03-01 09:15:00', 'COP', '180000', 'shop', 'batch_001'),
('O1002', 'C002', 'paid',      '2024-03-02 13:00:00', '2024-03-02 13:30:00', 'COP', '250000', 'shop', 'batch_001'),
('O1003', 'C002', 'cancelled', '2024-03-05 16:00:00', '2024-03-05 16:05:00', 'COP', '90000',  'shop', 'batch_001'),
('O1004', 'C003', 'paid',      '2024-04-01 10:10:00', '2024-04-01 10:20:00', 'MXN', '1200',   'shop', 'batch_002'),
('O1002', 'C002', 'paid',      '2024-03-02 13:00:00', '2024-03-02 13:30:00', 'COP', '250000', 'shop', 'batch_002');

INSERT INTO raw.order_items_raw
(source_order_item_id, source_order_id, source_product_id, product_name, category, quantity, unit_price, discount_amount, ingestion_batch_id)
VALUES
('I001', 'O1001', 'P01', 'Teclado mecanico', 'electronics', '1', '150000', '0',     'batch_001'),
('I002', 'O1001', 'P02', 'Mouse',            'electronics', '1', '30000',  '0',     'batch_001'),
('I003', 'O1002', 'P03', 'Silla oficina',    'home',        '1', '280000', '30000', 'batch_001'),
('I004', 'O1003', 'P04', 'Libro SQL',        'books',       '2', '45000',  '0',     'batch_001'),
('I005', 'O1004', 'P05', 'Audifonos',        'electronics', '1', '1200',   '0',     'batch_002');

INSERT INTO raw.payments_raw
(source_payment_id, source_order_id, payment_method, payment_status, amount, paid_at, ingestion_batch_id)
VALUES
('PAY001', 'O1001', 'credit_card', 'approved', '180000', '2024-03-01 09:15:00', 'batch_001'),
('PAY002', 'O1002', 'pse',         'approved', '250000', '2024-03-02 13:30:00', 'batch_001'),
('PAY003', 'O1003', 'credit_card', 'voided',   '90000',  NULL,                  'batch_001'),
('PAY004', 'O1004', 'debit_card',  'approved', '1200',   '2024-04-01 10:20:00', 'batch_002');


/*
===============================================================================
3. CAPA STAGING: LIMPIEZA, TIPADO Y NORMALIZACION
===============================================================================

La capa staging transforma strings raw en tipos correctos.
Tambien normaliza emails, estados, montos y fechas.
*/

CREATE OR REPLACE VIEW staging.stg_customers AS
SELECT
    TRIM(source_customer_id) AS customer_nk,
    INITCAP(TRIM(full_name)) AS full_name,
    LOWER(TRIM(email)) AS email,
    REGEXP_REPLACE(COALESCE(phone, ''), '[^0-9]', '', 'g') AS phone,
    UPPER(TRIM(country)) AS country,
    INITCAP(TRIM(city)) AS city,
    CAST(created_at AS TIMESTAMP) AS created_at,
    CAST(updated_at AS TIMESTAMP) AS updated_at,
    source_system,
    ingestion_batch_id,
    ingested_at,
    ROW_NUMBER() OVER (
        PARTITION BY TRIM(source_customer_id)
        ORDER BY CAST(updated_at AS TIMESTAMP) DESC, ingested_at DESC
    ) AS rn_latest
FROM raw.customers_raw
WHERE source_customer_id IS NOT NULL;

CREATE OR REPLACE VIEW staging.stg_orders AS
SELECT
    TRIM(source_order_id) AS order_nk,
    TRIM(source_customer_id) AS customer_nk,
    LOWER(TRIM(order_status)) AS order_status,
    CAST(order_created_at AS TIMESTAMP) AS order_created_at,
    CAST(order_updated_at AS TIMESTAMP) AS order_updated_at,
    UPPER(TRIM(currency)) AS currency,
    CAST(NULLIF(total_amount, '') AS NUMERIC(18, 2)) AS total_amount,
    source_system,
    ingestion_batch_id,
    ingested_at,
    ROW_NUMBER() OVER (
        PARTITION BY TRIM(source_order_id)
        ORDER BY CAST(order_updated_at AS TIMESTAMP) DESC, ingested_at DESC
    ) AS rn_latest
FROM raw.orders_raw
WHERE source_order_id IS NOT NULL;

CREATE OR REPLACE VIEW staging.stg_order_items AS
SELECT
    TRIM(source_order_item_id) AS order_item_nk,
    TRIM(source_order_id) AS order_nk,
    TRIM(source_product_id) AS product_nk,
    INITCAP(TRIM(product_name)) AS product_name,
    LOWER(TRIM(category)) AS category,
    CAST(NULLIF(quantity, '') AS INTEGER) AS quantity,
    CAST(NULLIF(unit_price, '') AS NUMERIC(18, 2)) AS unit_price,
    CAST(COALESCE(NULLIF(discount_amount, ''), '0') AS NUMERIC(18, 2)) AS discount_amount,
    ingestion_batch_id,
    ingested_at,
    ROW_NUMBER() OVER (
        PARTITION BY TRIM(source_order_item_id)
        ORDER BY ingested_at DESC
    ) AS rn_latest
FROM raw.order_items_raw
WHERE source_order_item_id IS NOT NULL;

CREATE OR REPLACE VIEW staging.stg_payments AS
SELECT
    TRIM(source_payment_id) AS payment_nk,
    TRIM(source_order_id) AS order_nk,
    LOWER(TRIM(payment_method)) AS payment_method,
    LOWER(TRIM(payment_status)) AS payment_status,
    CAST(NULLIF(amount, '') AS NUMERIC(18, 2)) AS amount,
    CAST(paid_at AS TIMESTAMP) AS paid_at,
    ingestion_batch_id,
    ingested_at,
    ROW_NUMBER() OVER (
        PARTITION BY TRIM(source_payment_id)
        ORDER BY CAST(paid_at AS TIMESTAMP) DESC NULLS LAST, ingested_at DESC
    ) AS rn_latest
FROM raw.payments_raw
WHERE source_payment_id IS NOT NULL;


/*
===============================================================================
4. VALIDACIONES DE CALIDAD DE DATOS
===============================================================================

Estas consultas son muy comunes en pruebas tecnicas:
- Duplicados.
- Nulos en llaves.
- Montos negativos.
- Integridad referencial.
- Reconciliacion entre ordenes, items y pagos.
*/

-- 4.1 Duplicados por llave natural en raw.
SELECT
    'customers_raw' AS table_name,
    source_customer_id AS natural_key,
    COUNT(*) AS records
FROM raw.customers_raw
GROUP BY source_customer_id
HAVING COUNT(*) > 1;

SELECT
    'orders_raw' AS table_name,
    source_order_id AS natural_key,
    COUNT(*) AS records
FROM raw.orders_raw
GROUP BY source_order_id
HAVING COUNT(*) > 1;

-- 4.2 Nulos en llaves criticas.
SELECT 'orders_without_customer' AS check_name, COUNT(*) AS failed_records
FROM staging.stg_orders
WHERE customer_nk IS NULL OR customer_nk = '';

-- 4.3 Montos invalidos.
SELECT 'orders_negative_amount' AS check_name, COUNT(*) AS failed_records
FROM staging.stg_orders
WHERE total_amount < 0;

SELECT 'items_invalid_quantity_or_price' AS check_name, COUNT(*) AS failed_records
FROM staging.stg_order_items
WHERE quantity <= 0 OR unit_price < 0 OR discount_amount < 0;

-- 4.4 Ordenes sin cliente valido.
SELECT
    o.order_nk,
    o.customer_nk,
    o.order_created_at
FROM staging.stg_orders o
LEFT JOIN staging.stg_customers c
    ON o.customer_nk = c.customer_nk
   AND c.rn_latest = 1
WHERE o.rn_latest = 1
  AND c.customer_nk IS NULL;

-- 4.5 Reconciliacion: total de orden vs suma de items.
WITH item_totals AS (
    SELECT
        order_nk,
        SUM(quantity * unit_price - discount_amount) AS items_total
    FROM staging.stg_order_items
    WHERE rn_latest = 1
    GROUP BY order_nk
)
SELECT
    o.order_nk,
    o.total_amount AS order_total,
    i.items_total,
    o.total_amount - i.items_total AS difference
FROM staging.stg_orders o
LEFT JOIN item_totals i
    ON o.order_nk = i.order_nk
WHERE o.rn_latest = 1
  AND ABS(COALESCE(o.total_amount, 0) - COALESCE(i.items_total, 0)) > 0.01;


/*
===============================================================================
5. TABLAS WAREHOUSE: MODELO DIMENSIONAL
===============================================================================

Modelo estrella:
- dim_customer: dimension de clientes con SCD Type 2.
- dim_product: dimension de productos.
- dim_date: dimension calendario.
- fact_order_items: hecho a nivel item.
- fact_payments: hecho de pagos.
*/

CREATE TABLE warehouse.dim_customer (
    customer_sk            BIGSERIAL PRIMARY KEY,
    customer_nk            TEXT NOT NULL,
    full_name              TEXT,
    email                  TEXT,
    phone                  TEXT,
    country                TEXT,
    city                   TEXT,
    valid_from             TIMESTAMP NOT NULL,
    valid_to               TIMESTAMP,
    is_current             BOOLEAN NOT NULL DEFAULT TRUE,
    record_hash            TEXT NOT NULL,
    created_at             TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at             TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE UNIQUE INDEX ux_dim_customer_current
ON warehouse.dim_customer(customer_nk)
WHERE is_current = TRUE;

CREATE TABLE warehouse.dim_product (
    product_sk             BIGSERIAL PRIMARY KEY,
    product_nk             TEXT NOT NULL UNIQUE,
    product_name           TEXT,
    category               TEXT,
    created_at             TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at             TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE warehouse.dim_date (
    date_sk                INTEGER PRIMARY KEY,
    date_value             DATE NOT NULL UNIQUE,
    year_number            INTEGER NOT NULL,
    quarter_number         INTEGER NOT NULL,
    month_number           INTEGER NOT NULL,
    month_name             TEXT NOT NULL,
    day_of_month           INTEGER NOT NULL,
    day_of_week            INTEGER NOT NULL,
    week_of_year           INTEGER NOT NULL,
    is_weekend             BOOLEAN NOT NULL
);

CREATE TABLE warehouse.fact_order_items (
    order_item_sk          BIGSERIAL PRIMARY KEY,
    order_item_nk          TEXT NOT NULL UNIQUE,
    order_nk               TEXT NOT NULL,
    customer_sk            BIGINT NOT NULL REFERENCES warehouse.dim_customer(customer_sk),
    product_sk             BIGINT NOT NULL REFERENCES warehouse.dim_product(product_sk),
    order_date_sk          INTEGER NOT NULL REFERENCES warehouse.dim_date(date_sk),
    order_status           TEXT NOT NULL,
    currency               TEXT NOT NULL,
    quantity               INTEGER NOT NULL,
    unit_price             NUMERIC(18, 2) NOT NULL,
    discount_amount        NUMERIC(18, 2) NOT NULL DEFAULT 0,
    gross_amount           NUMERIC(18, 2) NOT NULL,
    net_amount             NUMERIC(18, 2) NOT NULL,
    source_system          TEXT,
    ingestion_batch_id     TEXT,
    created_at             TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at             TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE warehouse.fact_payments (
    payment_sk             BIGSERIAL PRIMARY KEY,
    payment_nk             TEXT NOT NULL UNIQUE,
    order_nk               TEXT NOT NULL,
    payment_method         TEXT,
    payment_status         TEXT,
    amount                 NUMERIC(18, 2),
    paid_at                TIMESTAMP,
    paid_date_sk           INTEGER REFERENCES warehouse.dim_date(date_sk),
    ingestion_batch_id     TEXT,
    created_at             TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at             TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);


/*
===============================================================================
6. DIMENSION DE FECHAS
===============================================================================
*/

INSERT INTO warehouse.dim_date (
    date_sk,
    date_value,
    year_number,
    quarter_number,
    month_number,
    month_name,
    day_of_month,
    day_of_week,
    week_of_year,
    is_weekend
)
SELECT
    TO_CHAR(d::DATE, 'YYYYMMDD')::INTEGER AS date_sk,
    d::DATE AS date_value,
    EXTRACT(YEAR FROM d)::INTEGER AS year_number,
    EXTRACT(QUARTER FROM d)::INTEGER AS quarter_number,
    EXTRACT(MONTH FROM d)::INTEGER AS month_number,
    TO_CHAR(d, 'Month') AS month_name,
    EXTRACT(DAY FROM d)::INTEGER AS day_of_month,
    EXTRACT(ISODOW FROM d)::INTEGER AS day_of_week,
    EXTRACT(WEEK FROM d)::INTEGER AS week_of_year,
    CASE WHEN EXTRACT(ISODOW FROM d) IN (6, 7) THEN TRUE ELSE FALSE END AS is_weekend
FROM GENERATE_SERIES('2024-01-01'::DATE, '2025-12-31'::DATE, INTERVAL '1 day') AS d
ON CONFLICT (date_sk) DO NOTHING;


/*
===============================================================================
7. CARGA DE DIMENSION PRODUCTO
===============================================================================

Ejemplo de upsert con ON CONFLICT.
*/

INSERT INTO warehouse.dim_product (
    product_nk,
    product_name,
    category
)
SELECT DISTINCT
    product_nk,
    product_name,
    category
FROM staging.stg_order_items
WHERE rn_latest = 1
  AND product_nk IS NOT NULL
ON CONFLICT (product_nk)
DO UPDATE SET
    product_name = EXCLUDED.product_name,
    category = EXCLUDED.category,
    updated_at = CURRENT_TIMESTAMP;


/*
===============================================================================
8. SCD TYPE 2 PARA DIM_CUSTOMER
===============================================================================

Objetivo:
- Si llega un cliente nuevo, insertar.
- Si cambia un atributo relevante, cerrar version actual e insertar nueva version.
- Mantener historial.

record_hash representa los atributos historizables.
*/

WITH latest_customers AS (
    SELECT
        customer_nk,
        full_name,
        email,
        phone,
        country,
        city,
        updated_at,
        MD5(CONCAT_WS('|',
            COALESCE(full_name, ''),
            COALESCE(email, ''),
            COALESCE(phone, ''),
            COALESCE(country, ''),
            COALESCE(city, '')
        )) AS record_hash
    FROM staging.stg_customers
    WHERE rn_latest = 1
),
changed_customers AS (
    SELECT
        s.*
    FROM latest_customers s
    LEFT JOIN warehouse.dim_customer d
        ON s.customer_nk = d.customer_nk
       AND d.is_current = TRUE
    WHERE d.customer_nk IS NULL
       OR d.record_hash <> s.record_hash
),
closed_old_versions AS (
    UPDATE warehouse.dim_customer d
    SET
        valid_to = c.updated_at,
        is_current = FALSE,
        updated_at = CURRENT_TIMESTAMP
    FROM changed_customers c
    WHERE d.customer_nk = c.customer_nk
      AND d.is_current = TRUE
      AND d.record_hash <> c.record_hash
    RETURNING d.customer_nk
)
INSERT INTO warehouse.dim_customer (
    customer_nk,
    full_name,
    email,
    phone,
    country,
    city,
    valid_from,
    valid_to,
    is_current,
    record_hash
)
SELECT
    customer_nk,
    full_name,
    email,
    phone,
    country,
    city,
    COALESCE(updated_at, CURRENT_TIMESTAMP) AS valid_from,
    NULL AS valid_to,
    TRUE AS is_current,
    record_hash
FROM changed_customers;


/*
===============================================================================
9. CARGA DEL HECHO FACT_ORDER_ITEMS
===============================================================================

Nivel de granularidad:
1 fila = 1 item de una orden.

Se toma el cliente vigente al momento de la orden:
order_created_at >= valid_from
and order_created_at < valid_to, o valid_to es NULL.
*/

INSERT INTO warehouse.fact_order_items (
    order_item_nk,
    order_nk,
    customer_sk,
    product_sk,
    order_date_sk,
    order_status,
    currency,
    quantity,
    unit_price,
    discount_amount,
    gross_amount,
    net_amount,
    source_system,
    ingestion_batch_id
)
SELECT
    i.order_item_nk,
    o.order_nk,
    c.customer_sk,
    p.product_sk,
    TO_CHAR(o.order_created_at::DATE, 'YYYYMMDD')::INTEGER AS order_date_sk,
    o.order_status,
    o.currency,
    i.quantity,
    i.unit_price,
    i.discount_amount,
    i.quantity * i.unit_price AS gross_amount,
    i.quantity * i.unit_price - i.discount_amount AS net_amount,
    o.source_system,
    o.ingestion_batch_id
FROM staging.stg_order_items i
JOIN staging.stg_orders o
    ON i.order_nk = o.order_nk
   AND o.rn_latest = 1
JOIN warehouse.dim_customer c
    ON o.customer_nk = c.customer_nk
   AND o.order_created_at >= c.valid_from
   AND o.order_created_at < COALESCE(c.valid_to, '9999-12-31'::TIMESTAMP)
JOIN warehouse.dim_product p
    ON i.product_nk = p.product_nk
WHERE i.rn_latest = 1
ON CONFLICT (order_item_nk)
DO UPDATE SET
    order_nk = EXCLUDED.order_nk,
    customer_sk = EXCLUDED.customer_sk,
    product_sk = EXCLUDED.product_sk,
    order_date_sk = EXCLUDED.order_date_sk,
    order_status = EXCLUDED.order_status,
    currency = EXCLUDED.currency,
    quantity = EXCLUDED.quantity,
    unit_price = EXCLUDED.unit_price,
    discount_amount = EXCLUDED.discount_amount,
    gross_amount = EXCLUDED.gross_amount,
    net_amount = EXCLUDED.net_amount,
    updated_at = CURRENT_TIMESTAMP;


/*
===============================================================================
10. CARGA DEL HECHO FACT_PAYMENTS
===============================================================================
*/

INSERT INTO warehouse.fact_payments (
    payment_nk,
    order_nk,
    payment_method,
    payment_status,
    amount,
    paid_at,
    paid_date_sk,
    ingestion_batch_id
)
SELECT
    payment_nk,
    order_nk,
    payment_method,
    payment_status,
    amount,
    paid_at,
    CASE
        WHEN paid_at IS NOT NULL THEN TO_CHAR(paid_at::DATE, 'YYYYMMDD')::INTEGER
        ELSE NULL
    END AS paid_date_sk,
    ingestion_batch_id
FROM staging.stg_payments
WHERE rn_latest = 1
ON CONFLICT (payment_nk)
DO UPDATE SET
    order_nk = EXCLUDED.order_nk,
    payment_method = EXCLUDED.payment_method,
    payment_status = EXCLUDED.payment_status,
    amount = EXCLUDED.amount,
    paid_at = EXCLUDED.paid_at,
    paid_date_sk = EXCLUDED.paid_date_sk,
    ingestion_batch_id = EXCLUDED.ingestion_batch_id,
    updated_at = CURRENT_TIMESTAMP;


/*
===============================================================================
11. AUDITORIA Y WATERMARK PARA CARGAS INCREMENTALES
===============================================================================
*/

CREATE TABLE audit.etl_watermark (
    pipeline_name          TEXT PRIMARY KEY,
    source_table           TEXT NOT NULL,
    last_watermark_value   TIMESTAMP,
    updated_at             TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO audit.etl_watermark (pipeline_name, source_table, last_watermark_value)
VALUES
('load_orders', 'raw.orders_raw', '1900-01-01'::TIMESTAMP)
ON CONFLICT (pipeline_name) DO NOTHING;

-- Ejemplo: seleccionar solo registros nuevos o actualizados desde el ultimo watermark.
WITH watermark AS (
    SELECT last_watermark_value
    FROM audit.etl_watermark
    WHERE pipeline_name = 'load_orders'
),
incremental_orders AS (
    SELECT *
    FROM raw.orders_raw
    WHERE ingested_at > (SELECT last_watermark_value FROM watermark)
)
SELECT *
FROM incremental_orders;

-- Al final de un pipeline exitoso, actualizar watermark.
UPDATE audit.etl_watermark
SET
    last_watermark_value = (
        SELECT COALESCE(MAX(ingested_at), last_watermark_value)
        FROM raw.orders_raw
    ),
    updated_at = CURRENT_TIMESTAMP
WHERE pipeline_name = 'load_orders';


/*
===============================================================================
12. MERGE GENERICO
===============================================================================

MERGE es comun en entrevistas porque sirve para upserts.
PostgreSQL lo soporta desde la version 15.
Snowflake, BigQuery, SQL Server y Databricks tambien lo soportan con pequenas diferencias.
*/

-- Ejemplo conceptual con dim_product.
MERGE INTO warehouse.dim_product AS target
USING (
    SELECT DISTINCT
        product_nk,
        product_name,
        category
    FROM staging.stg_order_items
    WHERE rn_latest = 1
) AS source
ON target.product_nk = source.product_nk
WHEN MATCHED AND (
       target.product_name IS DISTINCT FROM source.product_name
    OR target.category IS DISTINCT FROM source.category
)
THEN UPDATE SET
    product_name = source.product_name,
    category = source.category,
    updated_at = CURRENT_TIMESTAMP
WHEN NOT MATCHED
THEN INSERT (
    product_nk,
    product_name,
    category
)
VALUES (
    source.product_nk,
    source.product_name,
    source.category
);


/*
===============================================================================
13. CONSULTAS ANALITICAS CON CTEs
===============================================================================
*/

-- 13.1 Ventas diarias.
WITH daily_sales AS (
    SELECT
        d.date_value,
        f.currency,
        COUNT(DISTINCT f.order_nk) AS orders,
        SUM(f.quantity) AS units_sold,
        SUM(f.net_amount) AS revenue
    FROM warehouse.fact_order_items f
    JOIN warehouse.dim_date d
        ON f.order_date_sk = d.date_sk
    WHERE f.order_status = 'paid'
    GROUP BY d.date_value, f.currency
)
SELECT *
FROM daily_sales
ORDER BY date_value, currency;

-- 13.2 Ventas mensuales con variacion mes contra mes.
WITH monthly_sales AS (
    SELECT
        DATE_TRUNC('month', d.date_value)::DATE AS month_date,
        f.currency,
        SUM(f.net_amount) AS revenue
    FROM warehouse.fact_order_items f
    JOIN warehouse.dim_date d
        ON f.order_date_sk = d.date_sk
    WHERE f.order_status = 'paid'
    GROUP BY 1, 2
),
with_lag AS (
    SELECT
        month_date,
        currency,
        revenue,
        LAG(revenue) OVER (
            PARTITION BY currency
            ORDER BY month_date
        ) AS previous_month_revenue
    FROM monthly_sales
)
SELECT
    month_date,
    currency,
    revenue,
    previous_month_revenue,
    CASE
        WHEN previous_month_revenue IS NULL OR previous_month_revenue = 0 THEN NULL
        ELSE revenue / previous_month_revenue - 1
    END AS month_over_month_growth
FROM with_lag
ORDER BY month_date, currency;

-- 13.3 Top productos por revenue.
SELECT
    p.category,
    p.product_name,
    SUM(f.net_amount) AS revenue,
    SUM(f.quantity) AS units_sold,
    RANK() OVER (
        PARTITION BY p.category
        ORDER BY SUM(f.net_amount) DESC
    ) AS rank_in_category
FROM warehouse.fact_order_items f
JOIN warehouse.dim_product p
    ON f.product_sk = p.product_sk
WHERE f.order_status = 'paid'
GROUP BY p.category, p.product_name
ORDER BY p.category, rank_in_category;


/*
===============================================================================
14. WINDOW FUNCTIONS FRECUENTES EN PRUEBAS TECNICAS
===============================================================================
*/

-- 14.1 Primera compra de cada cliente.
WITH customer_orders AS (
    SELECT
        c.customer_nk,
        f.order_nk,
        d.date_value AS order_date,
        SUM(f.net_amount) AS order_amount
    FROM warehouse.fact_order_items f
    JOIN warehouse.dim_customer c
        ON f.customer_sk = c.customer_sk
    JOIN warehouse.dim_date d
        ON f.order_date_sk = d.date_sk
    WHERE f.order_status = 'paid'
    GROUP BY c.customer_nk, f.order_nk, d.date_value
),
ranked AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            PARTITION BY customer_nk
            ORDER BY order_date, order_nk
        ) AS order_number
    FROM customer_orders
)
SELECT *
FROM ranked
WHERE order_number = 1;

-- 14.2 Revenue acumulado por cliente.
WITH customer_orders AS (
    SELECT
        c.customer_nk,
        f.order_nk,
        d.date_value AS order_date,
        SUM(f.net_amount) AS order_amount
    FROM warehouse.fact_order_items f
    JOIN warehouse.dim_customer c
        ON f.customer_sk = c.customer_sk
    JOIN warehouse.dim_date d
        ON f.order_date_sk = d.date_sk
    WHERE f.order_status = 'paid'
    GROUP BY c.customer_nk, f.order_nk, d.date_value
)
SELECT
    customer_nk,
    order_nk,
    order_date,
    order_amount,
    SUM(order_amount) OVER (
        PARTITION BY customer_nk
        ORDER BY order_date, order_nk
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS lifetime_value_running
FROM customer_orders
ORDER BY customer_nk, order_date;

-- 14.3 Media movil de 7 dias.
WITH daily_sales AS (
    SELECT
        d.date_value,
        SUM(f.net_amount) AS revenue
    FROM warehouse.fact_order_items f
    JOIN warehouse.dim_date d
        ON f.order_date_sk = d.date_sk
    WHERE f.order_status = 'paid'
    GROUP BY d.date_value
)
SELECT
    date_value,
    revenue,
    AVG(revenue) OVER (
        ORDER BY date_value
        ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
    ) AS revenue_moving_avg_7d
FROM daily_sales
ORDER BY date_value;


/*
===============================================================================
15. COHORTES Y RETENCION
===============================================================================

Cohorte por mes de primera compra.
*/

WITH orders_by_customer AS (
    SELECT
        c.customer_nk,
        f.order_nk,
        DATE_TRUNC('month', d.date_value)::DATE AS order_month,
        SUM(f.net_amount) AS order_amount
    FROM warehouse.fact_order_items f
    JOIN warehouse.dim_customer c
        ON f.customer_sk = c.customer_sk
    JOIN warehouse.dim_date d
        ON f.order_date_sk = d.date_sk
    WHERE f.order_status = 'paid'
    GROUP BY c.customer_nk, f.order_nk, DATE_TRUNC('month', d.date_value)::DATE
),
first_purchase AS (
    SELECT
        customer_nk,
        MIN(order_month) AS cohort_month
    FROM orders_by_customer
    GROUP BY customer_nk
),
cohort_activity AS (
    SELECT
        f.cohort_month,
        o.order_month,
        (
            EXTRACT(YEAR FROM AGE(o.order_month, f.cohort_month)) * 12
            + EXTRACT(MONTH FROM AGE(o.order_month, f.cohort_month))
        )::INTEGER AS months_since_first_purchase,
        COUNT(DISTINCT o.customer_nk) AS active_customers,
        SUM(o.order_amount) AS revenue
    FROM orders_by_customer o
    JOIN first_purchase f
        ON o.customer_nk = f.customer_nk
    GROUP BY f.cohort_month, o.order_month
)
SELECT
    cohort_month,
    months_since_first_purchase,
    active_customers,
    revenue
FROM cohort_activity
ORDER BY cohort_month, months_since_first_purchase;


/*
===============================================================================
16. RECONCILIACION POST-CARGA
===============================================================================
*/

-- 16.1 Ordenes raw vs fact.
WITH raw_orders AS (
    SELECT COUNT(DISTINCT source_order_id) AS raw_order_count
    FROM raw.orders_raw
),
fact_orders AS (
    SELECT COUNT(DISTINCT order_nk) AS fact_order_count
    FROM warehouse.fact_order_items
)
SELECT
    raw_order_count,
    fact_order_count,
    raw_order_count - fact_order_count AS difference
FROM raw_orders
CROSS JOIN fact_orders;

-- 16.2 Revenue staging vs warehouse.
WITH staging_revenue AS (
    SELECT
        SUM(quantity * unit_price - discount_amount) AS revenue
    FROM staging.stg_order_items i
    JOIN staging.stg_orders o
        ON i.order_nk = o.order_nk
       AND o.rn_latest = 1
    WHERE i.rn_latest = 1
      AND o.order_status = 'paid'
),
warehouse_revenue AS (
    SELECT
        SUM(net_amount) AS revenue
    FROM warehouse.fact_order_items
    WHERE order_status = 'paid'
)
SELECT
    s.revenue AS staging_revenue,
    w.revenue AS warehouse_revenue,
    s.revenue - w.revenue AS difference
FROM staging_revenue s
CROSS JOIN warehouse_revenue w;


/*
===============================================================================
17. TABLA DE LOGS DE EJECUCION
===============================================================================
*/

CREATE TABLE audit.etl_run_log (
    run_id                 BIGSERIAL PRIMARY KEY,
    pipeline_name          TEXT NOT NULL,
    started_at             TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    finished_at            TIMESTAMP,
    status                 TEXT NOT NULL CHECK (status IN ('running', 'success', 'failed')),
    rows_read              BIGINT,
    rows_written           BIGINT,
    error_message          TEXT
);

-- Inicio del pipeline.
INSERT INTO audit.etl_run_log (
    pipeline_name,
    status
)
VALUES (
    'daily_orders_pipeline',
    'running'
);

-- Fin exitoso del pipeline.
UPDATE audit.etl_run_log
SET
    finished_at = CURRENT_TIMESTAMP,
    status = 'success',
    rows_read = (SELECT COUNT(*) FROM raw.orders_raw),
    rows_written = (SELECT COUNT(*) FROM warehouse.fact_order_items)
WHERE run_id = (
    SELECT MAX(run_id)
    FROM audit.etl_run_log
    WHERE pipeline_name = 'daily_orders_pipeline'
);


/*
===============================================================================
18. OPTIMIZACION: INDICES
===============================================================================
*/

-- Indices para joins frecuentes.
CREATE INDEX IF NOT EXISTS ix_stg_orders_customer_nk
ON raw.orders_raw(source_customer_id);

CREATE INDEX IF NOT EXISTS ix_fact_order_items_order_nk
ON warehouse.fact_order_items(order_nk);

CREATE INDEX IF NOT EXISTS ix_fact_order_items_customer_sk
ON warehouse.fact_order_items(customer_sk);

CREATE INDEX IF NOT EXISTS ix_fact_order_items_product_sk
ON warehouse.fact_order_items(product_sk);

CREATE INDEX IF NOT EXISTS ix_fact_order_items_order_date_sk
ON warehouse.fact_order_items(order_date_sk);

CREATE INDEX IF NOT EXISTS ix_fact_payments_order_nk
ON warehouse.fact_payments(order_nk);

-- Recolectar estadisticas en PostgreSQL.
ANALYZE warehouse.fact_order_items;
ANALYZE warehouse.fact_payments;
ANALYZE warehouse.dim_customer;
ANALYZE warehouse.dim_product;


/*
===============================================================================
19. PARTICIONAMIENTO BASICO EN POSTGRESQL
===============================================================================

Ejemplo para tablas grandes de hechos.
En produccion, suele particionarse por fecha de evento o ingestion.
*/

DROP TABLE IF EXISTS warehouse.fact_events_partitioned CASCADE;

CREATE TABLE warehouse.fact_events_partitioned (
    event_id               TEXT NOT NULL,
    event_date             DATE NOT NULL,
    customer_nk            TEXT,
    event_type             TEXT,
    payload                JSONB,
    ingested_at            TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (event_id, event_date)
) PARTITION BY RANGE (event_date);

CREATE TABLE warehouse.fact_events_2024_03
PARTITION OF warehouse.fact_events_partitioned
FOR VALUES FROM ('2024-03-01') TO ('2024-04-01');

CREATE TABLE warehouse.fact_events_2024_04
PARTITION OF warehouse.fact_events_partitioned
FOR VALUES FROM ('2024-04-01') TO ('2024-05-01');

INSERT INTO warehouse.fact_events_partitioned (
    event_id,
    event_date,
    customer_nk,
    event_type,
    payload
)
VALUES
('E001', '2024-03-01', 'C001', 'page_view', '{"page": "home"}'),
('E002', '2024-04-10', 'C002', 'purchase',  '{"order_id": "O1002"}');


/*
===============================================================================
20. TRABAJO CON JSON
===============================================================================

Muchos retos de ingenieria de datos incluyen columnas semi-estructuradas.
*/

SELECT
    event_id,
    event_date,
    event_type,
    payload ->> 'page' AS page_name,
    payload ->> 'order_id' AS order_id
FROM warehouse.fact_events_partitioned;

-- Extraer claves de JSON.
SELECT
    event_id,
    key,
    value
FROM warehouse.fact_events_partitioned,
LATERAL JSONB_EACH_TEXT(payload);


/*
===============================================================================
21. CONSULTAS DE ENTREVISTA MUY COMUNES
===============================================================================
*/

-- 21.1 Encontrar clientes con mas de una orden pagada.
SELECT
    c.customer_nk,
    c.full_name,
    COUNT(DISTINCT f.order_nk) AS paid_orders,
    SUM(f.net_amount) AS revenue
FROM warehouse.fact_order_items f
JOIN warehouse.dim_customer c
    ON f.customer_sk = c.customer_sk
WHERE f.order_status = 'paid'
  AND c.is_current = TRUE
GROUP BY c.customer_nk, c.full_name
HAVING COUNT(DISTINCT f.order_nk) > 1
ORDER BY revenue DESC;

-- 21.2 Encontrar el segundo pedido de cada cliente.
WITH customer_orders AS (
    SELECT
        c.customer_nk,
        f.order_nk,
        MIN(d.date_value) AS order_date,
        SUM(f.net_amount) AS order_amount
    FROM warehouse.fact_order_items f
    JOIN warehouse.dim_customer c
        ON f.customer_sk = c.customer_sk
    JOIN warehouse.dim_date d
        ON f.order_date_sk = d.date_sk
    WHERE f.order_status = 'paid'
    GROUP BY c.customer_nk, f.order_nk
),
ranked AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            PARTITION BY customer_nk
            ORDER BY order_date, order_nk
        ) AS rn
    FROM customer_orders
)
SELECT *
FROM ranked
WHERE rn = 2;

-- 21.3 Clientes sin ordenes.
SELECT
    c.customer_nk,
    c.full_name,
    c.email
FROM warehouse.dim_customer c
LEFT JOIN warehouse.fact_order_items f
    ON c.customer_sk = f.customer_sk
WHERE c.is_current = TRUE
  AND f.order_item_sk IS NULL;

-- 21.4 Productos vendidos en un mes pero no en el siguiente.
WITH product_month_sales AS (
    SELECT DISTINCT
        p.product_nk,
        p.product_name,
        DATE_TRUNC('month', d.date_value)::DATE AS sale_month
    FROM warehouse.fact_order_items f
    JOIN warehouse.dim_product p
        ON f.product_sk = p.product_sk
    JOIN warehouse.dim_date d
        ON f.order_date_sk = d.date_sk
    WHERE f.order_status = 'paid'
)
SELECT
    m1.product_nk,
    m1.product_name,
    m1.sale_month AS sold_in_month,
    m1.sale_month + INTERVAL '1 month' AS not_sold_in_next_month
FROM product_month_sales m1
LEFT JOIN product_month_sales m2
    ON m1.product_nk = m2.product_nk
   AND m2.sale_month = m1.sale_month + INTERVAL '1 month'
WHERE m2.product_nk IS NULL;

-- 21.5 Percentiles de valor de orden.
WITH order_amounts AS (
    SELECT
        order_nk,
        SUM(net_amount) AS order_amount
    FROM warehouse.fact_order_items
    WHERE order_status = 'paid'
    GROUP BY order_nk
)
SELECT
    PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY order_amount) AS p50_order_amount,
    PERCENTILE_CONT(0.90) WITHIN GROUP (ORDER BY order_amount) AS p90_order_amount,
    PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY order_amount) AS p95_order_amount
FROM order_amounts;


/*
===============================================================================
22. DATA QUALITY SCORECARD
===============================================================================
*/

WITH checks AS (
    SELECT
        'orders_without_customer' AS check_name,
        COUNT(*) AS failed_records
    FROM staging.stg_orders o
    LEFT JOIN staging.stg_customers c
        ON o.customer_nk = c.customer_nk
       AND c.rn_latest = 1
    WHERE o.rn_latest = 1
      AND c.customer_nk IS NULL

    UNION ALL

    SELECT
        'orders_negative_amount' AS check_name,
        COUNT(*) AS failed_records
    FROM staging.stg_orders
    WHERE rn_latest = 1
      AND total_amount < 0

    UNION ALL

    SELECT
        'items_invalid_quantity_or_price' AS check_name,
        COUNT(*) AS failed_records
    FROM staging.stg_order_items
    WHERE rn_latest = 1
      AND (quantity <= 0 OR unit_price < 0 OR discount_amount < 0)

    UNION ALL

    SELECT
        'payments_without_order' AS check_name,
        COUNT(*) AS failed_records
    FROM staging.stg_payments p
    LEFT JOIN staging.stg_orders o
        ON p.order_nk = o.order_nk
       AND o.rn_latest = 1
    WHERE p.rn_latest = 1
      AND o.order_nk IS NULL
)
SELECT
    check_name,
    failed_records,
    CASE
        WHEN failed_records = 0 THEN 'pass'
        ELSE 'fail'
    END AS status
FROM checks
ORDER BY status, check_name;


/*
===============================================================================
23. RESUMEN FINAL PARA PRESENTAR EN ENTREVISTA
===============================================================================

Puntos clave que puedes explicar:

1. Raw conserva trazabilidad y datos casi sin transformar.
2. Staging tipa, limpia, normaliza y deduplica.
3. Warehouse usa modelo dimensional para analitica.
4. Las cargas incrementales se controlan con watermark.
5. El upsert evita duplicados y actualiza cambios.
6. SCD Type 2 conserva historial de cambios en dimensiones.
7. Las validaciones de calidad previenen errores aguas abajo.
8. La reconciliacion compara conteos y montos entre capas.
9. Los indices y particiones mejoran rendimiento en tablas grandes.
10. Los logs permiten observabilidad y auditoria de pipelines.
*/
