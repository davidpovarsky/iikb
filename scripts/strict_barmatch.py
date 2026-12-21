#!/usr/bin/env python3
"""Validate complete paired AppleBar captures against a frozen synthetic manifest.

Exit 0 validates this comparison's data contract, not prediction parity or release.
An observed empty bar is @EMPTY@; missing accessibility observations must fail.
Order metadata binds each capture's SHA-256 to its verified ordering provenance.
Visual order reports slot 1 separately and cannot establish a ranked top-1 hit.
Only explicitly quoted prefixes identify literals in this legacy text format.
The collector must mark Niv literals explicitly; text equality is insufficient.
"""
import argparse
import hashlib
import json
import sys
import unicodedata
from pathlib import Path

EMPTY = "@EMPTY@"
STAGES = ("next", "prefix1", "prefix2")


def norm(text):
    return unicodedata.normalize("NFC", text.strip().lower().replace("’", "'"))


def units(word):
    """The legacy collector's Hebrew/Latin character contract, including marks."""
    result = []
    for char in word:
        category = unicodedata.category(char)
        name = unicodedata.name(char, "")
        if category.startswith("M"):
            if not result or not result[-1][0].isalpha():
                raise ValueError("unsupported combining mark in manifest")
            result[-1] += char
        elif char.isascii() and not char.isspace() and category[0] != "C":
            result.append(char)
        elif category.startswith("L") and name.startswith(("HEBREW", "LATIN")):
            result.append(char)
        elif char in "׳״־":
            result.append(char)
        else:
            raise ValueError("unsupported grapheme in manifest; use the structured collector")
    return result


def expected_rows(segments):
    rows = {}
    for i, line in enumerate(segments.splitlines()):
        words = line.split()
        if not words:
            raise ValueError(f"empty manifest segment: {i}")
        for j, original in enumerate(words):
            word = norm(original)
            if "|" in word or "," in word or word == norm(EMPTY):
                raise ValueError(f"reserved separator in manifest: {(i, j)}")
            units(word)
            rows[(i, j)] = word
    if not rows:
        raise ValueError("empty manifest")
    return rows


def parse_capture(text, expected, name):
    rows = {}
    sequence = tuple(expected)
    for n, line in enumerate(text.splitlines(), 1):
        f = line.split("|")
        if len(f) < 4:
            raise ValueError(f"{name}:{n}: truncated record")
        try:
            key = (int(f[0]), int(f[1]))
        except ValueError as exc:
            raise ValueError(f"{name}:{n}: invalid row identity") from exc
        if key in rows:
            raise ValueError(f"{name}:{n}: duplicate row {key}")
        if key not in expected:
            raise ValueError(f"{name}:{n}: unexpected row {key}")
        if key != sequence[len(rows)]:
            raise ValueError(f"{name}:{n}: out-of-order row {key}")
        word = norm(f[2])
        if word != expected[key]:
            raise ValueError(f"{name}:{n}: target mismatch at {key}")
        characters = units(word)
        stages = 1 + min(2, len(characters))
        if len(f) != 3 + stages:
            raise ValueError(f"{name}:{n}: missing or extra stage at {key}")
        bars = []
        for stage, raw in enumerate(f[3:]):
            if raw == EMPTY:
                bars.append([])
                continue
            if not raw.strip():
                raise ValueError(f"{name}:{n}: ambiguous empty capture at {key}, stage {stage}")
            labels = [norm(x) for x in raw.split(",")]
            if any(not x or x == norm(EMPTY) for x in labels):
                raise ValueError(f"{name}:{n}: invalid label at {key}, stage {stage}")
            if len(labels) > 3:
                raise ValueError(f"{name}:{n}: more than three visible slots at {key}, stage {stage}")
            prefix = "".join(characters[:stage])
            slots = []
            for label in labels:
                literal = stage > 0 and label in ('"' + prefix + '"', "“" + prefix + "”")
                slots.append(None if literal else label)
            bars.append(slots)
        rows[key] = bars
    missing = set(expected) - set(rows)
    if missing:
        raise ValueError(f"{name}: {len(missing)} missing rows; first {min(missing)}")
    return rows


