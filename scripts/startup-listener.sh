#!/bin/bash
# Startup script for the HW10 listener/client VM (set by Terraform as instance metadata).
# Runs as root on every boot. It:
#   1. writes /etc/hw10/listener.env from the instance metadata
#   2. copies the listener, show_db.py, db.py, lb_client.py and (if uploaded) the
#      course http-client from the HW10 code bucket
#   3. installs the pinned Python libraries into /opt/hw10/venv
#   4. runs listener.py as the systemd service hw10-listener (starts on boot, restarts on crash)
#   5. installs the helper commands hw10-show-db and hw10-client
set -euo pipefail

MD="http://metadata.google.internal/computeMetadata/v1/instance/attributes"
md() { curl -sf -H "Metadata-Flavor: Google" "$MD/$1"; }
APP_DIR="/opt/hw10/app"
CLIENT_DIR="/opt/hw10/client"
VENV="/opt/hw10/venv"

echo "[startup] writing /etc/hw10/listener.env"
mkdir -p /etc/hw10 "$APP_DIR" "$CLIENT_DIR"
cat > /etc/hw10/listener.env <<EOF
PROJECT=$(md project)
SUBSCRIPTION=$(md subscription)
DB_CONNECTION_NAME=$(md db-connection-name)
DB_NAME=$(md db-name)
DB_USER=$(md db-user)
DB_SECRET=$(md db-secret)
PYTHONUNBUFFERED=1
EOF
CODE_BUCKET=$(md code-bucket)
LB_IP=$(md lb-ip)

echo "[startup] installing system packages"
APT="apt-get -o DPkg::Lock::Timeout=600"
$APT update -y
DEBIAN_FRONTEND=noninteractive $APT install -y python3-venv curl

echo "[startup] copying code from gs://$CODE_BUCKET"
gcloud storage cp "gs://$CODE_BUCKET/listener/listener.py" "gs://$CODE_BUCKET/listener/show_db.py" \
  "gs://$CODE_BUCKET/listener/requirements.txt" "gs://$CODE_BUCKET/app/db.py" "$APP_DIR/"
gcloud storage cp "gs://$CODE_BUCKET/scripts/lb_client.py" "$CLIENT_DIR/"
if gcloud storage cp "gs://$CODE_BUCKET/client/http-client" "$CLIENT_DIR/" 2>/dev/null; then
  chmod 755 "$CLIENT_DIR/http-client"
else
  echo "[startup] no http-client in the code bucket (put it in client/ and re-apply)"
fi

echo "[startup] installing Python libraries"
[ -d "$VENV" ] || python3 -m venv "$VENV"
"$VENV/bin/pip" install --quiet --upgrade pip
"$VENV/bin/pip" install --quiet -r "$APP_DIR/requirements.txt"

echo "[startup] writing systemd service hw10-listener"
cat > /etc/systemd/system/hw10-listener.service <<EOF
[Unit]
Description=CS528 HW10 forbidden-request listener
After=network-online.target
Wants=network-online.target

[Service]
EnvironmentFile=/etc/hw10/listener.env
WorkingDirectory=$APP_DIR
ExecStart=$VENV/bin/python $APP_DIR/listener.py
Restart=always
RestartSec=3
DynamicUser=yes

[Install]
WantedBy=multi-user.target
EOF

echo "[startup] installing helper commands"
cat > /usr/local/bin/hw10-show-db <<EOF
#!/bin/bash
# Print the requests and failed_requests tables. Usage: sudo hw10-show-db [--last N]
set -a; . /etc/hw10/listener.env; set +a
exec $VENV/bin/python $APP_DIR/show_db.py "\$@"
EOF
cat > /usr/local/bin/hw10-client <<EOF
#!/bin/bash
# Run the course http-client against the load balancer.
# Usage: hw10-client [num_requests=15] [seed=528]
exec $CLIENT_DIR/http-client -d $LB_IP -p 80 -b "" -w 12k-files -n "\${1:-15}" -i 11999 -r "\${2:-528}" -t 5 -v
EOF
chmod 755 /usr/local/bin/hw10-show-db /usr/local/bin/hw10-client

systemctl daemon-reload
systemctl enable hw10-listener
systemctl restart hw10-listener
echo "[startup] done"
