#!/usr/bin/env python3
"""Independently audit the frozen experiment inputs, without model inference."""
import argparse
import bz2
import collections
import datetime
import gzip
import hashlib
import json
import math
from pathlib import Path
import re

WORD = re.compile(r"[א-ת]+(?:[׳״'][א-ת]+)*[׳']?")
REMOVE = dict.fromkeys([*range(0x591, 0x5BE), 0x5BF, 0x5C1, 0x5C2, 0x5C4, 0x5C5, 0x5C7])
def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()
def sentences(text):
    text = text.translate(REMOVE).replace("’", "׳").replace("‘", "׳")
    text = re.sub(r'(?<=[א-ת])"(?=[א-ת])', "״", text)
    text = re.sub(r"(?<=[א-ת])'(?=[א-ת])", "׳", text)
    for part in re.split(r"[.!?׃;\n]+", text):
        words = WORD.findall(part)
        if 2 <= len(words) <= 150 and all(len(w) <= 32 for w in words):
            yield " ".join(words)
def overlap(train, rows):
    patterns = {tuple(r["context"].split()[-4:] + [r["target"]]) for r in rows}
    complete = {tuple(r["context"].split() + [r["target"]]) for r in rows}
    keys = patterns | complete
    sizes = sorted(set(map(len, keys)))
    found = set()
    for sentence in train:
        words = sentence.split()
        for size in sizes:
            for i in range(max(0, len(words)-size+1)):
                key = tuple(words[i:i+size])
                if key in keys:
                    found.add(key)
    return {
        "rows": len(rows),
        "full_context_plus_target_overlap_rows": sum(tuple(r["context"].split()+[r["target"]]) in found for r in rows),
        "effective_context_plus_target_overlap_rows": sum(tuple(r["context"].split()[-4:]+[r["target"]]) in found for r in rows),
    }
def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--source", type=Path, required=True)
    ap.add_argument("--legacy", type=Path, required=True)
    ap.add_argument("--work", type=Path, required=True)
    args = ap.parse_args()
    training = args.work / "training"
    manifest = json.loads((training / "manifest.json").read_text())
    recipe = manifest["recipe"]
    assert sha(args.source/"modern-text-acquisition-index01.json") == recipe["acquisition_index_sha256"]
    assert sha(args.source/"LICENSE.cc-by-4.0") == recipe["license_sha256"]
    assert sha(args.legacy/"selected-source/tatoeba-heb-detailed.tsv.bz2") == recipe["tatoeba_sha256"]
    assert sha(training/"train.txt") == manifest["prepared"]["training_sha256"]
    train = (training/"train.txt").read_text().splitlines()
    assert len(train) == len(set(train))
    train_set = set(train)
    origins = {}
    episodes = {}
    training_episodes = set()
    acquisition = json.loads((args.source/"modern-text-acquisition-index01.json").read_text())
    for item in acquisition["items"]:
        number = item["url"].rsplit("/",1)[-1].replace(".parquet","")
        p = args.source/(item["config"]+"-"+number+"-text.jsonl.gz")
        assert sha(p) == item["gzipSHA256"]
        for line in gzip.open(p,"rt",encoding="utf8"):
            row = json.loads(line)
            identity = hashlib.sha256((row["source"]+row["raw"]["fname"]).encode()).hexdigest()
            bucket = int(identity,16)%10
            episodes[identity] = bucket
            if bucket in (0,1):
                continue
            if row["is_raw"] or not isinstance(row["score"],(int,float)) or not math.isfinite(row["score"]) or row["score"] < .3:
                continue
            for sentence in sentences(row["text"]):
                if sentence in train_set:
                    origins[sentence] = "hebdb"
                    training_episodes.add(identity)
    with bz2.open(args.legacy/"selected-source/tatoeba-heb-detailed.tsv.bz2","rt",encoding="utf8") as src:
        for line in src:
            columns = line.rstrip("\n").split("\t")
            if len(columns)<3 or columns[1]!="heb":
                continue
            for sentence in sentences(columns[2]):
                if sentence not in train_set or sentence in origins:
                    continue
                h = hashlib.blake2b(sentence.encode(),digest_size=12,person=b"niv-context-v3").digest()
                assert int.from_bytes(h[:4],"little")%20 not in (0,1)
                origins[sentence] = "tatoeba"
    assert set(origins) == train_set
    counts = collections.Counter()
    for sentence in train:
        source = origins[sentence]
        counts[source+"_rows"] += 1
        counts[source+"_tokens"] += len(sentence.split())
        assert int(hashlib.sha256((source+sentence).encode()).hexdigest(),16) < int(manifest["prepared"]["balance_thresholds"][source])
    assert dict(counts) == manifest["prepared"]["training"]
    new = json.loads((training/"hebdb-development.json").read_text())
    ids = json.loads((training/"hebdb-development-identities.json").read_text())
    assert len(new)==len(ids)==500
    evaluation_episodes = {r["episode_sha256"] for r in ids}
    assert all(episodes[e]==0 for e in evaluation_episodes)
    assert all(episodes[e] not in (0,1) for e in training_episodes)
    assert not evaluation_episodes.intersection(training_episodes)
    audits = {
        "hebdb_episode_development500": overlap(train,new),
        "legacy_public_development500": overlap(train,json.loads((args.work/"public-modern-development-500.json").read_text())),
        "legacy_modern_development70": overlap(train,[r for r in json.loads((args.work/"development.json").read_text()) if r["domain"]=="modern"]),
    }
    assert audits["hebdb_episode_development500"]["effective_context_plus_target_overlap_rows"]==0
    for name, info in manifest["artifacts"].items():
        assert sha(training/name)==info["sha256"] and (training/name).stat().st_size==info["bytes"]
    result = {
        "schema":"niv-hebdb-independent-split-audit/1",
        "utc":datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "audit_script_sha256":sha(Path(__file__)),
        "training_manifest_sha256":sha(training/"manifest.json"),
        "counts":dict(counts),"all_train_rows_provenance_verified":True,
        "training_episodes":len(training_episodes),"evaluation_episodes":len(evaluation_episodes),
        "episode_role_overlap":0,"bucket1_text_tokenized":False,"heldout_keyboard_read":False,
        "overlap":audits,
        "artifacts":manifest["artifacts"],
        "qualification":"No inference or sample filtering; prior development overlap is reported without removal.",
    }
    (args.work/"independent-split-audit.json").write_text(json.dumps(result,indent=2)+"\n")
    print(json.dumps(result))
if __name__=="__main__":
    main()
