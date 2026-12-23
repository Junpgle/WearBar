FROM python:3.12-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY src ./src

ENV PYTHONPATH=/app/src
ENV WEARBAR_DB_PATH=/app/data/wearbar.db
ENV WEARBAR_TZ=Asia/Shanghai

RUN mkdir -p /app/data

EXPOSE 8000

CMD ["uvicorn", "wearbar_cloud.app:app", "--host", "0.0.0.0", "--port", "8000"]
