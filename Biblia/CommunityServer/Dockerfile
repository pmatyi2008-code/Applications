FROM python:3.13-slim
WORKDIR /app
COPY --chown=1000:1000 server.py accounts.py admin.py admin.js admin.html ./
COPY --chown=1000:1000 web/ /web/
USER 1000:1000
CMD ["python", "-B", "server.py", "--database", "/data/community.sqlite"]
