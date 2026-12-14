#!/usr/bin/env python3
"""Prepare and train one frozen HebDB/Tatoeba KenLM experiment."""
import argparse
import bz2
import collections
import datetime
import gzip
import hashlib
import json
import math
import os
from pathlib import Path
import re
import resource
import shutil
import subprocess
import sys
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
REMOVE = dict.fromkeys([*range(0x591, 0x5BE), 0x5BF, 0x5C1, 0x5C2, 0x5C4, 0x5C5, 0x5C7])
WORD = re.compile(r"[א-ת]+(?:[׳״'][א-ת]+)*[׳']?")
BOUNDARY = re.compile(r"[.!?׃;\n]+")

def sha(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()

def sequences(line):
    line = line.translate(REMOVE).replace("’", "׳").replace("‘", "׳")
    line = re.sub(r'(?<=[א-ת])"(?=[א-ת])', "״", line)
    line = re.sub(r"(?<=[א-ת])'(?=[א-ת])", "׳", line)
    for part in BOUNDARY.split(line):
        words = WORD.findall(part)
        if 2 <= len(words) <= 150 and max(map(len, words)) <= 32:
            yield words

def digest(words):
    return hashlib.blake2b(" ".join(words).encode(), digest_size=12, person=b"niv-context-v3").digest()

def episode_bucket(source, name):
    return int(hashlib.sha256((source + name).encode()).hexdigest(), 16) % 10

def prepare(source, legacy, out, recipe):
    index_path = source / "modern-text-acquisition-index01.json"
    for path, expected in [
        (index_path, recipe["acquisition_index_sha256"]),
        (source / "modern-text-recipe-01.json", recipe["source_recipe_sha256"]),
        (source / "LICENSE.cc-by-4.0", recipe["license_sha256"]),
        (legacy / "selected-source/tatoeba-heb-detailed.tsv.bz2", recipe["tatoeba_sha256"]),
    ]:
        if sha(path) != expected:
            raise ValueError("Pinned input differs: " + str(path))
    index = json.loads(index_path.read_text())
    assert index["complete"] and len(index["items"]) == 29
    stats = collections.Counter()
    train_hebrew = {}
    evaluation_by_episode = collections.defaultdict(list)
    episode_roles = {}
    seen_segments = set()
    for item in index["items"]:
        number = item["url"].rsplit("/", 1)[1].replace(".parquet", "")
        path = source / (item["config"] + "-" + number + "-text.jsonl.gz")
        assert sha(path) == item["gzipSHA256"]
        count = 0
        for line in gzip.open(path, "rt", encoding="utf8"):
            row = json.loads(line)
            count += 1
            raw = row["raw"]
            origin = row["source"] + raw["fname"]
            bucket = episode_bucket(row["source"], raw["fname"])
            episode = hashlib.sha256(origin.encode()).hexdigest()
            episode_roles[episode] = bucket
            stats["rows_bucket_" + str(bucket)] += 1
            if bucket == 1:
                continue
            if row["is_raw"] or not isinstance(row["score"], (int, float)) or not math.isfinite(row["score"]):
                stats["invalid_pre_or_score"] += 1
                continue
            if row["score"] < recipe["quality_score_min"]:
                stats["below_score"] += 1
                continue
            segment = (row["source"], raw["fname"], row["fname"])
            if segment in seen_segments:
                stats["duplicate_segment"] += 1
                continue
            seen_segments.add(segment)
            for position, words in enumerate(sequences(row["text"])):
                sentence = " ".join(words)
                if bucket != 0:
                    train_hebrew.setdefault(sentence, episode)
                    stats["training_sequences_before_dedup"] += 1
                    continue
                if len(words) < 5:
                    continue
                identity = json.dumps([*segment, position], ensure_ascii=False, separators=(",", ":"))
                order = hashlib.sha256(identity.encode()).hexdigest()
                at = 4 + int(order, 16) % (len(words) - 4)
                evaluation_by_episode[episode].append((order, words[:at], words[at], sentence))
        assert count == item["rows"]
    episodes = sorted(evaluation_by_episode)
    ordered = {e: sorted(evaluation_by_episode[e]) for e in episodes}
    samples, sample_map, patterns = [], [], set()
    offset = 0
    while len(samples) < 500:
        added_or_skipped = False
        for episode in episodes:
            if offset >= len(ordered[episode]):
                continue
            added_or_skipped = True
            order, context, target, sentence = ordered[episode][offset]
            key = tuple(context[-4:] + [target])
            if key in patterns:
                continue
            patterns.add(key)
            samples.append({"domain": "modern", "context": " ".join(context) + " ", "target": target})
            sample_map.append({"episode_sha256": episode, "case_sha256": order, "sentence_sha256": hashlib.sha256(sentence.encode()).hexdigest()})
            if len(samples) == 500:
                break
        if not added_or_skipped:
            break
        offset += 1
    assert samples
    sample_path = out / "hebdb-development.json"
    sample_path.write_text(json.dumps(samples, ensure_ascii=False, separators=(",", ":")) + "\n")
    (out / "hebdb-development-identities.json").write_text(json.dumps(sample_map, indent=2) + "\n")
    def contaminated(sentence):
        words = sentence.split()
        return any(tuple(words[i:i + 5]) in patterns for i in range(max(0, len(words) - 4)))
    hebdb = {}
    for sentence, episode in train_hebrew.items():
        assert episode_roles[episode] not in (0, 1)
        if contaminated(sentence):
            stats["hebdb_removed_evaluation_ngram"] += 1
        else:
            hebdb[sentence] = len(sentence.split())
    tatoeba = {}
    seen = set()
    with bz2.open(legacy / "selected-source/tatoeba-heb-detailed.tsv.bz2", "rt", encoding="utf8") as lines:
        for line in lines:
            columns = line.rstrip("\n").split("\t")
            if len(columns) < 3 or columns[1] != "heb":
                continue
            for words in sequences(columns[2]):
                hashed = digest(words)
                if hashed in seen:
                    continue
                seen.add(hashed)
                if int.from_bytes(hashed[:4], "little") % 20 in (0, 1):
                    stats["tatoeba_excluded_v3_partitions"] += 1
                    continue
                sentence = " ".join(words)
                if sentence in train_hebrew:
                    stats["tatoeba_cross_source_duplicate"] += 1
                elif contaminated(sentence):
                    stats["tatoeba_removed_evaluation_ngram"] += 1
                else:
                    tatoeba[sentence] = len(words)
    totals = {"hebdb": sum(hebdb.values()), "tatoeba": sum(tatoeba.values())}
    assert min(totals.values()) > 0
    target = min(totals.values())
    thresholds = {k: (1 << 256) * target // v for k, v in totals.items()}
    train = out / "train.txt"
    retained = collections.Counter()
    with train.open("x", encoding="utf8") as f:
        for label, rows in [("hebdb", hebdb), ("tatoeba", tatoeba)]:
            for sentence, tokens in sorted(rows.items()):
                selection = int(hashlib.sha256((label + sentence).encode()).hexdigest(), 16)
                if selection >= thresholds[label]:
                    continue
                assert not contaminated(sentence)
                f.write(sentence + "\n")
                retained[label + "_rows"] += 1
                retained[label + "_tokens"] += tokens
    shutil.copy2(source / "LICENSE.cc-by-4.0", out / "HebDB-LICENSE.txt")
    shutil.copy2(source / "README.pinned.md", out / "HebDB-README.md")
    shutil.copy2(legacy / "selected-build/he-tatoeba-attribution.txt", out / "he-tatoeba-attribution.txt")
    result = {
        "stats": dict(stats), "episodes": len(episode_roles),
        "episode_buckets": dict(collections.Counter(str(b) for b in episode_roles.values())),
        "eligible_token_totals": totals, "balance_target_tokens": target,
        "balance_thresholds": {k: str(v) for k, v in thresholds.items()},
        "training": dict(retained), "training_bytes": train.stat().st_size, "training_sha256": sha(train),
        "evaluation_rows": len(samples), "evaluation_episodes": len({x["episode_sha256"] for x in sample_map}),
        "evaluation_sha256": sha(sample_path), "train_evaluation_effective5_overlap": 0,
        "bucket1_text_tokenized": False, "heldout_keyboard_read": False,
        "peak_preparation_rss_kib": resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,
    }
    return result

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--legacy", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--prepare-only", action="store_true")
    args = parser.parse_args()
    recipe_path = HERE / "recipe.json"
    recipe = json.loads(recipe_path.read_text())
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    manifest = {
        "schema": "niv-hebdb-training/1", "started": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "source_commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
        "recipe_sha256": sha(recipe_path), "script_sha256": sha(Path(__file__)),
        "source": str(args.source), "recipe": recipe, "commands": [],
    }
    def save():
        (out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    save()
    manifest["prepared"] = prepare(args.source, args.legacy, out, recipe)
    save()
    print(json.dumps({"phase": "prepared", "result": manifest["prepared"]}), flush=True)
    if args.prepare_only:
        return
    tools = args.legacy / "kenlm-build/bin"
    env = dict(os.environ)
    env["LD_LIBRARY_PATH"] = str((args.legacy / "deps/usr/lib/x86_64-linux-gnu").resolve())
    manifest["tool_sha256"] = {n: sha(tools / n) for n in ["lmplz", "build_binary"]}
    def limited():
        resource.setrlimit(resource.RLIMIT_AS, (2 * 1024**3, 2 * 1024**3))
        resource.setrlimit(resource.RLIMIT_FSIZE, (256 * 1024**2, 256 * 1024**2))
    def run(command, label, stdin=None, stdout=None):
        record = {"label": label, "command": list(map(str, command))}
        manifest["commands"].append(record); save()
        before = time.monotonic()
        with (out / (label + ".log")).open("w") as log:
            p = subprocess.run(command, env=env, stdin=stdin, stdout=stdout or log, stderr=log,
                               timeout=300, preexec_fn=limited)
        record.update(returncode=p.returncode, seconds=time.monotonic() - before,
                      child_peak_rss_kib=resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss)
        save()
        if p.returncode:
            raise RuntimeError("Original tool failed; retained " + label + ".log")
    sort = out / "sort"; sort.mkdir()
    arpa = out / "he-hebdb.arpa"; model = out / "he-modern.klm"; contexts = out / "he-modern-kenlm.contexts"
    with (out / "train.txt").open("rb") as source, arpa.open("xb") as dest:
        run([str(tools / "lmplz"), "-o", "5", "-S", "768M", "-T", str(sort),
             "--prune", "0", "1", "2", "3", "4"], "lmplz", stdin=source, stdout=dest)
    run([str(tools / "build_binary"), "-q", "8", "-b", "8", "-a", "64", "trie", str(arpa), str(model)], "build_binary")
    extractor = ROOT / "scripts/hanlin-hebrew/unified-fusion/build_continuations.py"
    manifest["continuations_script_sha256"] = sha(extractor)
    run([sys.executable, str(extractor), str(arpa), str(contexts)], "continuations")
    manifest["artifacts"] = {p.name: {"bytes": p.stat().st_size, "sha256": sha(p)} for p in [model, contexts, arpa]}
    manifest["proposal_index"] = json.loads((out / "continuations.log").read_text())
    manifest["finished"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    save()
    print(json.dumps({"phase": "built", "artifacts": manifest["artifacts"], "proposals": manifest["proposal_index"]}), flush=True)

if __name__ == "__main__":
    main()
