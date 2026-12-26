/*
Zippto Night Owl - Business Analysis (MySQL 8.0+)

Expected imported source tables:
  orders(order_id, customer_id, store_id, rider_id, city, created_at,
         source_system, status, gmv, discount, delivery_fee, promo_code,
         promised_minutes, delivered_minutes, is_test)
  customers(customer_id, city, signup_date)
  stores(store_id, city, night_enabled)
  riders(rider_id, city)
  experiment_assignment(customer_id, experiment_group, assigned_at)
  cost_rider_by_hour(hour, rider_cost_per_order)

Import each CSV into a MySQL table with the matching name before running.
MySQL 8.0+ is required (CTEs and window functions).

/* Cost assumptions verified against dataset/cost_sheet.json:
   gross_margin_on_goods = 0.22
   packaging_cost_per_order = INR 7.00
   night_store_cost_per_store_per_night = INR 2,300.00
   Hourly rider cost is read from cost_rider_by_hour.csv / table.
*/
SET @gross_margin_on_goods := 0.22;
SET @packaging_cost_per_order := 7.00;
SET @night_store_cost_per_store_per_night := 2300.00;

Timestamp assumption based on the cleaning notebook:
  app timestamps are IST; legacy_pos timestamps are UTC.
Night = 00:00:00 through 03:59:59 IST (hours 0-3).
Analysis period for launch questions = 2026-09-28 through 2026-11-22 inclusive.
Refund rows are preserved and linked to their original delivered order by order_id.
*/

/* ================================================================
   0. BUILD A REUSABLE CLEANED TABLE
   ================================================================ */

DROP TEMPORARY TABLE IF EXISTS cleaned_orders;

CREATE TEMPORARY TABLE cleaned_orders AS
WITH parsed AS (
    SELECT
        TRIM(order_id) AS order_id,
        TRIM(customer_id) AS customer_id,
        TRIM(store_id) AS store_id,
        TRIM(rider_id) AS rider_id,
        CASE
            WHEN LOWER(TRIM(city)) IN ('bombay', 'mumbai') THEN 'Mumbai'
            WHEN LOWER(TRIM(city)) IN ('bangalore', 'bengaluru', 'blr') THEN 'Bengaluru'
            WHEN LOWER(TRIM(city)) IN ('gurgaon', 'gurugram') THEN 'Gurugram'
            WHEN LOWER(TRIM(city)) IN ('hyderabad', 'hyd') THEN 'Hyderabad'
            ELSE TRIM(city)
        END AS city_clean,
        LOWER(TRIM(source_system)) AS source_system,
        UPPER(TRIM(status)) AS status,
        CAST(gmv AS DECIMAL(12,2)) AS gmv,
        CAST(discount AS DECIMAL(12,2)) AS discount,
        CAST(delivery_fee AS DECIMAL(12,2)) AS delivery_fee,
        TRIM(promo_code) AS promo_code,
        CAST(promised_minutes AS DECIMAL(10,2)) AS promised_minutes,
        CAST(delivered_minutes AS DECIMAL(10,2)) AS delivered_minutes,
        CASE
            WHEN LOWER(TRIM(CAST(is_test AS CHAR))) IN ('1','true','t','yes','y') THEN 1
            ELSE 0
        END AS is_test_clean,
        CASE
            WHEN LOWER(TRIM(source_system)) = 'app' THEN
                TIMESTAMPADD(
                    MINUTE, -330,
                    STR_TO_DATE(
                        LEFT(REPLACE(REPLACE(TRIM(created_at), 'T', ' '), 'Z', ''), 19),
                        '%Y-%m-%d %H:%i:%s'
                    )
                )
            WHEN LOWER(TRIM(source_system)) = 'legacy_pos' THEN
                STR_TO_DATE(
                    LEFT(REPLACE(REPLACE(TRIM(created_at), 'T', ' '), 'Z', ''), 19),
                    '%Y-%m-%d %H:%i:%s'
                )
            ELSE
                STR_TO_DATE(
                    LEFT(REPLACE(REPLACE(TRIM(created_at), 'T', ' '), 'Z', ''), 19),
                    '%Y-%m-%d %H:%i:%s'
                )
        END AS created_at_utc
    FROM orders
),
normalised AS (
    SELECT
        *,
        TIMESTAMPADD(MINUTE, 330, created_at_utc) AS created_at_ist
    FROM parsed
    WHERE created_at_utc IS NOT NULL
),
deduplicated AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            PARTITION BY
                order_id, customer_id, store_id, rider_id, city_clean,
                created_at_utc, source_system, status, gmv, discount,
                delivery_fee, promo_code, promised_minutes,
                delivered_minutes, is_test_clean
            ORDER BY order_id
        ) AS duplicate_rank
    FROM normalised
)
SELECT
    order_id, customer_id, store_id, rider_id, city_clean,
    source_system, status, gmv, discount, delivery_fee, promo_code,
    promised_minutes, delivered_minutes, is_test_clean AS is_test,
    created_at_utc, created_at_ist,
    DATE(created_at_ist) AS order_date,
    HOUR(created_at_ist) AS order_hour,
    DAYNAME(created_at_ist) AS order_day
