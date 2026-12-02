BEGIN;

ALTER TABLE flights DISABLE TRIGGER trg_flights_aircraft_check;

CREATE TEMP TABLE airport_list AS
SELECT airport_code, row_number() OVER (ORDER BY airport_code) - 1 AS idx
FROM airports;

INSERT INTO flights (origin_code, destination_code, plane_id, departure_time, arrival_time, base_price)
SELECT o.airport_code,
       d.airport_code,
       1 + (g % 30),
       date_trunc('hour', now()) + (g % 365) * INTERVAL '1 day' + (g % 24) * INTERVAL '1 hour',
       date_trunc('hour', now()) + (g % 365) * INTERVAL '1 day' + (g % 24) * INTERVAL '1 hour' + INTERVAL '3 hours',
       50 + (g % 700)
FROM generate_series(1, 200000) AS g
JOIN airport_list o ON o.idx = g % (SELECT COUNT(*) FROM airport_list)
JOIN airport_list d ON d.idx = (g / 51 + g * 7 + 3) % (SELECT COUNT(*) FROM airport_list)
WHERE o.airport_code <> d.airport_code;

SELECT COUNT(*) AS flights_in_table FROM flights;

DROP INDEX idx_flights_route_departure;
ANALYZE flights;

\echo '--- Without index ---'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT flight_id, departure_time, base_price
FROM flights
WHERE origin_code = 'ALA'
  AND destination_code = 'DXB'
  AND departure_time >= now()
ORDER BY departure_time;

CREATE INDEX idx_flights_route_departure
    ON flights (origin_code, destination_code, departure_time);
ANALYZE flights;

\echo '--- With index ---'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT flight_id, departure_time, base_price
FROM flights
WHERE origin_code = 'ALA'
  AND destination_code = 'DXB'
  AND departure_time >= now()
ORDER BY departure_time;

ROLLBACK;
