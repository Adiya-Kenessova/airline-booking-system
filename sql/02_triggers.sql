CREATE OR REPLACE FUNCTION check_flight_aircraft()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF (SELECT status FROM airplanes WHERE plane_id = NEW.plane_id) <> 'active' THEN
        RAISE EXCEPTION 'Aircraft % is not active', NEW.plane_id;
    END IF;

    IF EXISTS (
        SELECT 1 FROM flights
        WHERE plane_id = NEW.plane_id
          AND flight_id <> NEW.flight_id
          AND (departure_time, arrival_time) OVERLAPS (NEW.departure_time, NEW.arrival_time)
    ) THEN
        RAISE EXCEPTION 'Aircraft % already flies at this time', NEW.plane_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER trg_flights_aircraft_check
BEFORE INSERT OR UPDATE ON flights
FOR EACH ROW
EXECUTE FUNCTION check_flight_aircraft();

CREATE OR REPLACE FUNCTION check_booking_rules()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_departure TIMESTAMP;
    v_price     NUMERIC;
    v_seats     INT;
    v_position  INT;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF OLD.status = 'CANCELLED' AND NEW.status <> 'CANCELLED' THEN
            RAISE EXCEPTION 'Cancelled booking % cannot be reactivated', OLD.booking_id;
        END IF;
        RETURN NEW;
    END IF;

    SELECT f.departure_time, f.base_price, a.total_seats
    INTO v_departure, v_price, v_seats
    FROM flights f
    JOIN airplanes a ON a.plane_id = f.plane_id
    WHERE f.flight_id = NEW.flight_id;

    IF v_departure <= now() THEN
        RAISE EXCEPTION 'Flight % has already departed', NEW.flight_id;
    END IF;

    v_position := (left(NEW.seat_number, -1)::INT - 1) * 6
                  + position(right(NEW.seat_number, 1) IN 'ABCDEF');

    IF v_position > v_seats THEN
        RAISE EXCEPTION 'Seat % does not exist on this aircraft', NEW.seat_number;
    END IF;

    NEW.price_paid := COALESCE(NEW.price_paid, v_price);
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER trg_bookings_rules
BEFORE INSERT OR UPDATE ON bookings
FOR EACH ROW
EXECUTE FUNCTION check_booking_rules();

CREATE OR REPLACE FUNCTION log_booking_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' OR NEW.status <> OLD.status THEN
        INSERT INTO booking_logs (booking_id, old_status, new_status)
        VALUES (NEW.booking_id, CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END, NEW.status);
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER trg_booking_status_log
AFTER INSERT OR UPDATE OF status ON bookings
FOR EACH ROW
EXECUTE FUNCTION log_booking_status();
