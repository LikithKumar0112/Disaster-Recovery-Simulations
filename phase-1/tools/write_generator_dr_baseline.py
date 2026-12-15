import json
import time
import uuid
import requests
from datetime import datetime, timezone

ALB = "http://octabyte-dr-alb-691114307.ap-southeast-1.elb.amazonaws.com"
API = f"{ALB}/api/items"
LOG_FILE = "/root/dr-lab/logs/write_log.jsonl"

print("Starting DR continuous write generator...")
print("Press CTRL+C to stop.")

counter = 1

while True:
    record_name = f"DR-WRITE-{counter:06d}-{uuid.uuid4().hex[:6]}"
    timestamp = datetime.now(timezone.utc).isoformat()

    try:
        response = requests.post(
            API,
            json={"name": record_name},
            timeout=10
        )

        result = {
            "timestamp_utc": timestamp,
            "record_name": record_name,
            "http_status": response.status_code,
            "success": response.status_code == 201
        }

        with open(LOG_FILE, "a") as log:
            log.write(json.dumps(result) + "\n")

        print(json.dumps(result), flush=True)

    except requests.RequestException as error:
        print(f"Write failed: {error}", flush=True)

    counter += 1
    time.sleep(5)
PY
