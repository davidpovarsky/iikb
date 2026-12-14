#!/usr/bin/env python3
"""Read-only stage audit of the pinned, previously published development receipt.

This does not train a model, modify resources, run confirmation, or choose weights.
Python readers mirror the HXL2/HXC lookup and max-heap semantics in KeyboardCore.
Their target-presence union must match every original native receipt row.
"""
import argparse
import collections
import hashlib
import json
import math
import mmap
import os
from pathlib import Path
import re
import struct
import subprocess
import time

REFERENCE_SHA = "d075605ff9d90bf8792205ec46790e99b3e0c8759e19e21993853505690e564c"


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def normalized(text):
    if not any(0x05D0 <= ord(c) <= 0x05EA for c in text):
        return text
    output = []
    for c in text:
        n = ord(c)
        if 0x0591 <= n <= 0x05BD or n in [0x05BF, 0x05C1, 0x05C2, 0x05C4, 0x05C5, 0x05C7]:
            continue
        if n in [0x27, 0x2019, 0x2018]:
            c = "\u05f3"
        elif n in [0x22, 0x201C, 0x201D]:
            c = "\u05f4"
        output.append(c)
    return "".join(output)


def hebrew(word):
    value = normalized(word)
    return bool(value) and all(0x05D0 <= ord(c) <= 0x05EA or ord(c) in [0x05F3, 0x05F4] for c in value)


class Heap:
    """Same strict-priority comparisons and tie behavior as Decoder.swift."""
    def __init__(self):
        self.items = []

    def push(self, element, priority):
        self.items.append((priority, element))
        child = len(self.items) - 1
        while child:
            parent = (child - 1) // 2
            if self.items[parent][0] >= self.items[child][0]:
                break
            self.items[parent], self.items[child] = self.items[child], self.items[parent]
            child = parent

    def pop(self):
        if not self.items:
            return None
        self.items[0], self.items[-1] = self.items[-1], self.items[0]
        top = self.items.pop()[1]
        parent = 0
        while True:
            left, right, largest = 2 * parent + 1, 2 * parent + 2, parent
            if left < len(self.items) and self.items[left][0] > self.items[largest][0]:
                largest = left
            if right < len(self.items) and self.items[right][0] > self.items[largest][0]:
                largest = right
            if largest == parent:
                break
            self.items[parent], self.items[largest] = self.items[largest], self.items[parent]
            parent = largest
        return top


class HXL:
    def __init__(self, path):
        self.file = open(path, "rb")
        self.data = mmap.mmap(self.file.fileno(), 0, access=mmap.ACCESS_READ)
        assert self.data[:4] == b"HXL2"
        self.count, length = struct.unpack_from("<II", self.data, 4)
        self.base = (12 + length + 7) // 8 * 8
        assert self.base + 8 * self.count <= len(self.data)
        self.letters = self.data[12:12 + length].decode().splitlines()
        self.codes = {c: i for i, letter in enumerate(self.letters) for c in [letter, letter.upper()] if len(c) == 1}

    def byte(self, node, offset):
        return self.data[self.base + 8 * node + offset]

    def children(self, node):
        child = struct.unpack_from("<I", self.data, self.base + 8 * node + 4)[0]
        while child:
            assert child < self.count
            yield child
            if self.byte(child, 3) & 1:
                return
            child += 1

    def contains(self, word):
        node = 0
        for c in word:
            code = self.codes.get(c)
            if code is None:
                return False
            node = next((child for child in self.children(node) if self.byte(child, 0) == code), None)
            if node is None:
                return False
        return self.byte(node, 1) != 0

    def most_frequent(self, limit):
        heap, result = Heap(), []
        heap.push((0, "", False), -self.byte(0, 2))
        while len(result) < limit:
            entry = heap.pop()
            if entry is None:
                break
            node, spelling, terminal = entry
            if terminal:
                if self.byte(node, 3) & 2:
                    spelling = spelling[:1].upper() + spelling[1:]
                result.append(spelling)
                continue
            q = self.byte(node, 1)
            if q:
                heap.push((node, spelling, True), -q)
            for child in self.children(node):
                heap.push((child, spelling + self.letters[self.byte(child, 0)], False), -self.byte(child, 2))
        return result


