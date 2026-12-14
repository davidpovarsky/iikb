#!/usr/bin/env python3
"""One frozen, training-only finite-verb context recipe; no evaluation inputs."""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import struct
import time

TRAIN_SHA256 = "cfd597fc7a62bed11da59c17eebf27c11b1590e7cd75b4db1fc6a5820b32696a"
LIMITS = {1: 24000, 2: 55000, 3: 30000, 4: 30000}
ROW_MINIMUM = 3
TARGET_LIMIT = 24
ARTIFACT_BUDGET = 8 * 1024 * 1024


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def encode_pack(magic, records):
    payload = bytearray()
    offsets = [0]
    for key in sorted(records, key=lambda value: value.encode("utf8")):
        row = records[key]
        assert row.split(b"\t", 1)[0] == key.encode("utf8")
        payload.extend(row)
        offsets.append(len(payload))
    return magic + struct.pack("<I", len(records)) + struct.pack("<" + "I" * len(offsets), *offsets) + payload


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mapping", required=True, type=Path)
    parser.add_argument("--train", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    assert sha256(args.train) == TRAIN_SHA256
    args.out.mkdir(parents=True, exist_ok=False)
    began = time.monotonic()
    raw_mapping = {}
    class_values = set()
    for line in args.mapping.open(encoding="utf8"):
        row = json.loads(line)
        word = row["word"]
        key = json.dumps(row["verbClass"], ensure_ascii=True, sort_keys=True, separators=(",", ":"))
        assert word not in raw_mapping and "\t" not in word and "\n" not in word
        raw_mapping[word] = key
        class_values.add(key)
    classes = {key: "v" + str(index) for index, key in enumerate(sorted(class_values))}
    mapping = {word: classes[key] for word, key in raw_mapping.items()}
    counts = {n: defaultdict(Counter) for n in LIMITS}
    tokens = 0
    lines = 0
    mapped_transitions = 0
    mapped_types = set()
    for line in args.train.open(encoding="utf8"):
        words = line.split()
        assert 2 <= len(words) <= 150
        lines += 1
        tokens += len(words)
        sequence = ["<s>"] + words
        for position in range(2, len(sequence)):
            previous = sequence[position - 1]
            verb = mapping.get(previous)
            if verb is None:
                continue
            mapped_transitions += 1
            mapped_types.add(previous)
            for length in LIMITS:
                if position < length:
                    continue
                key = " ".join(sequence[position - length:position - 1] + [verb])
                counts[length][key][sequence[position]] += 1
    records = {"@modern": f"@modern\t{tokens}\t1".encode()}
    selected_classes = set()
    stats = {}
    for length, limit in LIMITS.items():
        eligible = [(key, counter, sum(counter.values())) for key, counter in counts[length].items()
                    if sum(counter.values()) >= ROW_MINIMUM]
        selected = sorted(eligible, key=lambda row: (-row[2], row[0].encode("utf8")))[:limit]
        stats[str(length)] = {"observed": len(counts[length]), "eligible": len(eligible), "retained": len(selected)}
        for key, counter, support in selected:
            pairs = sorted(counter.items(), key=lambda row: (-row[1], row[0].encode("utf8")))[:TARGET_LIMIT]
            full = "modern|" + key
            values = [full, str(support), str(len(counter))]
            for word, count in pairs:
                values += [word, str(count)]
            records[full] = "\t".join(values).encode("utf8")
            selected_classes.add(key.split(" ")[-1])
    map_records = {
        word: (word + "\t" + verb).encode("utf8")
        for word, verb in mapping.items() if verb in selected_classes
    }
    assert map_records and len(records) > 1
    map_data = encode_pack(b"HXC1", map_records)
    context_data = encode_pack(b"HXC2", records)
    (args.out / "he-verb-map.contexts").write_bytes(map_data)
    (args.out / "he-verb-context.contexts").write_bytes(context_data)
    (args.out / "classes.json").write_text(
        json.dumps({value: json.loads(key) for key, value in classes.items() if value in selected_classes},
                   ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf8")
    manifest = {
        "recipe": "Finite-verb v1, frozen before quality replay; no parameter sweep.",
        "source": {"train_sha256": TRAIN_SHA256, "mapping_sha256": sha256(args.mapping)},
        "training": {"lines": lines, "tokens": tokens, "mapped_transitions": mapped_transitions,
                     "mapped_training_types": len(mapped_types)},
        "classes": {"all": len(classes), "retained": len(selected_classes), "mapped_forms": len(map_records)},
        "contexts": stats, "limits": LIMITS, "minimum_support": ROW_MINIMUM, "targets_per_row": TARGET_LIMIT,
        "runtime": "Replace the last finite verb only; retain up to three preceding surface words. "
                   "Original HXC2 reliability, cold modern manual next-word only, residual mass after exact corpus.",
        "artifact_budget_bytes": ARTIFACT_BUDGET,
        "artifact_budget_pass": len(map_data) + len(context_data) <= ARTIFACT_BUDGET,
        "artifacts": {name: {"bytes": (args.out / name).stat().st_size, "sha256": sha256(args.out / name)}
                      for name in ["he-verb-map.contexts", "he-verb-context.contexts", "classes.json"]},
        "licensing": {
            "new_recipe_code": "Repository MIT license; does not relicense source data or original lookup port.",
            "morphology_source_and_derived_data": "Dicta Wordlist 070dbcf1cfaeeb65fdaef14a6694351dc7570536; CC BY-NC 4.0.",
            "training_sources": "Existing pinned Tatoeba/Knesset attribution and license notices remain applicable.",
            "status": "Local research only; no distribution or commercial-use clearance inferred."
        },
        "evaluation": "No development, confirmation, or private keyboard inputs read by this recipe.",
        "seconds": time.monotonic() - began,
    }
    (args.out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf8")
    print(json.dumps(manifest))


if __name__ == "__main__":
    main()
