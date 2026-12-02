import pytest

from web.app import app
from web.db import query

PASSPORT = "QA0000001"


@pytest.fixture()
def client():
    yield app.test_client()
    query("DELETE FROM bookings WHERE passenger_id IN (SELECT passenger_id FROM passengers WHERE passport_num = %s) RETURNING 1", (PASSPORT,))
    query("DELETE FROM passengers WHERE passport_num = %s RETURNING 1", (PASSPORT,))


def free_seat(flight_id):
    return query("SELECT seat_number FROM free_seats(%s) LIMIT 1", (flight_id,))[0]["seat_number"]


def test_health(client):
    assert client.get("/api/health").get_json() == {"status": "ok"}


def test_search(client):
    page = client.get("/?origin=ala&destination=dxb").get_data(as_text=True)
    assert "Flights ALA → DXB" in page


def test_search_validation(client):
    assert client.get("/api/flights?origin=A1&destination=DXB").status_code == 400


def test_booking_flow(client):
    seat = free_seat(55)
    form = {"full_name": "Quality Tester", "passport_num": PASSPORT, "email": "", "phone": "", "seat_number": seat}
    response = client.post("/flights/55", data=form)
    assert response.status_code == 302
    booking_id = int(response.headers["Location"].split("/")[-1])

    assert seat in client.get(f"/bookings/{booking_id}").get_data(as_text=True)

    client.post(f"/bookings/{booking_id}/confirm")
    client.post(f"/bookings/{booking_id}/cancel")
    logs = query("SELECT new_status FROM booking_logs WHERE booking_id = %s ORDER BY log_id", (booking_id,))
    assert [row["new_status"] for row in logs] == ["PENDING", "CONFIRMED", "CANCELLED"]


def test_double_booking(client):
    taken = query("SELECT seat_number FROM bookings WHERE flight_id = 55 AND status <> 'CANCELLED' LIMIT 1")[0]
    response = client.post("/api/bookings", json={
        "flight_id": 55, "full_name": "Quality Tester", "passport_num": PASSPORT, "seat_number": taken["seat_number"],
    })
    assert response.status_code == 409


def test_foreign_booking_forbidden(client):
    assert client.get("/bookings/1").status_code == 403


def test_admin_requires_login(client):
    assert client.get("/admin").headers["Location"].endswith("/admin/login")
