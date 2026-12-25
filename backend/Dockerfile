FROM python:3.13-slim
WORKDIR /app
COPY . .
RUN pip install --no-cache-dir . && useradd --system parkit
USER parkit
ENV PYTHONUNBUFFERED=1
# One worker only: live updates are kept in the memory of one process.
CMD ["sh", "-c", "alembic upgrade head && python -m parkit.seed && exec uvicorn --factory parkit.main:create_app --host 0.0.0.0"]
