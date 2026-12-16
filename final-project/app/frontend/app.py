import os, requests
from flask import Flask, jsonify

app = Flask(__name__)
BACKEND_URL = os.environ["BACKEND_URL"]          # e.g. http://10.0.1.25:8080

@app.get("/health")
def health():
    return jsonify(status="ok")

@app.get("/")
def index():
    try:
        r = requests.get(f"{BACKEND_URL}/api/data", timeout=3)
        r.raise_for_status()
        return jsonify(service="frontend", backend_reachable=True, greeting="demo change 2", backend_response=r.json())
    except Exception as e:                      # fail loudly in the response, not silently
        return jsonify(service="frontend", backend_reachable=False, error=str(e)), 502
