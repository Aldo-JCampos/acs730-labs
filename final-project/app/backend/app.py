import os, socket
from flask import Flask, jsonify

app = Flask(__name__)

@app.get("/health")
def health():
    return jsonify(status="ok")

@app.get("/api/data")
def data():
    return jsonify(service="backend", host=socket.gethostname(),
                   message="hello from the VM backend", version=os.getenv("APP_VERSION", "1"))

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)