FROM deduplicated
WHERE duplicate_rank = 1
  AND is_test_clean = 0;

/* Helpful indexes for the following analysis queries. */
CREATE INDEX idx_cleaned_order_date ON cleaned_orders(order_date);
CREATE INDEX idx_cleaned_customer ON cleaned_orders(customer_id);
CREATE INDEX idx_cleaned_store_date ON cleaned_orders(store_id, order_date);
CREATE INDEX idx_cleaned_status ON cleaned_orders(status);

/* M1 DATA-QUALITY AUDIT: raw counts, affected rows, and post-cleaning counts.
   City alias counts are rows requiring standardisation; source_system identifies
   the timestamp convention (app=IST, legacy_pos=UTC) documented above. */
SELECT 'Raw order rows' AS metric, COUNT(*) AS row_count FROM orders
UNION ALL
SELECT 'Raw duplicate order_id groups', COUNT(*)
FROM (SELECT order_id FROM orders GROUP BY order_id HAVING COUNT(*) > 1) x
UNION ALL
SELECT 'Extra rows removed by order_id deduplication', COALESCE(SUM(n-1),0)
FROM (SELECT order_id, COUNT(*) n FROM orders GROUP BY order_id HAVING COUNT(*) > 1) x
UNION ALL
SELECT 'Exact duplicate extra rows', COALESCE(SUM(n-1),0)
FROM (SELECT COUNT(*) n FROM orders GROUP BY order_id, customer_id, store_id, rider_id, city, created_at, source_system, status, gmv, discount, delivery_fee, promo_code, promised_minutes, delivered_minutes, is_test HAVING COUNT(*) > 1) x
UNION ALL
SELECT 'Rows with non-canonical city spellings', COUNT(*)
FROM orders WHERE LOWER(TRIM(city)) IN ('bombay','bangalore','blr','gurgaon','hyd')
UNION ALL
SELECT 'App rows interpreted as IST', COUNT(*) FROM orders WHERE LOWER(TRIM(source_system))='app'
UNION ALL
SELECT 'Legacy POS rows interpreted as UTC', COUNT(*) FROM orders WHERE LOWER(TRIM(source_system))='legacy_pos'
UNION ALL
SELECT 'Refund rows preserved for attribution', COUNT(*) FROM orders WHERE UPPER(TRIM(status))='REFUNDED'
UNION ALL
SELECT 'Negative-GMV refund rows', COUNT(*) FROM orders WHERE UPPER(TRIM(status))='REFUNDED' AND CAST(gmv AS DECIMAL(12,2)) < 0
UNION ALL
SELECT 'Test rows excluded', COUNT(*) FROM orders WHERE LOWER(TRIM(CAST(is_test AS CHAR))) IN ('1','true','t','yes','y')
UNION ALL
SELECT 'Rows after deduplication and test exclusion', COUNT(*) FROM cleaned_orders;

/* Common delivered-order population since launch. */
DROP TEMPORARY TABLE IF EXISTS delivered_launch;
CREATE TEMPORARY TABLE delivered_launch AS
SELECT *
FROM cleaned_orders
WHERE status = 'DELIVERED'
  AND created_at_ist >= '2026-09-28 00:00:00'
  AND created_at_ist <  '2026-11-23 00:00:00';

CREATE INDEX idx_delivered_launch_date ON delivered_launch(order_date);
CREATE INDEX idx_delivered_launch_customer ON delivered_launch(customer_id);

/* Cost-table integrity: every order hour must match exactly one rider-cost row. */
SELECT hour, COUNT(*) AS rows_for_hour
FROM cost_rider_by_hour
GROUP BY hour
HAVING COUNT(*) <> 1;

SELECT d.order_hour, COUNT(*) AS delivered_orders_without_rider_cost
FROM delivered_launch d
LEFT JOIN cost_rider_by_hour rc ON rc.hour = d.order_hour
WHERE rc.hour IS NULL
GROUP BY d.order_hour
ORDER BY d.order_hour;

/* ================================================================
   1. COST CALENDAR: ALL 896 NIGHT-ENABLED STORE-NIGHTS
   ================================================================ */
