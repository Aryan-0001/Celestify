#!/usr/bin/env python3
"""Rebuild Celestify's compact JSON catalogs from the documented snapshots."""
import argparse
import csv
import hashlib
import json
import math
import re
from pathlib import Path

SOURCES = {
    "hyg": "d9f69fd86bbf90a4e4d52b4c5c53eacfa6dfc0bfdef85bfd94f095e0bebe4ebd",
    "ngc": "54abea0b57b0a103831bfc7a8e3a99a23acfbf4bb581fcf3d8af539cbb826c84",
    "addendum": "c93f983dda6780b76b7b2e9271a856a892627710148a982ee98101a54c642fdd",
}

TYPES = {
    "*Ass": "Stellar association",
    "OCl": "Open cluster",
    "GCl": "Globular cluster",
    "Cl+N": "Cluster with nebula",
    "G": "Galaxy",
    "GPair": "Galaxy pair",
    "GTrpl": "Galaxy triplet",
    "GGroup": "Galaxy group",
    "PN": "Planetary nebula",
    "HII": "H II region",
    "DrkN": "Dark nebula",
    "EmN": "Emission nebula",
    "Neb": "Nebula",
    "RfN": "Reflection nebula",
    "SNR": "Supernova remnant",
}


def checked_rows(path, name, delimiter=","):
    with path.open("rb") as source:
        if hashlib.file_digest(source, "sha256").hexdigest() != SOURCES[name]:
            raise ValueError(f"Unexpected {name} snapshot or corrupt download")
    with path.open(encoding="utf-8-sig", newline="") as source:
        yield from csv.DictReader(source, delimiter=delimiter)


def finite_number(value):
    if not value:
        return None
    number = float(value)
    return number if math.isfinite(number) else None


def star_rows(rows):
    output = []
    for row in rows:
        id_ = int(row["id"])
        magnitude = finite_number(row["mag"])
        if id_ == 0 or magnitude is None or magnitude > 7.0:
            continue
        hip = row["hip"]
        label = row["proper"] or row["bf"] or (f"HIP {hip}" if hip else f"HYG {id_}")
        distance = finite_number(row["dist"])
        # HYG uses a sentinel at 100000 pc for absent/dubious parallax.
        if distance is not None and not 0 < distance < 100000:
            distance = None
        output.append([id_, label, hip, float(row["ra"]) * 15, float(row["dec"]), magnitude, distance])
    return sorted(output, key=lambda row: (row[5], row[0]))


def dso_id(s):
    return re.sub(r"^(NGC|IC|M(?=\d))0+(?=\d)", r"\1", s)


def angle(text, hours=False):
    first, minutes, seconds = text.split(":")
    amount = abs(int(first)) + int(minutes) / 60 + float(seconds) / 3600
    return round(amount * (15 if hours else -1 if first.startswith("-") else 1), 7)


def deep_sky_rows(rows):
    output = []
    ids = set()
    for row in rows:
        id_ = dso_id(row["Name"])
        if id_ == "B033":
            # The app already ships the Horsehead as a photo-backed extra.
            continue
        kind = TYPES.get(row["Type"])
        if id_ == "M40" and row["Type"] == "**":
            kind = "Double star"
        if kind is None or not row["RA"] or not row["Dec"]:
            continue
        if id_ in ids:
            raise ValueError(f"Duplicate catalog ID: {id_}")
        ids.add(id_)
        messier = f'M{int(row["M"])}' if row["M"] else ""
        common = row["Common names"].split(",")[0].strip()
        # Existing NGC/IC marker labels use their ID when not Messier,
        # retaining the primary common name as a search alias.
        named_addendum = not id_.startswith(("NGC", "IC"))
        label = (common or messier or id_) if messier or named_addendum else id_
        aliases = (messier, id_) if messier else (id_, common)
        alias = " · ".join(dict.fromkeys(a for a in aliases if a and a != label))
        major = finite_number(row["MajAx"])
        minor = finite_number(row["MinAx"])
        output.append([
            id_, label, alias, angle(row["RA"], hours=True), angle(row["Dec"]),
            finite_number(row["V-Mag"]), kind,
            major if major is not None and major > 0 else None,
            minor if minor is not None and minor > 0 else None,
        ])
    return sorted(output, key=lambda row: (math.inf if row[5] is None else row[5], row[0]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for source in SOURCES:
        parser.add_argument(source, type=Path)
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parents[1] / "assets")
    args = parser.parse_args()
    outputs = {
        "sky_stars.json": star_rows(checked_rows(args.hyg, "hyg")),
        "sky_deep_sky.json": deep_sky_rows(
            row for source in ("ngc", "addendum")
            for row in checked_rows(getattr(args, source), source, ";")
        ),
    }
    for name, rows in outputs.items():
        (args.output / name).write_text(
            json.dumps(rows, separators=(",", ":"), ensure_ascii=False, allow_nan=False) + "\n",
            encoding="utf-8",
        )
        print(f"{name}: {len(rows):,} entries")


if __name__ == "__main__":
    main()
