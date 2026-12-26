-- ============================================================
-- ZIPPTO NIGHT OWL
-- DATA QUALITY AND CLEANING QUERIES
-- SQL Dialect: PostgreSQL
-- ============================================================

-- 1. Inspect raw order records
SELECT
    COUNT(*) AS total_raw_rows,
    COUNT(DISTINCT order_id) AS distinct_order_ids
FROM orders;


-- 2. Identify duplicate order IDs
SELECT
    order_id,
    COUNT(*) AS occurrences
FROM orders
GROUP BY order_id
HAVING COUNT(*) > 1
ORDER BY occurrences DESC;


-- 3. Identify exact duplicate records
SELECT
    order_id,
    customer_id,
    store_id,
    rider_id,
    city,
    created_at,
    status,
    gmv,
    COUNT(*) AS occurrences
FROM orders
GROUP BY
    order_id,
    customer_id,
    store_id,
    rider_id,
    city,
    created_at,
    status,
    gmv
HAVING COUNT(*) > 1;


-- 4. Normalize city spellings
SELECT
    LOWER(TRIM(city)) AS normalized_city,
    COUNT(*) AS row_count
FROM orders
GROUP BY LOWER(TRIM(city))
ORDER BY row_count DESC;


-- 5. Identify test orders
SELECT
    COUNT(*) AS test_order_count
FROM orders
WHERE is_test = TRUE;


-- 6. Inspect order statuses
SELECT
    status,
    COUNT(*) AS row_count
FROM orders
GROUP BY status
ORDER BY row_count DESC;


-- 7. Identify refund rows represented by negative GMV
SELECT
    COUNT(*) AS negative_gmv_rows,
    SUM(gmv) AS total_negative_gmv
FROM orders
WHERE gmv < 0;


-- 8. Identify UTC timestamps marked with Z
SELECT
    COUNT(*) AS utc_timestamp_rows
FROM orders
WHERE created_at LIKE '%Z';


-- 9. Cleaned delivered-order view
-- Assumes duplicate IDs have already been resolved
-- and city_clean / created_at_ist are available
-- in the cleaned analysis table.

SELECT *
FROM cleaned_orders
WHERE status = 'delivered'
  AND is_test = FALSE;


-- 10. Validate duplicate IDs in cleaned data
SELECT
    order_id,
    COUNT(*) AS occurrences
FROM cleaned_orders
GROUP BY order_id
HAVING COUNT(*) > 1;


-- 11. Validate normalized city values
SELECT
    city_clean,
    COUNT(*) AS order_count
FROM cleaned_orders
GROUP BY city_clean
ORDER BY order_count DESC;


-- 12. Validate delivered records
SELECT
    COUNT(*) AS cleaned_delivered_orders
FROM cleaned_orders
WHERE status = 'delivered'
  AND is_test = FALSE;