DROP TEMPORARY TABLE IF EXISTS night_store_calendar;
CREATE TEMPORARY TABLE night_store_calendar AS
WITH RECURSIVE calendar_dates AS (
    SELECT DATE('2026-09-28') AS night_date
    UNION ALL
    SELECT DATE_ADD(night_date, INTERVAL 1 DAY)
    FROM calendar_dates
    WHERE night_date < DATE('2026-11-22')
)
SELECT
    s.store_id,
    CASE
        WHEN LOWER(TRIM(s.city)) IN ('bombay','mumbai') THEN 'Mumbai'
        WHEN LOWER(TRIM(s.city)) IN ('bangalore','bengaluru','blr') THEN 'Bengaluru'
        WHEN LOWER(TRIM(s.city)) IN ('gurgaon','gurugram') THEN 'Gurugram'
        WHEN LOWER(TRIM(s.city)) IN ('hyderabad','hyd') THEN 'Hyderabad'
        ELSE TRIM(s.city)
    END AS city_clean,
    c.night_date,
    @night_store_cost_per_store_per_night AS store_night_cost
FROM stores s
CROSS JOIN calendar_dates c
WHERE LOWER(TRIM(CAST(s.night_enabled AS CHAR))) IN ('1','true','t','yes','y');

/* Validate expected store-night count and total fixed store cost. */
SELECT
    COUNT(*) AS eligible_store_nights,
    COUNT(DISTINCT store_id) AS night_enabled_stores,
    SUM(store_night_cost) AS total_store_cost_inr
FROM night_store_calendar;

/* Orders per store-night; left join preserves zero-order store-nights. */
DROP TEMPORARY TABLE IF EXISTS store_night_activity;
CREATE TEMPORARY TABLE store_night_activity AS
SELECT
    c.store_id,
    c.city_clean,
    c.night_date,
    c.store_night_cost,
    COUNT(o.order_id) AS delivered_night_orders,
    CASE
        WHEN COUNT(o.order_id) > 0
        THEN c.store_night_cost / COUNT(o.order_id)
        ELSE NULL
    END AS store_cost_per_order_active_night
FROM night_store_calendar c
LEFT JOIN delivered_launch o
    ON o.store_id = c.store_id
   AND o.order_date = c.night_date
   AND o.order_hour BETWEEN 0 AND 3
GROUP BY c.store_id, c.city_clean, c.night_date, c.store_night_cost;

/* ================================================================
   2. M2 / M3 - UNIT ECONOMICS AND THE 12 BUSINESS QUESTIONS
   ================================================================ */

/* Q1. Delivered orders after cleaning, across all 16 weeks. */
SELECT COUNT(*) AS q1_delivered_orders_all_16_weeks
FROM cleaned_orders
WHERE status = 'DELIVERED';

/* Q2. Net GMV by city since launch.
   Refund rows are attributed to the original delivered order's city. */
WITH refunds_by_order AS (
    SELECT order_id, SUM(gmv) AS refund_gmv
    FROM cleaned_orders
    WHERE status = 'REFUNDED'
    GROUP BY order_id
)
SELECT
    d.city_clean,
    COUNT(*) AS delivered_orders,
    ROUND(SUM(d.gmv) + SUM(COALESCE(r.refund_gmv, 0)), 2) AS net_gmv_inr
FROM delivered_launch d
LEFT JOIN refunds_by_order r ON r.order_id = d.order_id
GROUP BY d.city_clean
ORDER BY net_gmv_inr DESC;

/* Q3. Share of delivered orders that were night orders since launch. */
SELECT
    SUM(CASE WHEN order_hour BETWEEN 0 AND 3 THEN 1 ELSE 0 END) AS night_orders,
    COUNT(*) AS total_delivered_orders,
    ROUND(100.0 * SUM(CASE WHEN order_hour BETWEEN 0 AND 3 THEN 1 ELSE 0 END)
          / NULLIF(COUNT(*), 0), 2) AS night_order_share_percent
FROM delivered_launch;

/* Q4. AOV: night versus day since launch. */
SELECT
    CASE WHEN order_hour BETWEEN 0 AND 3 THEN 'Night' ELSE 'Day' END AS period,
    COUNT(*) AS delivered_orders,
    ROUND(SUM(gmv) / NULLIF(COUNT(*), 0), 2) AS aov_inr
FROM delivered_launch
GROUP BY CASE WHEN order_hour BETWEEN 0 AND 3 THEN 'Night' ELSE 'Day' END;

/* Q5. On-time delivery percentage: delivered_minutes <= promised_minutes. */
SELECT
    CASE WHEN order_hour BETWEEN 0 AND 3 THEN 'Night' ELSE 'Day' END AS period,
    COUNT(*) AS delivered_orders,
    ROUND(100.0 * SUM(CASE WHEN delivered_minutes <= promised_minutes THEN 1 ELSE 0 END)
          / NULLIF(COUNT(*), 0), 2) AS on_time_percent