def validate_order(metadata, apple_text, niv_text):
    if not isinstance(metadata, dict) or set(metadata) != {"apple", "niv"}:
        raise ValueError("explicit Apple and Niv order metadata required")
    for name, capture in (("apple", apple_text), ("niv", niv_text)):
        record = metadata[name]
        if not isinstance(record, dict) or set(record) != {"kind", "provenance", "sha256"}:
            raise ValueError(f"{name}: invalid order metadata")
        if record["kind"] not in ("visual-ltr", "visual-rtl", "ranked"):
            raise ValueError(f"{name}: unknown ordering; AX traversal is not rank evidence")
        if not isinstance(record["provenance"], str) or not record["provenance"].strip():
            raise ValueError(f"{name}: ordering provenance required")
        if record["sha256"] != hashlib.sha256(capture.encode("utf-8")).hexdigest():
            raise ValueError(f"{name}: order metadata does not bind this capture")
    return metadata


def compare(segments, apple_text, niv_text, *, order_metadata=None):
    order = validate_order(order_metadata, apple_text, niv_text)
    expected = expected_rows(segments)
    apple = parse_capture(apple_text, expected, "Apple")
    niv = parse_capture(niv_text, expected, "Niv")
    metrics = {}
    for stage, stage_name in enumerate(STAGES):
        keys = [k for k, word in expected.items() if len(units(word)) > stage]
        if not keys:
            continue
        tally = {
            "n": len(keys), "apple_top1": 0, "niv_top1": 0,
            "apple_slot1": 0, "niv_slot1": 0,
            "apple_top3": 0, "niv_top3": 0,
            "both_top3": 0, "only_apple_top3": 0, "only_niv_top3": 0,
            "neither_top3": 0,
        }
        for key in keys:
            word = expected[key]
            a, b = apple[key][stage], niv[key][stage]
            ah, bh = word in a, word in b
            for name, slots in (("apple", a), ("niv", b)):
                proposals = [label for label in slots if label is not None]
                tally[name + "_slot1"] += int(bool(slots) and slots[0] == word)
                tally[name + "_top1"] += int(bool(proposals) and proposals[0] == word)
            tally["apple_top3"] += int(ah)
            tally["niv_top3"] += int(bh)
            label = ("both_top3" if ah and bh else "only_apple_top3" if ah else
                     "only_niv_top3" if bh else "neither_top3")
            tally[label] += 1
        for name in ("apple", "niv"):
            if order[name]["kind"] != "ranked":
                tally[name + "_top1"] = None
        tally["delta_top3_percentage_points"] = round(
            100 * (tally["niv_top3"] - tally["apple_top3"]) / tally["n"], 4
        )
        metrics[stage_name] = tally
    return {
        "status": "complete_comparison_not_parity_or_release",
        "scope": "legacy_bar_membership_and_verified_order_only",
        "normalization": "NFC, lowercase, U+2019 to ASCII apostrophe",
        "top1_basis": "first nonliteral proposal only when order is explicitly verified as ranked",
        "slot1_basis": "first physical slot in declared visual order; a literal occupies its slot",
        "capture_order": order,
        "unmeasured": ["actual_commit", "default_selected", "false_corrections", "WER", "CER",
                       "keystrokes_saved", "stable_suggestion_latency", "learning"],
        "words": len(expected), "metrics": metrics,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("apple", type=Path)
    parser.add_argument("niv", type=Path)
    parser.add_argument("--order-metadata", type=Path, required=True)
    args = parser.parse_args()
    try:
        report = compare(*(p.read_bytes().decode("utf-8") for p in (
            args.manifest, args.apple, args.niv
        )), order_metadata=json.loads(args.order_metadata.read_bytes().decode("utf-8")))
    except (OSError, UnicodeError, ValueError, TypeError) as exc:
        print(f"INCOMPLETE_COMPARISON: {exc}", file=sys.stderr)
        return 2
    print(json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
