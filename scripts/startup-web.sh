#!/bin/bash
# Startup script for the two HW10 web-server VMs (set by Terraform as instance metadata).
# Compute Engine runs it as root on every boot. It:
#   1. writes /etc/hw10/web.env from the instance metadata Terraform attached
#   2. installs python3-venv and copies the app from the HW10 code bucket
#   3. installs the pinned Python libraries into /opt/hw10/venv
#   4. runs server.py on port 80 as the systemd service hw10-web
#      (starts on boot, restarts on crash)
set -euo pipefail

MD="http://metadata.google.internal/computeMetadata/v1/instance/attributes"
md() { curl -sf -H "Metadata-Flavor: Google" "$MD/$1"; }
APP_DIR="/opt/hw10/app"
VENV="/opt/hw10/venv"

echo "[startup] writing /etc/hw10/web.env"
mkdir -p /etc/hw10 "$APP_DIR"
cat > /etc/hw10/web.env <<EOF
PROJECT=$(md project)
DATA_BUCKET=$(md data-bucket)
DATA_PREFIX=$(md data-prefix)
TOPIC=$(md topic)
DB_CONNECTION_NAME=$(md db-connection-name)
DB_NAME=$(md db-name)
DB_USER=$(md db-user)
DB_SECRET=$(md db-secret)
PORT=80
PYTHONUNBUFFERED=1
EOF
CODE_BUCKET=$(md code-bucket)

echo "[startup] installing system packages"
APT="apt-get -o DPkg::Lock::Timeout=600"
$APT update -y
DEBIAN_FRONTEND=noninteractive $APT install -y python3-venv

echo "[startup] copying code from gs://$CODE_BUCKET/app/"
gcloud storage cp "gs://$CODE_BUCKET/app/server.py" "gs://$CODE_BUCKET/app/db.py" \
  "gs://$CODE_BUCKET/app/requirements.txt" "$APP_DIR/"

echo "[startup] installing Python libraries"
[ -d "$VENV" ] || python3 -m venv "$VENV"
"$VENV/bin/pip" install --quiet --upgrade pip
"$VENV/bin/pip" install --quiet -r "$APP_DIR/requirements.txt"

echo "[startup] writing systemd service hw10-web"
cat > /etc/systemd/system/hw10-web.service <<EOF
[Unit]
Description=CS528 HW10 web server
After=network-online.target
Wants=network-online.target

[Service]
EnvironmentFile=/etc/hw10/web.env
WorkingDirectory=$APP_DIR
ExecStart=$VENV/bin/python $APP_DIR/server.py
Restart=always
RestartSec=3
# Unprivileged throwaway user that may only bind port 80.
DynamicUser=yes
AmbientCapabilities=CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable hw10-web
systemctl restart hw10-web    # restart, not start, so a reboot picks up new code
echo "[startup] done"
