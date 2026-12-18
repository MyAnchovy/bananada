#!/usr/bin/env python3
"""
Idempotent OpenStreetMap named springs importer for «Бананада» (Russia & CIS).

Queries Overpass API for `node["natural"="spring"]["name"]` across major Russian
and CIS regions and inserts them into `public.points` + `public.spring_details`
via the service_role-only `public.import_osm_springs_batch(JSONB)` RPC using
`ON CONFLICT (osm_id) DO NOTHING` (never overwrites community-curated springs).

Usage:
  SUPABASE_URL=https://<ref>.supabase.co \
  SUPABASE_SERVICE_ROLE_KEY=<key> \
  python3 scripts/import_osm_springs.py [--dry-run] [--max-per-region 400]
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

OVERPASS_ENDPOINTS = [
    "https://overpass-api.de/api/interpreter",
    "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
]

USER_AGENT = "BananadaTeaMapImporter/1.0 (+https://t.me/eighthbowltea)"

# Key Russian & CIS regions (south, west, north, east)
REGIONS: list[tuple[str, tuple[float, float, float, float]]] = [
    ("Москва и Подмосковье", (54.8, 35.5, 56.8, 40.1)),
    ("Санкт-Петербург и Ленобласть", (58.7, 28.0, 61.0, 35.0)),
    ("Краснодарский край, Сочи и КМВ", (43.3, 37.2, 45.4, 44.3)),
    ("Крым", (44.3, 32.5, 46.1, 36.6)),
    ("Казань, Татарстан и Средняя Волга", (54.7, 47.2, 56.5, 53.0)),
    ("Золотое кольцо и Нижний Новгород", (55.5, 40.0, 58.2, 45.2)),
    ("Урал (Екатеринбург и Челябинск)", (54.9, 58.8, 57.6, 62.2)),
    ("Алтай", (49.8, 82.5, 53.6, 89.0)),
    ("Байкал и Иркутск", (51.3, 103.0, 55.5, 110.0)),
    ("Беларусь", (51.3, 23.2, 56.1, 32.7)),
]


def query_overpass(bbox: tuple[float, float, float, float]) -> list[dict[str, Any]]:
    s, w, n, e = bbox
    ql = (
        f"[out:json][timeout:35];"
        f'(node["natural"="spring"]["name"]({s},{w},{n},{e}););'
        f"out body;"
    )
    payload = urllib.parse.urlencode({"data": ql}).encode("utf-8")

    last_err: Exception | None = None
    for endpoint in OVERPASS_ENDPOINTS:
        req = urllib.request.Request(
            endpoint,
            data=payload,
            method="POST",
            headers={
                "User-Agent": USER_AGENT,
                "Content-Type": "application/x-www-form-urlencoded",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=45) as resp:
                raw = resp.read().decode("utf-8")
                parsed = json.loads(raw)
                return parsed.get("elements", [])
        except Exception as err:
            last_err = err
            time.sleep(1.5)
    raise RuntimeError(f"All Overpass endpoints failed: {last_err}")


def normalize_element(el: dict[str, Any], region_name: str) -> dict[str, Any] | None:
    if el.get("type") != "node":
        return None
    node_id = el.get("id")
    lat = el.get("lat")
    lng = el.get("lon")
    tags = el.get("tags") or {}
    if not isinstance(node_id, int) or lat is None or lng is None:
        return None

    name = str(tags.get("name:ru") or tags.get("name") or "").strip()
    if len(name) < 2:
        return None
    if len(name) > 120:
        name = name[:120].strip()

    # Determine sanitary indicator conservatively from explicit OSM tags
    drinking = str(tags.get("drinking_water") or "").strip().lower()
    ses_status = "unknown"
    if drinking == "no":
        ses_status = "prohibited_sign"

    desc_parts: list[str] = [f"Импортировано из OpenStreetMap ({region_name})."]
    osm_desc = str(tags.get("description:ru") or tags.get("description") or "").strip()
    if osm_desc:
        desc_parts.append(osm_desc[:600])
    if tags.get("intermittent") == "yes":
        desc_parts.append("По данным OSM источник может пересыхать в сухой сезон.")
    if drinking == "yes":
        desc_parts.append("По отметке OSM указан как питьевой (требуется проверка на месте).")

    return {
        "osm_id": f"node/{node_id}",
        "title": name,
        "lat": round(float(lat), 6),
        "lng": round(float(lng), 6),
        "ses_status": ses_status,
        "description": " ".join(desc_parts)[:1800],
    }


def upload_batch(
    supabase_url: str,
    service_role_key: str,
    batch: list[dict[str, Any]],
) -> int:
    url = f"{supabase_url.rstrip('/')}/rest/v1/rpc/import_osm_springs_batch"
    body = json.dumps({"p_items": batch}, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=body,
        method="POST",
        headers={
            "apikey": service_role_key,
            "Authorization": f"Bearer {service_role_key}",
            "Content-Type": "application/json",
            "User-Agent": USER_AGENT,
        },
    )
    with urllib.request.urlopen(req, timeout=45) as resp:
        raw = resp.read().decode("utf-8").strip()
        return int(raw) if raw.isdigit() else 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Import named OSM springs into Bananada.")
    parser.add_argument("--dry-run", action="store_true", help="Fetch only, do not write to DB.")
    parser.add_argument(
        "--max-per-region",
        type=int,
        default=350,
        help="Cap springs imported per region to stay lightweight on Free Tier.",
    )
    args = parser.parse_args()

    supabase_url = os.environ.get("SUPABASE_URL", "").strip()
    service_role_key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "").strip()
    if not args.dry_run and (not supabase_url or not service_role_key):
        print("Error: set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY env vars.", file=sys.stderr)
        return 1

    seen_ids: set[str] = set()
    all_items: list[dict[str, Any]] = []

    for region_name, bbox in REGIONS:
        print(f"Fetching: {region_name} ...", flush=True)
        try:
            elements = query_overpass(bbox)
        except Exception as err:
            print(f"  WARN: skipped {region_name}: {err}", file=sys.stderr, flush=True)
            continue

        region_items: list[dict[str, Any]] = []
        for el in elements:
            item = normalize_element(el, region_name)
            if item is None or item["osm_id"] in seen_ids:
                continue
            seen_ids.add(item["osm_id"])
            region_items.append(item)
            if len(region_items) >= args.max_per_region:
                break

        print(f"  Found {len(elements)} raw nodes -> kept {len(region_items)} named springs", flush=True)
        all_items.extend(region_items)
        time.sleep(1.5)

    print(f"\nTotal unique named springs prepared: {len(all_items)}", flush=True)
    if args.dry_run:
        return 0

    total_inserted = 0
    batch_size = 200
    for start in range(0, len(all_items), batch_size):
        batch = all_items[start : start + batch_size]
        inserted = upload_batch(supabase_url, service_role_key, batch)
        total_inserted += inserted
        print(
            f"  Uploaded batch {start + 1}..{start + len(batch)} -> +{inserted} new",
            flush=True,
        )

    print(f"\nDone! Total newly inserted OSM springs: {total_inserted}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
