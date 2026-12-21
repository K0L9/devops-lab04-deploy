"""Endpointy REST API."""
import socket

from flask import Blueprint, current_app, jsonify, request
from prometheus_client import CONTENT_TYPE_LATEST, Counter, generate_latest

from . import db

bp = Blueprint("api", __name__)

# Licznik żądań dla Prometheusa (endpoint /metrics).
REQUEST_COUNT = Counter(
    "app_requests_total", "Liczba żądań HTTP", ["method", "path", "status"]
)


def instance_info() -> dict:  # używane przez / i /version
    """Informacje o tej konkretnej instancji – przydatne przy blue-green i rolling update."""
    return {
        "version": current_app.config["APP_VERSION"],
        "color": current_app.config["APP_COLOR"],
        "commit": current_app.config["GIT_SHA"],
        "app_env": current_app.config["APP_ENV"],
        "hostname": socket.gethostname(),   # nazwa kontenera / poda
    }


# Kolory tła strony głównej – od razu widać, która wersja obsługuje ruch.
PAGE_COLORS = {"blue": "#1f6feb", "green": "#2da44e"}


@bp.get("/")
def index():
    """Prosta strona HTML z wersją i kolorem wdrożenia."""
    info = instance_info()
    bg = PAGE_COLORS.get(info["color"], "#57606a")
    return (
        "<!doctype html><html lang='pl'><head><meta charset='utf-8'>"
        "<title>Lab04 – aplikacja</title></head>"
        f"<body style='font-family:Segoe UI,sans-serif;background:{bg};color:#fff;"
        "text-align:center;padding-top:12vh'>"
        "<h1>Lab04 – automatyzacja deploymentu</h1>"
        f"<p style='font-size:28px'>wersja <b>{info['version']}</b> · kolor "
        f"<b>{info['color']}</b> · środowisko <b>{info['app_env']}</b></p>"
        f"<p>instancja: {info['hostname']} · commit {info['commit']}</p></body></html>"
    )


@bp.get("/version")
def version():
    return jsonify(instance_info())


@bp.get("/health")
def health():
    """Status systemu: czy aplikacja żyje i czy ma połączenie z bazą."""
    db_ok = db.check_connection()
    body = {
        "status": "ok" if db_ok else "degraded",
        "database": "connected" if db_ok else "disconnected",
        "app_env": current_app.config["APP_ENV"],
        "version": current_app.config["APP_VERSION"],
    }
    # 503 = usługa niedostępna -> healthcheck Dockera oznaczy kontener jako "unhealthy"
    return jsonify(body), (200 if db_ok else 503)


@bp.get("/api/notes")
def get_notes():
    return jsonify(db.list_notes())


@bp.post("/api/notes")
def create_note():
    data = request.get_json(silent=True) or {}
    text = str(data.get("text", "")).strip()
    if not text:
        return jsonify({"error": "pole 'text' jest wymagane"}), 400
    return jsonify(db.add_note(text)), 201


@bp.get("/metrics")
def metrics():
    """Metryki w formacie Prometheusa (koncepcja monitoringu – patrz README)."""
    return generate_latest(), 200, {"Content-Type": CONTENT_TYPE_LATEST}