FROM delivered_launch
WHERE delivered_minutes IS NOT NULL
  AND promised_minutes IS NOT NULL
GROUP BY CASE WHEN order_hour BETWEEN 0 AND 3 THEN 'Night' ELSE 'Day' END;

/* Q6. Contribution margin per order: day vs night.
   Net revenue = 22% * (GMV - discount) + delivery fee.
   Night store fixed cost includes ALL 896 store-nights, including zero-order nights.
   Zero-order night costs are included in the night total, then divided by all
   delivered night orders to produce a business-level average contribution/order. */
WITH order_costs AS (
    SELECT
        d.*,
        COALESCE(rc.rider_cost_per_order, 0) AS rider_cost,
        (@gross_margin_on_goods * (d.gmv - COALESCE(d.discount, 0)) + COALESCE(d.delivery_fee, 0)) AS net_revenue,
        @packaging_cost_per_order AS packaging_cost
    FROM delivered_launch d
    LEFT JOIN cost_rider_by_hour rc ON rc.hour = d.order_hour
),
period_totals AS (
    SELECT
        CASE WHEN order_hour BETWEEN 0 AND 3 THEN 'Night' ELSE 'Day' END AS period,
        COUNT(*) AS order_count,
        SUM(net_revenue) AS total_net_revenue,
        SUM(rider_cost) AS total_rider_cost,
        SUM(packaging_cost) AS total_packaging_cost
    FROM order_costs
    GROUP BY CASE WHEN order_hour BETWEEN 0 AND 3 THEN 'Night' ELSE 'Day' END
),
night_fixed_cost AS (
    SELECT SUM(store_night_cost) AS total_night_store_cost
    FROM night_store_calendar
)
SELECT
    p.period,
    p.order_count,
    ROUND(p.total_net_revenue, 2) AS net_revenue_inr,
    ROUND(p.total_rider_cost, 2) AS rider_cost_inr,
    ROUND(p.total_packaging_cost, 2) AS packaging_cost_inr,
    ROUND(CASE WHEN p.period = 'Night' THEN n.total_night_store_cost ELSE 0 END, 2) AS store_cost_inr,
    ROUND(
        (p.total_net_revenue - p.total_rider_cost - p.total_packaging_cost
         - CASE WHEN p.period = 'Night' THEN n.total_night_store_cost ELSE 0 END)
        / NULLIF(p.order_count, 0), 2
    ) AS contribution_per_order_inr
FROM period_totals p
CROSS JOIN night_fixed_cost n;

/* M2 ADDITION: contribution margin by city and hour band.
   Night store overhead is fully allocated across all night-enabled store-nights
   in each city, including zero-order nights. Day store overhead is not included
   because the supplied cost sheet specifies a night-only store cost. */
WITH city_band_orders AS (
    SELECT
        d.city_clean,
        CASE
            WHEN d.order_hour BETWEEN 0 AND 3 THEN 'Night (00-03)'
            WHEN d.order_hour BETWEEN 4 AND 7 THEN 'Early Morning (04-07)'
            WHEN d.order_hour BETWEEN 8 AND 11 THEN 'Morning (08-11)'
            WHEN d.order_hour BETWEEN 12 AND 15 THEN 'Afternoon (12-15)'
            WHEN d.order_hour BETWEEN 16 AND 19 THEN 'Evening (16-19)'
            ELSE 'Late Evening (20-23)'
        END AS hour_band,
        COUNT(*) AS order_count,
        SUM(@gross_margin_on_goods * (d.gmv - COALESCE(d.discount,0)) + COALESCE(d.delivery_fee,0)) AS net_revenue,
        SUM(COALESCE(rc.rider_cost_per_order,0)) AS rider_cost,
        COUNT(*) * @packaging_cost_per_order AS packaging_cost
    FROM delivered_launch d
    LEFT JOIN cost_rider_by_hour rc ON rc.hour = d.order_hour
    GROUP BY d.city_clean, hour_band
),
city_night_fixed AS (
    SELECT city_clean, SUM(store_night_cost) AS night_store_cost
    FROM night_store_calendar
    GROUP BY city_clean
)
SELECT
    b.city_clean,
    b.hour_band,
    b.order_count,
    ROUND(b.net_revenue,2) AS net_revenue_inr,
    ROUND(b.rider_cost,2) AS rider_cost_inr,
    ROUND(b.packaging_cost,2) AS packaging_cost_inr,
    ROUND(CASE WHEN b.hour_band='Night (00-03)' THEN COALESCE(f.night_store_cost,0) ELSE 0 END,2) AS store_cost_inr,
    ROUND((b.net_revenue - b.rider_cost - b.packaging_cost
        - CASE WHEN b.hour_band='Night (00-03)' THEN COALESCE(f.night_store_cost,0) ELSE 0 END)
        / NULLIF(b.order_count,0),2) AS contribution_per_order_inr
