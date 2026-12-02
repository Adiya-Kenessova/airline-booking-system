import logging
import os
import re

from dotenv import load_dotenv
from flask import Flask, abort, flash, jsonify, redirect, render_template, request, session, url_for
from flask.json.provider import DefaultJSONProvider
from werkzeug.security import check_password_hash

from .db import BookingError, DatabaseDown, query, query_one

load_dotenv()
logging.basicConfig(level=logging.INFO)


class JSONProvider(DefaultJSONProvider):
    @staticmethod
    def default(value):
        if hasattr(value, "isoformat"):
            return value.isoformat()
        return DefaultJSONProvider.default(value)


app = Flask(__name__)
app.json = JSONProvider(app)
app.secret_key = os.environ["SECRET_KEY"]
app.config["SESSION_COOKIE_SAMESITE"] = "Lax"

RULES = {
    "full_name": (r"[^\W\d_]+([ '\-][^\W\d_]+)*", "Full name may contain only letters, spaces and hyphens."),
    "passport_num": (r"[A-Z0-9]{6,20}", "Passport number must be 6-20 latin letters or digits."),
    "email": (r"([\w.%+-]+@[\w.-]+\.[A-Za-z]{2,})?", "Email address is not valid."),
    "phone": (r"(\+[0-9]{7,15})?", "Phone must start with + and contain 7-15 digits."),
    "seat_number": (r"[1-9][0-9]{0,2}[A-F]", "Please choose a seat."),
}


def clean(data):
    values, errors = {}, []
    for field, (pattern, message) in RULES.items():
        value = str(data.get(field) or "").strip()
        if field in ("passport_num", "seat_number"):
            value = value.upper().replace(" ", "")
        if not re.fullmatch(pattern, value):
            errors.append(message)
        values[field] = value or None
    return values, errors


def is_airport(code):
    return re.fullmatch(r"[A-Z]{3}", code) is not None


def book(values, flight_id):
    return query_one(
        """
        WITH p AS (SELECT register_passenger(%s, %s, %s, %s) AS id)
        SELECT p.id AS passenger_id, create_booking(p.id, %s, %s) AS booking_id
        FROM p
        """,
        (values["full_name"], values["passport_num"], values["email"], values["phone"],
         flight_id, values["seat_number"]),
    )


def own_booking(booking_id):
    booking = query_one("SELECT * FROM v_passenger_bookings WHERE booking_id = %s", (booking_id,))
    if booking is None:
        abort(404)
    if not session.get("is_admin") and booking["passenger_id"] != session.get("passenger_id"):
        abort(403)
    return booking


@app.template_filter("dt")
def format_dt(value):
    return value.strftime("%d %b %Y, %H:%M")


@app.template_filter("money")
def format_money(value):
    return f"${value:,.2f}"


@app.errorhandler(DatabaseDown)
def database_down(e):
    if request.path.startswith("/api/"):
        return jsonify(error="Database is temporarily unavailable"), 503
    return render_template("error.html", message="The database is temporarily unavailable. Please try again later."), 503


@app.errorhandler(BookingError)
def booking_error(e):
    if request.path.startswith("/api/"):
        return jsonify(error=str(e)), 409
    return render_template("error.html", message=str(e)), 409


@app.errorhandler(403)
@app.errorhandler(404)
def not_allowed(e):
    if request.path.startswith("/api/"):
        return jsonify(error=e.name), e.code
    return render_template("error.html", message=e.name), e.code


@app.get("/")
def index():
    origin = request.args.get("origin", "").strip().upper()
    destination = request.args.get("destination", "").strip().upper()
    flights, error = None, None
    if origin or destination:
        if is_airport(origin) and is_airport(destination):
            flights = query("SELECT * FROM find_flights(%s, %s)", (origin, destination))
        else:
            error = "Airport codes must contain exactly 3 letters."
    upcoming = query("SELECT * FROM v_flight_overview WHERE departure_time > now() ORDER BY departure_time LIMIT 8")
    return render_template("index.html", flights=flights, upcoming=upcoming, error=error,
                           origin=origin, destination=destination)


@app.route("/flights/<int:flight_id>", methods=["GET", "POST"])
def flight(flight_id):
    info = query_one("SELECT * FROM v_flight_overview WHERE flight_id = %s", (flight_id,))
    if info is None:
        abort(404)
    errors = []
    if request.method == "POST":
        values, errors = clean(request.form)
        if not errors:
            try:
                result = book(values, flight_id)
                session["passenger_id"] = result["passenger_id"]
                flash(f"Booking #{result['booking_id']} created. Confirm it to secure the seat.")
                return redirect(url_for("booking", booking_id=result["booking_id"]))
            except BookingError as e:
                errors = [str(e)]
    seats = query("SELECT seat_number FROM free_seats(%s)", (flight_id,))
    return render_template("flight.html", flight=info, seats=seats, errors=errors, form=request.form)


