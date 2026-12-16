from unittest.mock import patch
from app import app


def test_healthz_reports_ok():
    r = app.test_client().get("/healthz")
    assert r.status_code == 200
    data = r.get_json()
    assert data["status"] == "ok"
    assert data["service"] == "frontend-k8s"


def test_index_includes_backend_integration():
    fake_backend = {
        "reachable": True,
        "status_code": 200,
        "data": {"service": "backend-vm", "environment": "dev"},
    }
    with patch("app.fetch_backend", return_value=fake_backend):
        r = app.test_client().get("/")
        assert r.status_code == 200
        data = r.get_json()
        assert data["service"] == "frontend-k8s"
        assert data["backend_response"]["reachable"] is True
        assert data["backend_response"]["data"]["service"] == "backend-vm"