FROM city_band_orders b
LEFT JOIN city_night_fixed f ON f.city_clean=b.city_clean
ORDER BY b.city_clean, FIELD(b.hour_band,'Night (00-03)','Early Morning (04-07)','Morning (08-11)','Afternoon (12-15)','Evening (16-19)','Late Evening (20-23)');

/* Q7. City with the most negative night contribution per night order.
   Fixed store costs for zero-order store-nights remain included in the city cost. */
WITH night_order_costs AS (
    SELECT
        d.city_clean,
        COUNT(*) AS night_orders,
        SUM(@gross_margin_on_goods * (d.gmv - COALESCE(d.discount,0)) + COALESCE(d.delivery_fee,0)) AS net_revenue,
        SUM(COALESCE(rc.rider_cost_per_order,0)) AS rider_cost,
        COUNT(*) * @packaging_cost_per_order AS packaging_cost,
        SUM(COALESCE(sna.store_cost_per_order_active_night,0)) AS allocated_store_cost
    FROM delivered_launch d
    LEFT JOIN cost_rider_by_hour rc ON rc.hour = d.order_hour
    LEFT JOIN store_night_activity sna
        ON sna.store_id = d.store_id AND sna.night_date = d.order_date
    WHERE d.order_hour BETWEEN 0 AND 3
    GROUP BY d.city_clean
),
city_store_cost AS (
    SELECT city_clean, SUM(store_night_cost) AS store_cost
    FROM night_store_calendar
    GROUP BY city_clean
)
SELECT
    n.city_clean,
    n.night_orders,
    ROUND((n.net_revenue - n.rider_cost - n.packaging_cost - COALESCE(s.store_cost,0))
          / NULLIF(n.night_orders,0), 2) AS night_contribution_per_order_inr
FROM night_order_costs n
LEFT JOIN city_store_cost s ON s.city_clean = n.city_clean
ORDER BY night_contribution_per_order_inr ASC;

/* Q8. Night repeat rate: customers with 2+ night orders / customers with 1+ night order. */
WITH customer_night_orders AS (
    SELECT customer_id, COUNT(*) AS night_order_count
    FROM delivered_launch
    WHERE order_hour BETWEEN 0 AND 3
    GROUP BY customer_id
)
SELECT
    COUNT(*) AS customers_with_1plus_night_order,
    SUM(CASE WHEN night_order_count >= 2 THEN 1 ELSE 0 END) AS customers_with_2plus_night_orders,
    ROUND(100.0 * SUM(CASE WHEN night_order_count >= 2 THEN 1 ELSE 0 END)
          / NULLIF(COUNT(*),0), 2) AS night_repeat_rate_percent
FROM customer_night_orders;

/* Q9. Refund GMV rate: refunded GMV / delivered GMV, attributed to original order time. */
WITH refunds_by_order AS (
    SELECT order_id, SUM(ABS(gmv)) AS refunded_gmv
    FROM cleaned_orders
    WHERE status = 'REFUNDED'
    GROUP BY order_id
)
SELECT
    CASE WHEN d.order_hour BETWEEN 0 AND 3 THEN 'Night' ELSE 'Day' END AS period,
    ROUND(SUM(COALESCE(r.refunded_gmv,0)),2) AS refunded_gmv_inr,
    ROUND(SUM(d.gmv),2) AS delivered_gmv_inr,
    ROUND(100.0 * SUM(COALESCE(r.refunded_gmv,0)) / NULLIF(SUM(d.gmv),0),2) AS refund_gmv_rate_percent
FROM delivered_launch d
LEFT JOIN refunds_by_order r ON r.order_id = d.order_id
GROUP BY CASE WHEN d.order_hour BETWEEN 0 AND 3 THEN 'Night' ELSE 'Day' END;

/* Q10. Duplicate and test-row audit counts.
   The first count is duplicate order IDs in raw data (extra copies).
   Exact duplicate rows count identical raw rows across all imported columns. */
