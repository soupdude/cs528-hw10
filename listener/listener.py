"""CS528 HW10 forbidden-request listener (the HW4 second app).

Pulls the web servers' Pub/Sub notifications and prints one line per forbidden
request to standard output (journalctl -u hw10-listener).
"""
import json
import os

from google.cloud import pubsub_v1

PROJECT = os.environ["PROJECT"]
SUBSCRIPTION = os.environ.get("SUBSCRIPTION", "hw10-forbidden-sub")

subscriber = pubsub_v1.SubscriberClient()


def callback(msg):
    try:
        info = json.loads(msg.data)
        print(f"FORBIDDEN request from {info.get('country')} for {info.get('path')} "
              f"(client {info.get('client_ip')}, served by {info.get('zone')})", flush=True)
    except ValueError:
        print(f"FORBIDDEN request (unparsed message): {msg.data!r}", flush=True)
    msg.ack()


path = subscriber.subscription_path(PROJECT, SUBSCRIPTION)
print("Listening on", path, flush=True)
subscriber.subscribe(path, callback=callback).result()