class HXC:
    def __init__(self, path):
        self.file = open(path, "rb")
        self.data = mmap.mmap(self.file.fileno(), 0, access=mmap.ACCESS_READ)
        assert self.data[:4] in [b"HXC1", b"HXC2"]
        self.weighted = self.data[:4] == b"HXC2"
        self.count = self.offset(4)
        self.base = 8 + 4 * (self.count + 1)
        assert self.offset(8) == 0
        assert self.base + self.offset(8 + 4 * self.count) == len(self.data)

    def offset(self, at):
        return struct.unpack_from("<I", self.data, at)[0]

    def row(self, index):
        start, end = self.base + self.offset(8 + 4 * index), self.base + self.offset(12 + 4 * index)
        return self.data[start:end].decode().split("\t")

    def fields(self, context):
        key = normalized(context).encode()
        lo, hi = 0, self.count
        while lo < hi:
            mid = (lo + hi) // 2
            found = self.row(mid)[0].encode()
            if found < key:
                lo = mid + 1
            else:
                hi = mid
        if lo == self.count:
            return []
        row = self.row(lo)
        return [v for v in row[1:] if v] if row[0].encode() == key else []

    def evidence(self, context):
        values = self.fields(context)
        if not self.weighted or len(values) < 2 or len(values) % 2:
            return None
        support, types = map(float, values[:2])
        if not all(math.isfinite(v) and v > 0 for v in [support, types]) or types > support:
            return None
        counts = [(values[i], float(values[i + 1])) for i in range(2, len(values), 2)]
        if any(not math.isfinite(n) or n <= 0 for _, n in counts):
            return None
        if len({w for w, _ in counts}) != len(counts) or sum(n for _, n in counts) > support or len(counts) > types:
            return None
        return support, types, counts

    def domain_proposals(self, keys, domain):
        metadata = self.evidence("@" + domain)
        if not metadata:
            return set()
        words = set()
        for key in keys:
            row = self.evidence(domain + "|" + key)
            if row:
                words.update(w for w, _ in row[2])
        return words


def context_keys(text):
    # Every context in the pinned receipt is Hebrew letters/spaces only.
    # For that admitted shape this is exactly Words.context + hebrewKeys.
    assert all(c == " " or 0x05D0 <= ord(c) <= 0x05EA for c in text)
    if text and not text.endswith(" "):
        return []
    words = text.split()
    if not words:
        return ["<s>"]
    keys = [" ".join(words[-size:]) for size in range(1, min(len(words), 4) + 1)]
    if len(words) < 4:
        keys.append("<s> " + " ".join(words))
    return keys