SELECT
    (SELECT COUNT(*) FROM (
        SELECT order_id FROM orders GROUP BY order_id HAVING COUNT(*) > 1
    ) x) AS raw_duplicate_order_id_groups,
    (SELECT SUM(duplicate_count - 1) FROM (
        SELECT order_id, COUNT(*) AS duplicate_count
        FROM orders GROUP BY order_id HAVING COUNT(*) > 1
    ) y) AS extra_rows_from_duplicate_order_ids,
    (SELECT SUM(exact_count - 1) FROM (
        SELECT COUNT(*) AS exact_count
        FROM orders
        GROUP BY order_id, customer_id, store_id, rider_id, city, created_at,
                 source_system, status, gmv, discount, delivery_fee, promo_code,
                 promised_minutes, delivered_minutes, is_test
        HAVING COUNT(*) > 1
    ) z) AS exact_duplicate_extra_rows,
    (SELECT COUNT(*) FROM orders
      WHERE LOWER(TRIM(CAST(is_test AS CHAR))) IN ('1','true','t','yes','y')) AS raw_test_orders,
    (SELECT COUNT(*) FROM cleaned_orders) AS cleaned_rows_after_dedupe_and_test_filter;

/* Q11. Raw rows with UTC Z-suffix timestamps. */
SELECT
    COUNT(*) AS raw_order_rows,
    SUM(CASE WHEN RIGHT(TRIM(created_at),1) = 'Z' THEN 1 ELSE 0 END) AS utc_z_suffix_rows,
    ROUND(100.0 * SUM(CASE WHEN RIGHT(TRIM(created_at),1) = 'Z' THEN 1 ELSE 0 END)
          / NULLIF(COUNT(*),0), 2) AS utc_z_suffix_percent
FROM orders;

/* Q12. Night orders per assigned user, treatment vs control (ITT denominator). */
WITH assigned AS (
    SELECT experiment_group, COUNT(DISTINCT customer_id) AS assigned_users
    FROM experiment_assignment
    GROUP BY experiment_group
),
night_orders_by_group AS (
    SELECT a.experiment_group, COUNT(*) AS night_orders
    FROM delivered_launch d
    INNER JOIN experiment_assignment a ON a.customer_id = d.customer_id
    WHERE d.order_hour BETWEEN 0 AND 3
    GROUP BY a.experiment_group
)
SELECT
    a.experiment_group,
    a.assigned_users,
    COALESCE(n.night_orders,0) AS night_orders,
    ROUND(COALESCE(n.night_orders,0) / a.assigned_users, 4) AS night_orders_per_assigned_user
FROM assigned a
LEFT JOIN night_orders_by_group n ON n.experiment_group = a.experiment_group;

/* ================================================================
   3. M4 - EXPERIMENT RANDOMISATION CHECKS
   ================================================================ */

/* Assignment counts, duplicates, and missing assignment fields. */
SELECT
    experiment_group,
    COUNT(*) AS assignment_rows,
    COUNT(DISTINCT customer_id) AS unique_assigned_users,
    SUM(customer_id IS NULL) AS missing_customer_ids,
    SUM(experiment_group IS NULL) AS missing_groups
FROM experiment_assignment
GROUP BY experiment_group;

SELECT customer_id, COUNT(*) AS assignment_count
FROM experiment_assignment
GROUP BY customer_id
HAVING COUNT(*) > 1;

/* City balance by experiment group. */
SELECT
    a.experiment_group,
    CASE
        WHEN LOWER(TRIM(c.city)) IN ('bombay','mumbai') THEN 'Mumbai'
        WHEN LOWER(TRIM(c.city)) IN ('bangalore','bengaluru','blr') THEN 'Bengaluru'
        WHEN LOWER(TRIM(c.city)) IN ('gurgaon','gurugram') THEN 'Gurugram'
        WHEN LOWER(TRIM(c.city)) IN ('hyderabad','hyd') THEN 'Hyderabad'
        ELSE TRIM(c.city)
    END AS city_clean,
    COUNT(*) AS assigned_users,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY a.experiment_group),2) AS group_city_percent
FROM experiment_assignment a
LEFT JOIN customers c ON c.customer_id = a.customer_id
GROUP BY a.experiment_group, city_clean
ORDER BY a.experiment_group, city_clean;

/* Account-age balance (experiment starts 2026-09-28). */
SELECT
    a.experiment_group,
    COUNT(*) AS assigned_users,
    ROUND(AVG(DATEDIFF('2026-09-28', DATE(c.signup_date))),2) AS mean_account_age_days,
    ROUND(MIN(DATEDIFF('2026-09-28', DATE(c.signup_date))),2) AS min_account_age_days,
    ROUND(MAX(DATEDIFF('2026-09-28', DATE(c.signup_date))),2) AS max_account_age_days
FROM experiment_assignment a
LEFT JOIN customers c ON c.customer_id = a.customer_id
GROUP BY a.experiment_group;

