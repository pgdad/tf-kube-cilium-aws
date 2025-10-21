#!/usr/bin/env python3
from flask import Flask, jsonify
import os

app = Flask(__name__)

VERSION = os.environ.get('APP_VERSION', 'v1.0.0')

@app.route('/version', methods=['GET'])
def get_version():
    return f"backend-api: {VERSION}\n", 200, {'Content-Type': 'text/plain'}

@app.route('/health', methods=['GET'])
def health():
    return jsonify({"status": "healthy", "service": "backend-api"}), 200

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=8080)