def query_model(binary, model, sequences, out, label, env):
    text = "".join(" ".join(tokens) + "\n" for tokens in sequences)
    (out / (label + ".input.txt")).write_text(text)
    command = [str(binary), "-n", "-l", "lazy", "-v", "word", "-v", "sentence", str(model)]
    start = time.monotonic()
    result = subprocess.run(command, input=text, text=True, capture_output=True, env=env, timeout=30)
    (out / (label + ".stdout.log")).write_text(result.stdout)
    (out / (label + ".stderr.log")).write_text(result.stderr)
    (out / (label + ".execution.json")).write_text(json.dumps({
        "command": command, "exit": result.returncode, "seconds": time.monotonic() - start,
        "lines": len(sequences), "query_sha256": sha(binary), "model_sha256": sha(model),
    }, indent=2) + "\n")
    assert result.returncode == 0, result.stderr
    lines = result.stdout.splitlines()
    assert len(lines) == len(sequences), (len(lines), len(sequences))
    parsed = []
    for tokens, line in zip(sequences, lines):
        values = re.findall(r"([^ \t=]+)=(\d+)\s+(\d+)\s+(\S+)", line)
        assert [v[0] for v in values] == tokens, "Query output token mismatch"
        parsed.append([{"id": int(v[1]), "matched_order": int(v[2]), "log10": float(v[3])} for v in values])
    return parsed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--query", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    reference = args.root / "scripts/hanlin-hebrew/context-development/receipts/pool-candidate.json"
    assert sha(reference) == REFERENCE_SHA, "Only the pinned public development receipt is admitted"
    receipt = next(r for r in json.loads(reference.read_text()) if r["domain"] == "modern" and r["mode"] == "modern")
    rows = receipt["diagnostics"]
    assert len(rows) == receipt["total"]
    args.output.mkdir(parents=True, exist_ok=False)
    resources = args.root / "Packages/KeyboardModules/Sources/KeyboardStore/Resources/Languages"
    paths = {name: resources / name for name in [
        "he-modern-expanded.lexicon", "he-mixed-expanded.lexicon",
        "he-context-v3.contexts", "he-context-expanded.contexts",
        "he-modern-kenlm.contexts", "he-modern.klm",
    ]}
    modern, shared = HXL(paths["he-modern-expanded.lexicon"]), HXL(paths["he-mixed-expanded.lexicon"])
    corpus, additional = HXC(paths["he-context-v3.contexts"]), HXC(paths["he-context-expanded.contexts"])
    proposals = HXC(paths["he-modern-kenlm.contexts"])
    lexical = {normalized(w) for w in modern.most_frequent(40)}
    def eligible(word):
        word = normalized(word)
        return hebrew(word) and len(word) <= 48 and modern.contains(word)
    staged, requests, positions = [], [], []
    for number, row in enumerate(rows):
        target, keys = row["target"], context_keys(row["context"])
        raw = {
            "lexicon": lexical,
            "corpus": corpus.domain_proposals(keys, "modern"),
            "additionalCorpus": additional.domain_proposals(keys, "modern"),
        }
        full = {w for key in keys for w in proposals.fields(key)}
        limited = {w for key in keys for w in proposals.fields(key)[:12]}
        valid = {w for w in limited if shared.contains(w)}
        raw["kenLM"] = valid
        present = {name: target in {normalized(w) for w in words if eligible(w)} for name, words in raw.items()}
        match = any(present.values())
        assert match == row["candidate"], ("Native pool presence differs", number)
        item = {
            "number": number, "row_sha256": hashlib.sha256(json.dumps({"context": row["context"], "target": target}, ensure_ascii=False, sort_keys=True).encode()).hexdigest(),
            "modern_vocabulary": modern.contains(target), "shared_vocabulary": shared.contains(target),
            "shape_eligible": hebrew(target) and len(target) <= 48,
            "keys": len(keys), "kenlm_index_full": target in full, "kenlm_index_after12": target in limited,
            "kenlm_after_shared_validation": target in valid, "sources": present,
            "native_pool": row["candidate"], "native_top3": target in row["cold"],
        }
        requests.append([target])
        positions.append((number, "unigram", None))
        for key in keys:
            requests.append(key.split() + [target])
            positions.append((number, "context", key))
        staged.append(item)
    env = dict(os.environ)
    deps = args.root / "build/conversation-model-v1/deps/usr/lib/x86_64-linux-gnu"
    env["LD_LIBRARY_PATH"] = str(deps) + os.pathsep + env.get("LD_LIBRARY_PATH", "")
    native = query_model(args.query, paths["he-modern.klm"], requests, args.output, "kenlm", env)
    reruns, remap = [], []
    for at, ((number, kind, key), tokens, result) in enumerate(zip(positions, requests, native)):
        if kind == "context":
            unknown = [i for i, value in enumerate(result[:-1]) if value["id"] == 0]
            if unknown:
                reruns.append(tokens[unknown[-1] + 1:])
                remap.append(at)
    if reruns:
        reset_results = query_model(args.query, paths["he-modern.klm"], reruns, args.output, "kenlm-reset-after-unknown", env)
        for at, result in zip(remap, reset_results):
            native[at] = result
    for (number, kind, _), result in zip(positions, native):
        target = result[-1]
        item = staged[number]
        if kind == "unigram":
            item["kenlm_vocabulary"] = target["id"] != 0
            item["kenlm_unigram_log10"] = target["log10"]
        else:
            item.setdefault("kenlm_context_matches", []).append({
                "matched_order": target["matched_order"], "log10": target["log10"],
            })
    ranking_requests, ranking_groups = [], []
    for (number, kind, key), result in zip(positions, native):
        if kind != "context" or staged[number]["kenlm_index_full"]:
            continue
        key_words = key.split()
        if result[-1]["matched_order"] != len(key_words) + 1:
            continue
        offered = proposals.fields(key)
        start = len(ranking_requests)
        ranking_requests.extend(key_words + [word] for word in offered)
        ranking_groups.append((number, len(key_words), start, len(offered), result[-1]["log10"]))
    if ranking_requests:
        retained = query_model(args.query, paths["he-modern.klm"], ranking_requests, args.output, "kenlm-retained-boundary", env)
        for number, order, start, size, target_score in ranking_groups:
            scores = [r[-1]["log10"] for r in retained[start:start + size]]
            staged[number].setdefault("missing_full_ngram_boundaries", []).append({
                "context_order": order, "retained": size,
                "higher": sum(score > target_score for score in scores),
                "equal": sum(score == target_score for score in scores),
                "lower": sum(score < target_score for score in scores),
            })
    counts = collections.Counter()
    for item in staged:
        item["kenlm_max_context_order"] = max((r["matched_order"] for r in item.get("kenlm_context_matches", [])), default=0)
        if item["native_pool"]:
            category = "shown_in_native_top3" if item["native_top3"] else "present_but_below_top3"
        elif not item["shape_eligible"] or not item["modern_vocabulary"] or not item["shared_vocabulary"]:
            category = "vocabulary_or_mode_validation"
        elif item["kenlm_index_full"] and not item["kenlm_index_after12"]:
            category = "runtime_kenlm_quota"
        elif not item["kenlm_vocabulary"]:
            category = "kenlm_vocabulary_oov"
        elif item["kenlm_max_context_order"] >= 2:
            boundaries = item.get("missing_full_ngram_boundaries", [])
            capped = boundaries and all(b["retained"] == 12 and b["higher"] + b["equal"] == 12 for b in boundaries)
            category = "kenlm_context_ngram_below_index_cap" if capped else "kenlm_context_ngram_absent_from_proposal_index"
        else:
            category = "kenlm_unigram_only_no_contextual_proposal"
        item["category"] = category
        counts[category] += 1
    lengths, orders, terms, noncanonical_keys = collections.Counter(), collections.Counter(), set(), 0
    for index in range(proposals.count):
        key, *words = proposals.row(index)
        lengths[len(words)] += 1
        orders[len(key.split())] += 1
        terms.update(words)
        noncanonical_keys += normalized(key) != key
    noncanonical_words = [w for w in terms if normalized(w) != w]
    normalization_rejections = sum(not shared.contains(w) and shared.contains(normalized(w)) for w in noncanonical_words)
    summary = {
        "reference_sha256": sha(reference), "rows": len(rows), "native_pool_agreement": len(rows),
        "native_pool_hits": sum(r["native_pool"] for r in staged), "native_top3": sum(r["native_top3"] for r in staged),
        "categories": dict(counts), "source_target_hits": {source: sum(r["sources"][source] for r in staged) for source in raw},
        "modern_vocabulary_oov": sum(not r["modern_vocabulary"] for r in staged),
        "shared_vocabulary_oov": sum(not r["shared_vocabulary"] for r in staged),
        "kenlm_vocabulary_oov": sum(not r["kenlm_vocabulary"] for r in staged),
        "kenlm_context_order_histogram": dict(collections.Counter(r["kenlm_max_context_order"] for r in staged)),
        "model_queries_reset_after_unknown": len(reruns),
        "missing_full_ngram_boundaries": {
            "targets": sum(bool(r.get("missing_full_ngram_boundaries")) for r in staged),
            "rows": len(ranking_groups),
            "retained_candidate_queries": len(ranking_requests),
            "witnesses_with_lower_ranked_retained_candidate": sum(b["lower"] > 0 for r in staged for b in r.get("missing_full_ngram_boundaries", [])),
            "witnesses_below_twelve_retained": sum(b["retained"] < 12 for r in staged for b in r.get("missing_full_ngram_boundaries", [])),
        },
        "proposal_index": {
            "rows": proposals.count, "row_length_histogram": dict(sorted(lengths.items())),
            "context_order_histogram": dict(sorted(orders.items())), "unique_terms": len(terms),
            "noncanonical_keys": noncanonical_keys, "noncanonical_terms": len(noncanonical_words),
            "normalization_before_shared_validation_would_recover_terms": normalization_rejections,
        },
        "latinime_and_symspell": "Correction/partial-word sources; absent from next-word generation by design, not lost by a prior quota.",
        "strict_neural": "Existing mixed-domain network disabled by the strict-mode source contract.",
        "no_training_or_quality_acceptance": True,
    }
    manifest = {
        "reference": {"path": str(reference), "sha256": sha(reference)},
        "resources": {name: {"bytes": path.stat().st_size, "sha256": sha(path)} for name, path in paths.items()},
        "query": {"bytes": args.query.stat().st_size, "sha256": sha(args.query)},
        "script_sha256": sha(__file__),
    }
    for filename, data in [("stages.json", staged), ("summary.json", summary), ("manifest.json", manifest)]:
        (args.output / filename).write_text(json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False) + "\n")
    print(json.dumps(summary, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
