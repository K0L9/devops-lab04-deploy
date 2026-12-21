"""
Testy jednostkowe – bez prawdziwej bazy.
Funkcje z modułu `db` podmieniamy (monkeypatch), więc testujemy tylko logikę endpointów.
"""
import pytest

from app import create_app, db


@pytest.fixture
def client():
    app = create_app({"TESTING": True, "APP_ENV": "test"})
    return app.test_client()


def test_health_ok_when_db_connected(client, monkeypatch):
    monkeypatch.setattr(db, "check_connection", lambda: True)
    resp = client.get("/health")
    assert resp.status_code == 200
    body = resp.get_json()
    # wersja pochodzi z obrazu (APP_VERSION nadawane w pipeline), więc sprawdzamy tylko, że jest
    assert body.pop("version")
    assert body == {"status": "ok", "database": "connected", "app_env": "test"}


def test_health_503_when_db_down(client, monkeypatch):
    monkeypatch.setattr(db, "check_connection", lambda: False)
    resp = client.get("/health")
    assert resp.status_code == 503
    assert resp.get_json()["database"] == "disconnected"


def test_create_note_requires_text(client):
    resp = client.post("/api/notes", json={})
    assert resp.status_code == 400


def test_metrics_endpoint(client):
    resp = client.get("/metrics")
    assert resp.status_code == 200
    assert b"app_requests_total" in resp.data


def test_version_endpoint_shows_color(monkeypatch):
    monkeypatch.setenv("APP_COLOR", "green")
    monkeypatch.setenv("APP_VERSION", "9.9.9")
    monkeypatch.setenv("GIT_SHA", "abcdef1234567890")
    client = create_app({"TESTING": True, "APP_ENV": "test"}).test_client()
    body = client.get("/version").get_json()
    assert body["color"] == "green"
    assert body["version"] == "9.9.9"
    assert body["commit"] == "abcdef1"          # skrócony SHA (7 znaków)
    assert body["hostname"]


def test_index_page_contains_version(client):
    resp = client.get("/")
    assert resp.status_code == 200
    assert "wersja" in resp.get_data(as_text=True)
