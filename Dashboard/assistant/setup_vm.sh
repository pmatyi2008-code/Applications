#!/usr/bin/env bash
# No model or Ollama download. Run on the Ubuntu VM as the regular user.
set -euo pipefail
assistant_source="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
assistant_target=/opt/dashboard-assistant
sudo apt update
sudo apt install -y python3-venv
sudo install -d -o "$(id -un)" -g "$(id -gn)" "$assistant_target"
if [ "$assistant_source" != "$assistant_target" ]; then
  install -m 644 "$assistant_source/server.py" "$assistant_source/requirements.txt" "$assistant_source/TELEPITES.md" "$assistant_target/"
fi
cd "$assistant_target"
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
mkdir -p models
if [ ! -f assistant.env ]; then
  cat > assistant.env <<'ENV'
HF_HUB_OFFLINE=1
OMP_NUM_THREADS=2
# Choose and install models separately before enabling this service.
# AI_MODEL=chosen-ollama-model
WHISPER_MODEL=/opt/dashboard-assistant/models/whisper-base
PIPER_MODEL=/opt/dashboard-assistant/models/en_US-anna-medium.onnx
ENV
fi
assistant_unit="$(mktemp)"
trap 'rm -f "$assistant_unit"' EXIT
cat > "$assistant_unit" <<UNIT
[Unit]
Description=Dashboard offline voice assistant
After=network.target ollama.service

[Service]
User=$(id -un)
WorkingDirectory=$assistant_target
EnvironmentFile=$assistant_target/assistant.env
ExecStart=$assistant_target/.venv/bin/python $assistant_target/server.py
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
if [ -f /etc/systemd/system/dashboard-assistant.service ]; then
  echo 'Existing systemd unit preserved.'
else
  sudo install -m 644 "$assistant_unit" /etc/systemd/system/dashboard-assistant.service
  sudo systemctl daemon-reload
fi
.venv/bin/python -m py_compile server.py
printf 'Environment ready. Models and Ollama require separate installation. The service has not been started.\n'
