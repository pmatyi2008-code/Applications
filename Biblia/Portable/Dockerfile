FROM python:3.13-slim
WORKDIR /app
COPY static_server.py /app/static_server.py
COPY web/ /app/web/
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/', timeout=2)" || exit 1
USER 1000:1000
CMD ["python", "/app/static_server.py", "--bind", "0.0.0.0", "--port", "8080"]
