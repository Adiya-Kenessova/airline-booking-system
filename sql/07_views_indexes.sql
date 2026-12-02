CREATE OR REPLACE VIEW v_flight_overview AS
SELECT f.flight_id,
       f.origin_code,
       o.city                AS origin_city,
       f.destination_code,
       d.city                AS destination_city,
       f.departure_time,
       f.arrival_time,
       a.model,
       a.total_seats,
       f.base_price,
       COUNT(b.booking_id) FILTER (WHERE b.status <> 'CANCELLED') AS seats_taken,
       a.total_seats - COUNT(b.booking_id) FILTER (WHERE b.status <> 'CANCELLED') AS seats_free,
       ROUND(100.0 * COUNT(b.booking_id) FILTER (WHERE b.status <> 'CANCELLED') / a.total_seats, 1) AS load_factor_pct
FROM flights f
JOIN airports o  ON o.airport_code = f.origin_code
JOIN airports d  ON d.airport_code = f.destination_code
JOIN airplanes a ON a.plane_id = f.plane_id
LEFT JOIN bookings b ON b.flight_id = f.flight_id
GROUP BY f.flight_id, o.city, d.city, a.model, a.total_seats;

CREATE OR REPLACE VIEW v_route_revenue AS
SELECT f.origin_code || ' - ' || f.destination_code AS route,
       COUNT(DISTINCT f.flight_id)                    AS flights,
       COUNT(b.booking_id) FILTER (WHERE b.status = 'CONFIRMED') AS confirmed_bookings,
       COALESCE(SUM(b.price_paid) FILTER (WHERE b.status = 'CONFIRMED'), 0) AS revenue
FROM flights f
LEFT JOIN bookings b ON b.flight_id = f.flight_id
GROUP BY f.origin_code, f.destination_code;

CREATE OR REPLACE VIEW v_passenger_bookings AS
SELECT b.booking_id,
       b.passenger_id,
       p.full_name,
       p.passport_num,
       b.flight_id,
       f.origin_code,
       f.destination_code,
       f.departure_time,
       f.arrival_time,
       b.seat_number,
       b.price_paid,
       b.status,
       b.booking_date
FROM bookings b
JOIN passengers p ON p.passenger_id = b.passenger_id
JOIN flights f    ON f.flight_id = b.flight_id;

CREATE INDEX IF NOT EXISTS idx_flights_route_departure
    ON flights (origin_code, destination_code, departure_time);

CREATE INDEX IF NOT EXISTS idx_bookings_passenger
    ON bookings (passenger_id);

CREATE INDEX IF NOT EXISTS idx_booking_logs_booking
    ON booking_logs (booking_id, changed_at);

ANALYZE;
