#!/usr/bin/env python3
from flask import Flask, jsonify
import os
import requests

app = Flask(__name__)

VERSION = os.environ.get('APP_VERSION', 'v1.0.0')
BACKEND_URL = os.environ.get('BACKEND_URL', 'http://backend-api.default.svc.cluster.local:8080')

@app.route('/version', methods=['GET'])
def get_version():
    response_text = f"ingress-api: {VERSION}\n"

    # Try to call backend API
    try:
        backend_response = requests.get(f"{BACKEND_URL}/version", timeout=5)
        if backend_response.status_code == 200:
            response_text += backend_response.text
        else:
            response_text += f"backend-api: ERROR (status {backend_response.status_code})\n"
    except Exception as e:
        response_text += f"backend-api: ERROR ({str(e)})\n"

    return response_text, 200, {'Content-Type': 'text/plain'}

@app.route('/health', methods=['GET'])
def health():
    return jsonify({"status": "healthy", "service": "ingress-api"}), 200

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=8080)
