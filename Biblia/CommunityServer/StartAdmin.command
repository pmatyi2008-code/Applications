#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p -m 700 private
if [ ! -f private/community.sqlite ] && [ ! -f private/admin-kulcs.txt ]; then
    python3 server.py --database private/community.sqlite --create-admin private/admin-kulcs.txt
fi
echo "Bible administration: http://127.0.0.1:8764/admin"
echo "Press Ctrl+C to stop the service."
exec python3 server.py --database private/community.sqlite
