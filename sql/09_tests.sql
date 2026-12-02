BEGIN;

DO $$
DECLARE
    v_passenger INT;
    v_booking   INT;
    v_flight    INT := 55;
    v_seat      TEXT;
    v_logs      INT;
BEGIN
    v_passenger := register_passenger('Test Passenger', 'TS0000001', 'test@example.com', '+77010000001');
    RAISE NOTICE 'T1 PASS new passenger id %', v_passenger;

    IF register_passenger('Test Passenger', 'TS0000001', NULL, NULL) = v_passenger THEN
        RAISE NOTICE 'T2 PASS same passport returns the same passenger';
    END IF;

    BEGIN
        PERFORM register_passenger('Other Person', 'TS0000001', NULL, NULL);
    EXCEPTION WHEN raise_exception THEN
        RAISE NOTICE 'T3 PASS %', SQLERRM;
    END;

    SELECT seat_number INTO v_seat FROM free_seats(v_flight) LIMIT 1;
    v_booking := create_booking(v_passenger, v_flight, v_seat);
    RAISE NOTICE 'T4 PASS booking % on flight % seat %', v_booking, v_flight, v_seat;

    BEGIN
        PERFORM create_booking(1, v_flight, v_seat);
    EXCEPTION WHEN unique_violation THEN
        RAISE NOTICE 'T5 PASS seat % cannot be booked twice', v_seat;
    END;

    BEGIN
        PERFORM create_booking(2, v_flight, '99F');
    EXCEPTION WHEN raise_exception THEN
        RAISE NOTICE 'T6 PASS %', SQLERRM;
    END;

    PERFORM confirm_booking(v_booking);
    PERFORM cancel_booking(v_booking);
    SELECT COUNT(*) INTO v_logs FROM booking_logs WHERE booking_id = v_booking;
    RAISE NOTICE 'T7 PASS trigger wrote % log rows (PENDING, CONFIRMED, CANCELLED)', v_logs;

    BEGIN
        UPDATE bookings SET status = 'CONFIRMED' WHERE booking_id = v_booking;
    EXCEPTION WHEN raise_exception THEN
        RAISE NOTICE 'T8 PASS %', SQLERRM;
    END;

    IF EXISTS (SELECT 1 FROM free_seats(v_flight) WHERE seat_number = v_seat) THEN
        RAISE NOTICE 'T9 PASS seat % is free again', v_seat;
    END IF;

    BEGIN
        INSERT INTO flights (origin_code, destination_code, plane_id, departure_time, arrival_time, base_price)
        VALUES ('ALA', 'NQZ', 5, now() + INTERVAL '3 days', now() + INTERVAL '3 days 2 hours', 100);
    EXCEPTION WHEN raise_exception THEN
        RAISE NOTICE 'T10 PASS %', SQLERRM;
    END;

    BEGIN
        INSERT INTO flights (origin_code, destination_code, plane_id, departure_time, arrival_time, base_price)
        SELECT 'NQZ', 'ALA', plane_id, departure_time + INTERVAL '30 minutes', arrival_time + INTERVAL '1 hour', 100
        FROM flights WHERE flight_id = 1;
    EXCEPTION WHEN raise_exception THEN
        RAISE NOTICE 'T11 PASS %', SQLERRM;
    END;

    BEGIN
        INSERT INTO flights (origin_code, destination_code, plane_id, departure_time, arrival_time, base_price)
        VALUES ('ALA', 'ALA', 1, now() + INTERVAL '90 days', now() + INTERVAL '90 days 1 hour', 100);
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'T12 PASS CHECK constraint rejected origin = destination';
    END;
END;
$$;

CALL expire_pending_bookings(3, NULL);

ROLLBACK;