/* ================================================================
   4. M4 - EXPERIMENT OUTCOME DATA AND GROUP METRICS
   ================================================================ */

/* Customer-level panel includes assigned customers with zero night orders. */
DROP TEMPORARY TABLE IF EXISTS experiment_customer_metrics;
CREATE TEMPORARY TABLE experiment_customer_metrics AS
WITH assigned AS (
    SELECT customer_id, experiment_group
    FROM experiment_assignment
),
customer_orders AS (
    SELECT
        d.customer_id,
        COUNT(*) AS night_orders,
        SUM(d.gmv) AS total_gmv,
        SUM(@gross_margin_on_goods * (d.gmv - COALESCE(d.discount,0)) + COALESCE(d.delivery_fee,0)) AS net_revenue,
        SUM(COALESCE(rc.rider_cost_per_order,0)) AS rider_cost,
        COUNT(*) * @packaging_cost_per_order AS packaging_cost,
        SUM(COALESCE(sna.store_cost_per_order_active_night,0)) AS allocated_store_cost
    FROM delivered_launch d
    LEFT JOIN cost_rider_by_hour rc ON rc.hour = d.order_hour
    LEFT JOIN store_night_activity sna
        ON sna.store_id = d.store_id AND sna.night_date = d.order_date
    WHERE d.order_hour BETWEEN 0 AND 3
    GROUP BY d.customer_id
)
SELECT
    a.customer_id,
    a.experiment_group,
    COALESCE(o.night_orders,0) AS night_orders,
    COALESCE(o.total_gmv,0) AS total_gmv,
    COALESCE(o.net_revenue,0) AS net_revenue,
    COALESCE(o.rider_cost,0) AS rider_cost,
    COALESCE(o.packaging_cost,0) AS packaging_cost,
    COALESCE(o.allocated_store_cost,0) AS allocated_store_cost
FROM assigned a
LEFT JOIN customer_orders o ON o.customer_id = a.customer_id;

/* Conversion and frequency: all assigned users stay in the denominator. */
SELECT
    experiment_group,
    COUNT(*) AS assigned_users,
    SUM(night_orders > 0) AS converting_users,
    ROUND(100.0 * SUM(night_orders > 0) / COUNT(*),2) AS conversion_percent,
    SUM(night_orders) AS total_night_orders,
    ROUND(AVG(night_orders),4) AS night_orders_per_assigned_user,
    ROUND(AVG(night_orders * 1.0),4) AS customer_mean_frequency,
    ROUND(STDDEV_SAMP(night_orders),4) AS customer_frequency_sd
FROM experiment_customer_metrics
GROUP BY experiment_group;

/* AOV among delivered night orders (order-weighted). */
SELECT
    a.experiment_group,
    COUNT(*) AS night_orders,
    ROUND(SUM(d.gmv) / NULLIF(COUNT(*),0),2) AS aov_inr
FROM delivered_launch d
INNER JOIN experiment_assignment a ON a.customer_id = d.customer_id
WHERE d.order_hour BETWEEN 0 AND 3
GROUP BY a.experiment_group;

/* Experiment contribution after allocating fixed store cost across orders on
   active store-nights, matching the experiment notebook's order-level method.
   Zero-order store-night costs remain included in the fully loaded M2 Q6 result,
   but cannot be assigned to an experiment customer/order in this allocation. */
SELECT
    experiment_group,
    SUM(night_orders) AS night_orders,
    ROUND(SUM(net_revenue),2) AS net_revenue_inr,
    ROUND(SUM(rider_cost),2) AS rider_cost_inr,
    ROUND(SUM(packaging_cost),2) AS packaging_cost_inr,
    ROUND(SUM(allocated_store_cost),2) AS allocated_store_cost_inr,
    ROUND(SUM(net_revenue - rider_cost - packaging_cost - allocated_store_cost),2) AS contribution_inr,
    ROUND(SUM(net_revenue - rider_cost - packaging_cost - allocated_store_cost) / NULLIF(SUM(night_orders),0),2) AS contribution_per_order_inr,
    ROUND(SUM(net_revenue - rider_cost - packaging_cost - allocated_store_cost) / COUNT(*),2) AS contribution_per_assigned_user_inr
FROM experiment_customer_metrics
GROUP BY experiment_group;