@app.get("/bookings/<int:booking_id>")
def booking(booking_id):
    info = own_booking(booking_id)
    history = query("SELECT * FROM booking_logs WHERE booking_id = %s ORDER BY log_id", (booking_id,))
    return render_template("booking.html", booking=info, history=history)


@app.post("/bookings/<int:booking_id>/<any(confirm, cancel):action>")
def booking_action(booking_id, action):
    own_booking(booking_id)
    try:
        query(f"SELECT {action}_booking(%s)", (booking_id,))
        flash(f"Booking #{booking_id}: {action} done.")
    except BookingError as e:
        flash(str(e))
    return redirect(url_for("booking", booking_id=booking_id))


@app.route("/manage", methods=["GET", "POST"])
def manage():
    error = None
    if request.method == "POST":
        row = query_one(
            "SELECT passenger_id FROM v_passenger_bookings WHERE booking_id::text = %s AND passport_num = %s",
            (request.form["booking_id"].strip(), request.form["passport_num"].strip().upper()),
        )
        if row:
            session["passenger_id"] = row["passenger_id"]
            return redirect(url_for("my_bookings"))
        error = "No booking matches this number and passport."
    return render_template("manage.html", error=error)


@app.get("/my-bookings")
def my_bookings():
    if "passenger_id" not in session:
        return redirect(url_for("manage"))
    rows = query("SELECT * FROM v_passenger_bookings WHERE passenger_id = %s ORDER BY departure_time",
                 (session["passenger_id"],))
    return render_template("my_bookings.html", bookings=rows)


@app.post("/logout")
def logout():
    session.clear()
    return redirect(url_for("index"))


@app.route("/admin/login", methods=["GET", "POST"])
def admin_login():
    error = None
    if request.method == "POST":
        user_ok = request.form["username"] == os.environ.get("ADMIN_USERNAME", "admin")
        hash_value = os.environ.get("ADMIN_PASSWORD_HASH", "")
        if user_ok and hash_value and check_password_hash(hash_value, request.form["password"]):
            session.clear()
            session["is_admin"] = True
            return redirect(url_for("admin"))
        error = "Invalid username or password."
    return render_template("admin_login.html", error=error)


@app.get("/admin")
def admin():
    if not session.get("is_admin"):
        return redirect(url_for("admin_login"))
    totals = query_one("""
        SELECT COUNT(*) FILTER (WHERE status = 'CONFIRMED') AS confirmed,
               COUNT(*) FILTER (WHERE status = 'PENDING')   AS pending,
               COUNT(*) FILTER (WHERE status = 'CANCELLED') AS cancelled,
               COALESCE(SUM(price_paid) FILTER (WHERE status = 'CONFIRMED'), 0) AS revenue
        FROM bookings
    """)
    routes = query("SELECT * FROM v_route_revenue ORDER BY revenue DESC LIMIT 8")
    logs = query("""
        SELECT l.*, p.full_name
        FROM booking_logs l
        JOIN bookings b   ON b.booking_id = l.booking_id
        JOIN passengers p ON p.passenger_id = b.passenger_id
        ORDER BY l.changed_at DESC, l.log_id DESC
        LIMIT 10
    """)
    return render_template("admin.html", totals=totals, routes=routes, logs=logs)


@app.post("/admin/expire")
def admin_expire():
    if not session.get("is_admin"):
        abort(403)
    row = query_one("CALL expire_pending_bookings(3, NULL)")
    flash(f"{row['p_expired']} pending booking(s) older than 3 days were cancelled.")
    return redirect(url_for("admin"))


@app.get("/api/health")
def api_health():
    query("SELECT 1")
    return jsonify(status="ok")


@app.get("/api/airports")
def api_airports():
    return jsonify(query("SELECT airport_code, airport_name, city, country FROM airports ORDER BY city"))


@app.get("/api/flights")
def api_flights():
    origin = request.args.get("origin", "").upper()
    destination = request.args.get("destination", "").upper()
    if not (is_airport(origin) and is_airport(destination)):
        return jsonify(error="origin and destination must be 3-letter codes"), 400
    return jsonify(query("SELECT * FROM find_flights(%s, %s)", (origin, destination)))


@app.get("/api/flights/<int:flight_id>/seats")
def api_seats(flight_id):
    return jsonify([r["seat_number"] for r in query("SELECT seat_number FROM free_seats(%s)", (flight_id,))])


@app.post("/api/bookings")
def api_book():
    data = request.get_json(silent=True) or {}
    values, errors = clean(data)
    if errors or not isinstance(data.get("flight_id"), int):
        return jsonify(error="Validation failed", details=errors or ["flight_id must be an integer"]), 400
    return jsonify(book(values, data["flight_id"])), 201


if __name__ == "__main__":
    app.run(debug=os.environ.get("FLASK_DEBUG") == "1")
