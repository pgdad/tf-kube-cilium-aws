FROM python:3.11-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py .

ENV APP_VERSION=v1.0.0
ENV BACKEND_URL=http://backend-api.default.svc.cluster.local:8080

EXPOSE 8080

CMD ["python", "app.py"]