/* Weekly night-order frequency per assigned user and treatment lift. */
WITH weekly_group_orders AS (
    SELECT
        YEARWEEK(d.order_date, 3) AS iso_year_week,
        a.experiment_group,
        COUNT(*) AS night_orders
    FROM delivered_launch d
    INNER JOIN experiment_assignment a ON a.customer_id = d.customer_id
    WHERE d.order_hour BETWEEN 0 AND 3
    GROUP BY YEARWEEK(d.order_date, 3), a.experiment_group
),
assigned_counts AS (
    SELECT experiment_group, COUNT(DISTINCT customer_id) AS assigned_users
    FROM experiment_assignment
    GROUP BY experiment_group
),
weekly_rates AS (
    SELECT
        w.iso_year_week,
        w.experiment_group,
        w.night_orders,
        a.assigned_users,
        w.night_orders / a.assigned_users AS orders_per_assigned_user
    FROM weekly_group_orders w
    INNER JOIN assigned_counts a ON a.experiment_group = w.experiment_group
)
SELECT
    t.iso_year_week,
    ROUND(c.orders_per_assigned_user,4) AS control_orders_per_user,
    ROUND(t.orders_per_assigned_user,4) AS treatment_orders_per_user,
    ROUND(100.0 * (t.orders_per_assigned_user - c.orders_per_assigned_user)
          / NULLIF(c.orders_per_assigned_user,0),2) AS treatment_frequency_lift_percent
FROM weekly_rates t
INNER JOIN weekly_rates c
    ON c.iso_year_week = t.iso_year_week
   AND c.experiment_group = 'control'
WHERE t.experiment_group = 'free_delivery'
ORDER BY t.iso_year_week;

/* Customer-week panel for the OLS trend model.
   Export this result and run the cluster-robust regression in Python/statsmodels.
   Suggested specification: night_orders ~ free_delivery + C(week) + free_delivery:week_index.
   Statistical p-values and confidence intervals are produced in the notebook. */
WITH RECURSIVE experiment_weeks AS (
    SELECT DATE('2026-09-28') AS week_start
    UNION ALL
    SELECT DATE_ADD(week_start, INTERVAL 7 DAY)
    FROM experiment_weeks
    WHERE week_start < DATE('2026-11-16')
),
customer_week_grid AS (
    SELECT
        a.customer_id,
        a.experiment_group,
        w.week_start,
        FLOOR(DATEDIFF(w.week_start, DATE('2026-09-28')) / 7) AS week_index
    FROM experiment_assignment a
    CROSS JOIN experiment_weeks w
),
weekly_customer_orders AS (
    SELECT
        d.customer_id,
        DATE_SUB(d.order_date, INTERVAL WEEKDAY(d.order_date) DAY) AS week_start,
        COUNT(*) AS night_orders
    FROM delivered_launch d
    WHERE d.order_hour BETWEEN 0 AND 3
    GROUP BY d.customer_id, DATE_SUB(d.order_date, INTERVAL WEEKDAY(d.order_date) DAY)
)
SELECT
    g.customer_id,
    g.experiment_group,
    CASE WHEN g.experiment_group = 'free_delivery' THEN 1 ELSE 0 END AS free_delivery,
    g.week_start,
    g.week_index,
    COALESCE(o.night_orders,0) AS night_orders
FROM customer_week_grid g
LEFT JOIN weekly_customer_orders o
    ON o.customer_id = g.customer_id
   AND o.week_start = g.week_start
ORDER BY g.customer_id, g.week_start;

/* ================================================================
   5. STATISTICAL TESTING NOTES
   ================================================================
   The SQL above returns the complete group-level and customer-level inputs.
   The project's two-proportion test, Welch t-test, customer bootstrap CIs,
   and customer-clustered OLS inference are calculated in
   notebooks/03_business_analysis.ipynb using statsmodels/scipy.

   Do not interpret raw SQL group differences as statistically significant
   without those inferential tests. The experiment notebook reports:
     - Conversion difference: +0.353 percentage points; p = 0.3773
       (not statistically significant).
     - Night-order frequency: +14.85%; p < 0.0001
       (statistically significant).
     - AOV difference: +₹0.99; bootstrap 95% CI [-₹3.94, +₹6.13]
       (not statistically significant).
     - Contribution per assigned user: treatment-control = -₹19.17;
       bootstrap 95% CI [-₹20.45, -₹17.87] (negative for treatment).
     - Treatment frequency gap declined over experiment weeks; the
       customer-week model's interaction coefficient was -0.00337,
       p < 0.0001. This is consistent with a fading lift, not proof of cause.

   Cost assumptions above match dataset/cost_sheet.json; rider costs are joined
   from cost_rider_by_hour by order hour. Check that every hour 0-23 has exactly
   one rider-cost row and that no order hour has a missing rider-cost match.

   Cost allocation note:
   Q6 fully includes all 896 fixed store-nights, including nights with no
   orders. The experiment customer-level contribution query above reports
   variable contribution before fixed store-night overhead. The notebook's
   experiment-specific fixed-cost allocation should be described separately;
   do not present variable contribution as fully loaded contribution.
*/
