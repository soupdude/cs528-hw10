"""CS528 HW10 web server.

HW4 behaviour (GET/POST files from the HW2 bucket, 404, 501, 400 for forbidden
countries, Cloud Logging severities, Pub/Sub notifications), plus:
  - HW5: every application request is written to Cloud SQL (non-200 also to an error table)
  - HW8: the zone (and VM name) that served the request is returned as a response header
  - HW10: /healthz for the load balancer's health check. Probes are never logged or stored.

All settings come from environment variables, which the VM startup script fills in
from instance metadata written by Terraform.
"""
import json
import logging
import os
import re
import socket
import time
import urllib.request
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlsplit

from google.api_core.exceptions import NotFound
from google.cloud import logging as gcp_logging
from google.cloud import pubsub_v1, storage
from google.cloud.logging.handlers import CloudLoggingHandler, setup_logging

import db

PROJECT = os.environ["PROJECT"]
BUCKET = os.environ["DATA_BUCKET"]
PREFIX = os.environ.get("DATA_PREFIX", "12k-files/")
TOPIC = os.environ["TOPIC"]
HOST = "0.0.0.0"
PORT = int(os.environ.get("PORT", "8080"))
HEALTH_PATH = "/healthz"
LOG_NAME = os.environ.get("LOG_NAME", "hw10-web")


def instance_zone():
    """Zone of this VM, from the metadata server (HW8 response header)."""
    try:
        req = urllib.request.Request(
            "http://metadata.google.internal/computeMetadata/v1/instance/zone",
            headers={"Metadata-Flavor": "Google"})
        return urllib.request.urlopen(req, timeout=2).read().decode().rsplit("/", 1)[-1]
    except Exception:
        return os.environ.get("ZONE", "unknown")


ZONE = instance_zone()
HOSTNAME = socket.gethostname()

# Cloud Logging, in its own log (hw10-web). Logs ship in a background thread.
setup_logging(CloudLoggingHandler(gcp_logging.Client(project=PROJECT), name=LOG_NAME),
              log_level=logging.INFO)
logger = logging.getLogger("hw10-web")

LEVELS = {"INFO": logging.INFO, "WARNING": logging.WARNING,
          "ERROR": logging.ERROR, "CRITICAL": logging.CRITICAL}


def log(severity, message, **fields):
    """One structured Cloud Logging entry. Every entry names the serving zone."""
    logger.log(LEVELS[severity], message,
               extra={"json_fields": {**fields, "zone": ZONE, "server": HOSTNAME}})


def norm(s):
    return (s or "").strip().lower().replace("_", " ").replace("-", " ")


FORBIDDEN = {norm(c) for c in [
    "North Korea", "Iran", "Cuba", "Myanmar", "Iraq",
    "Libya", "Sudan", "Zimbabwe", "Syria",
]}

bucket = storage.Client(project=PROJECT).bucket(BUCKET)
publisher = pubsub_v1.PublisherClient()
topic_path = publisher.topic_path(PROJECT, TOPIC)


def parse_time(value):
    """X-time looks like '2026-12-08 14:00:00'. Missing or malformed -> NULL."""
    try:
        return datetime.strptime(value.strip(), "%Y-%m-%d %H:%M:%S")
    except (AttributeError, ValueError):
        return None


