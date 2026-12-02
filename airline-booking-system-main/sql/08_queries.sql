\echo 'Q1. Top 10 routes by confirmed revenue with average load factor'
SELECT v.origin_code || ' -> ' || v.destination_code      AS route,
       v.origin_city || ' -> ' || v.destination_city      AS cities,
       COUNT(*)                                           AS flights,
       SUM(r.confirmed)                                   AS confirmed,
       SUM(r.revenue)                                     AS revenue,
       ROUND(AVG(v.load_factor_pct), 1)                   AS avg_load_pct
FROM v_flight_overview v
CROSS JOIN LATERAL (
    SELECT COUNT(*)                     AS confirmed,
           COALESCE(SUM(b.price_paid), 0) AS revenue
    FROM bookings b
    WHERE b.flight_id = v.flight_id
      AND b.status = 'CONFIRMED'
) r
GROUP BY v.origin_code, v.destination_code, v.origin_city, v.destination_city
ORDER BY revenue DESC
LIMIT 10;

\echo 'Q2. Cancellation rate by departure country (countries with at least 4 bookings)'
SELECT o.country,
       COUNT(*)                                            AS bookings,
       COUNT(*) FILTER (WHERE b.status = 'CANCELLED')      AS cancelled,
       ROUND(100.0 * COUNT(*) FILTER (WHERE b.status = 'CANCELLED') / COUNT(*), 1) AS cancel_rate_pct
FROM bookings b
JOIN flights f  ON f.flight_id = b.flight_id
JOIN airports o ON o.airport_code = f.origin_code
GROUP BY o.country
HAVING COUNT(*) >= 4
ORDER BY cancel_rate_pct DESC, bookings DESC;

\echo 'Q3. Aircraft ranked by confirmed revenue per offered seat'
WITH plane_stats AS (
    SELECT a.plane_id,
           a.model,
           a.total_seats,
           COUNT(DISTINCT f.flight_id) AS flights,
           COALESCE(SUM(b.price_paid) FILTER (WHERE b.status = 'CONFIRMED'), 0) AS revenue
    FROM airplanes a
    JOIN flights f       ON f.plane_id = a.plane_id
    LEFT JOIN bookings b ON b.flight_id = f.flight_id
    GROUP BY a.plane_id, a.model, a.total_seats
)
SELECT model,
       total_seats,
       flights,
       revenue,
       ROUND(revenue / (total_seats * flights), 2)                       AS revenue_per_seat,
       RANK() OVER (ORDER BY revenue / (total_seats * flights) DESC)     AS rnk
FROM plane_stats
ORDER BY rnk
LIMIT 10;

\echo 'Q4. Busiest airports by scheduled departures and arrivals'
SELECT ap.airport_code,
       ap.city,
       ap.country,
       COUNT(*) FILTER (WHERE m.direction = 'DEP') AS departures,
       COUNT(*) FILTER (WHERE m.direction = 'ARR') AS arrivals,
       COUNT(*)                                    AS movements
FROM (
    SELECT origin_code AS airport_code, 'DEP' AS direction FROM flights
    UNION ALL
    SELECT destination_code, 'ARR' FROM flights
) m
JOIN airports ap ON ap.airport_code = m.airport_code
GROUP BY ap.airport_code, ap.city, ap.country
ORDER BY movements DESC, ap.airport_code
LIMIT 8;

\echo 'Q5. Pending bookings with their latest status change'
SELECT b.booking_id,
       p.full_name,
       f.origin_code || ' -> ' || f.destination_code AS route,
       b.booking_date,
       CURRENT_DATE - b.booking_date                  AS days_pending,
       l.changed_at                                   AS last_change
FROM bookings b
JOIN passengers p ON p.passenger_id = b.passenger_id
JOIN flights f    ON f.flight_id = b.flight_id
CROSS JOIN LATERAL (
    SELECT bl.changed_at
    FROM booking_logs bl
    WHERE bl.booking_id = b.booking_id
    ORDER BY bl.changed_at DESC
    LIMIT 1
) l
WHERE b.status = 'PENDING'
ORDER BY days_pending DESC, b.booking_id
LIMIT 10;
