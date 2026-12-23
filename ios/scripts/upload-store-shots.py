#!/usr/bin/env python3
"""Put the composed store shots on a version that is not submitted yet (#101).

    python3 ios/scripts/upload-store-shots.py <appStoreVersion id> <composed dir>

A set holds ten, so the new six do not fit beside the old six: four go up, the
old ones come off once those four are COMPLETE, then the last two. An upload
that fails part way leaves a set with pictures in it, never an empty one.
"""
import hashlib
import http.client
import json
import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import urlparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc  # noqa: E402

FOLDER = {"en-US": "en", "es-MX": "es", "es-ES": "es", "fr-FR": "fr", "fr-CA": "fr"}


def api(method, path, body=None, tries=5):
    # Apple answers 500 or times out on a run of calls. asc.call exits on an
    # error, which is right for a shell script and is caught here.
    for attempt in range(tries):
        try:
            out = asc.call(method, path, json.dumps(body) if body else None)
            return json.loads(out) if out else {}
        except (SystemExit, OSError, http.client.HTTPException):
            if attempt == tries - 1:
                raise
            time.sleep(3 * (attempt + 1))


def upload(set_id, path):
    data = open(path, "rb").read()
    made = api("POST", "/v1/appScreenshots", {"data": {
        "type": "appScreenshots",
        "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})["data"]
    for op in made["attributes"]["uploadOperations"]:
        url = urlparse(op["url"])
        conn = http.client.HTTPSConnection(url.netloc, timeout=120)
        conn.request(op["method"], f"{url.path}?{url.query}", data[op["offset"]:op["offset"] + op["length"]],
                     {h["name"]: h["value"] for h in op["requestHeaders"]})
        status = conn.getresponse().status
        if status >= 300:
            sys.exit(f"[SHOTS] {path}: the upload answered {status}")
    api("PATCH", f"/v1/appScreenshots/{made['id']}", {"data": {
        "type": "appScreenshots", "id": made["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    return made["id"]


def settle(ids):
    for shot in ids:
        for _ in range(60):
            state = api("GET", f"/v1/appScreenshots/{shot}")["data"]["attributes"]["assetDeliveryState"]
            if state["state"] == "COMPLETE":
                break
            if state["state"] == "FAILED":
                sys.exit(f"[SHOTS] {shot} failed: {state['errors']}")
            time.sleep(3)
        else:
            sys.exit(f"[SHOTS] {shot} never finished processing")


def locale(item, composed):
    name = item["attributes"]["locale"]
    folder = os.path.join(composed, FOLDER[name])
    files = [os.path.join(folder, f) for f in sorted(os.listdir(folder)) if f.endswith(".png")]
    sets = api("GET", f"/v1/appStoreVersionLocalizations/{item['id']}/appScreenshotSets")["data"]
    found = [s["id"] for s in sets if s["attributes"]["screenshotDisplayType"] == "APP_IPHONE_67"]
    set_id = found[0] if found else api("POST", "/v1/appScreenshotSets", {"data": {
        "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
        "relationships": {"appStoreVersionLocalization": {
            "data": {"type": "appStoreVersionLocalizations", "id": item["id"]}}}}})["data"]["id"]
    old = [s["id"] for s in api("GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots")["data"]]
    first = [upload(set_id, f) for f in files[:max(0, 10 - len(old))]]
    settle(first)
    for shot in old:
        api("DELETE", f"/v1/appScreenshots/{shot}")
    rest = [upload(set_id, f) for f in files[len(first):]]
    settle(rest)
    now = api("GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots")["data"]
    print(f"[SHOTS] {name}: {[s['attributes']['fileName'] for s in now]}", flush=True)


def main(version, composed):
    state = api("GET", f"/v1/appStoreVersions/{version}")["data"]["attributes"]["appStoreState"]
    if state != "PREPARE_FOR_SUBMISSION":
        sys.exit(f"[SHOTS] the version is {state}, its screenshots are locked")
    items = api("GET", f"/v1/appStoreVersions/{version}/appStoreVersionLocalizations")["data"]
    with ThreadPoolExecutor(5) as pool:
        list(pool.map(lambda item: locale(item, composed), items))


if __name__ == "__main__":
    main(*sys.argv[1:3])
