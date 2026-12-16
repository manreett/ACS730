import json
import os
import urllib.error
import urllib.request
from flask import Flask, jsonify

app = Flask(__name__)

BACKEND_URL = os.environ.get("BACKEND_URL", "http://52.205.245.18/")
APP_ENV = os.environ.get("APP_ENV", "dev")
APP_RELEASE = os.environ.get("APP_RELEASE", "v1")


def fetch_backend():
    try:
        req = urllib.request.Request(BACKEND_URL, headers={"Accept": "application/json"})
        with urllib.request.urlopen(req, timeout=3) as resp:
            raw = resp.read().decode("utf-8")
            return {"reachable": True, "status_code": resp.status, "data": json.loads(raw)}
    except Exception as exc:
        return {"reachable": False, "error": str(exc)}


@app.get("/")
def index():
    backend = fetch_backend()
    return jsonify({
        "service": "frontend-k8s",
        "environment": APP_ENV,
        "release": APP_RELEASE,
        "backend_url": BACKEND_URL,
        "backend_response": backend,
    })


@app.get("/healthz")
def healthz():
    return jsonify({"status": "ok", "service": "frontend-k8s", "release": APP_RELEASE})


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8000)