class Handler(BaseHTTPRequestHandler):

    def log_message(self, format, *args):
        pass  # no built-in access log; Cloud Logging and the database cover requests

    def send_text(self, text, status=200, include_body=True):
        body = text.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Zone", ZONE)          # HW8: which backend answered
        self.send_header("X-Server", HOSTNAME)
        self.end_headers()
        if include_body:
            self.wfile.write(body)

    def client_ip(self):
        return self.headers.get("X-client-IP") or self.client_address[0]

    def record(self, requested_file, status):
        """Store this request (HW5 fields) in Cloud SQL. Never fails the request."""
        country = self.headers.get("X-country") or None
        try:
            db.record_request(
                method=self.command,
                country=country,
                client_ip=self.client_ip(),
                gender=self.headers.get("X-gender") or None,
                age=self.headers.get("X-age") or None,
                income=self.headers.get("X-income") or None,
                is_banned=norm(country) in FORBIDDEN,
                time_of_day=parse_time(self.headers.get("X-time")),
                requested_file=(requested_file or "")[:255] or None,
                status_code=status,
                server_zone=ZONE,
            )
        except Exception as e:
            log("ERROR", "database write failed", error=str(e), status=status,
                file=requested_file, method=self.command)

    # GET and POST

    def do_GET(self):
        path = unquote(urlsplit(self.path).path)
        if path == HEALTH_PATH:
            self.send_text("ok")   # load balancer probe: not logged, not stored
            return
        self.serve_file(path.lstrip("/"))

    def do_POST(self):
        # Expected payload: {"file": "file_5.txt"} or {"file": "12k-files/5.html"}
        try:
            length = int(self.headers.get("Content-Length", 0) or 0)
            raw = self.rfile.read(length) if length > 0 else b""
            name = json.loads(raw).get("file", "")
        except (ValueError, AttributeError):
            name = ""
        self.serve_file(str(name))

    # 501 for every other method

    def not_implemented(self):
        path = unquote(urlsplit(self.path).path).lstrip("/")
        log("ERROR", "501 not implemented",
            method=self.command, path=self.path, client=self.client_ip())
        # A response to HEAD must not carry a body.
        self.send_text("Not implemented", 501, include_body=self.command != "HEAD")
        self.record(path, 501)

    do_PUT = do_DELETE = do_HEAD = do_CONNECT = not_implemented
    do_OPTIONS = do_TRACE = do_PATCH = not_implemented

    # Serve a file

    def serve_file(self, requested):
        status = self._serve_file(requested)
        self.record(requested, status)

    def _serve_file(self, requested):
        # 1. Banned-country check
        country = self.headers.get("X-country", "")
        if norm(country) in FORBIDDEN:
            log("CRITICAL", "forbidden country request",
                country=country, path=self.path, method=self.command,
                client=self.client_ip())
            try:
                publisher.publish(topic_path, json.dumps({
                    "country": country, "path": self.path, "file": requested,
                    "client_ip": self.client_ip(), "zone": ZONE,
                }).encode()).result(timeout=10)
            except Exception as e:
                log("ERROR", "pubsub publish failed", error=str(e))
            self.send_text("Permission denied", 400)
            return 400

        # 2. Map the client's 12k-files/N.html paths to file_N.txt
        name = requested.removeprefix("12k-files/")
        m = re.fullmatch(r"(\d+)\.html", name)
        if m:
            name = f"file_{m.group(1)}.txt"

        if not name.endswith(".txt"):
            log("WARNING", "404 invalid file name",
                file=requested, method=self.command, client=self.client_ip())
            self.send_text("File not found", 404)
            return 404

        # 3. One round trip to Cloud Storage
        try:
            content = bucket.blob(PREFIX + name).download_as_text()
        except NotFound:
            log("WARNING", "404 file not found",
                file=requested, method=self.command, client=self.client_ip())
            self.send_text("File not found", 404)
            return 404
        except Exception as e:
            log("ERROR", "500 storage error",
                file=requested, error=str(e), client=self.client_ip())
            self.send_text("Internal server error", 500)
            return 500

        self.send_text(content, 200)
        return 200


def wait_for_database():
    """Create missing tables before serving. Retries until Cloud SQL is reachable."""
    delay = 2
    while True:
        try:
            db.ensure_schema()
            print("database ready", flush=True)
            return
        except Exception as e:
            print(f"database not ready ({e}); retrying in {delay}s", flush=True)
            time.sleep(delay)
            delay = min(delay * 2, 30)


class Server(ThreadingHTTPServer):
    daemon_threads = True        # a slow client can't block health checks
    allow_reuse_address = True


if __name__ == "__main__":
    wait_for_database()
    server = Server((HOST, PORT), Handler)
    print(f"Serving on {HOST}:{PORT} in {ZONE} ({HOSTNAME})", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
