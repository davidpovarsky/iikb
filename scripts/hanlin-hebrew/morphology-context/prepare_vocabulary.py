#!/usr/bin/env python3
"""Extract the complete pinned modern lexicon plus fixed training vocabulary."""
import hashlib
import json
from pathlib import Path
import struct
import sys

root = Path(__file__).resolve().parents[3]
out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=False)
source = root / "Packages/KeyboardModules/Sources/KeyboardStore/Resources/Languages/he-modern-expanded.lexicon"
train = root / "build/conversation-model-v1/training-v2/conversation-train.txt"
lex_sha = "c955c41b18638d6f0fab46ff00f376d91e05b7539ce98c14fa2c3fdd817c8e45"
train_sha = "cfd597fc7a62bed11da59c17eebf27c11b1590e7cd75b4db1fc6a5820b32696a"
data = source.read_bytes()
assert hashlib.sha256(data).hexdigest() == lex_sha
assert hashlib.sha256(train.read_bytes()).hexdigest() == train_sha
assert data[:4] == b"HXL2"
nodes, length = struct.unpack_from("<II", data, 4)
letters = data[12:12+length].decode().splitlines()
start = (12+length+7)//8*8
assert start+nodes*8 == len(data)
stack = [(0, "")]
visited = set()
lexicon = set()
while stack:
    index, word = stack.pop()
    assert 0 <= index < nodes and index not in visited
    visited.add(index)
    offset = start+index*8
    if data[offset+1]:
        lexicon.add(word[:1].upper()+word[1:] if data[offset+3] & 2 else word)
    child = struct.unpack_from("<I", data, offset+4)[0]
    while child:
        assert child < nodes
        position = start+child*8
        letter = data[position]
        assert letter < len(letters)
        stack.append((child, word+letters[letter]))
        if data[position+3] & 1:
            break
        child += 1
assert len(visited) == nodes and len(lexicon) == 473960 and "" not in lexicon
training = set()
token_counts = {}
for line in train.open(encoding="utf8"):
    for word in line.split():
        training.add(word)
        token_counts[word] = token_counts.get(word, 0) + 1
words = sorted(lexicon | training, key=lambda word: word.encode())
vocabulary = out / "vocabulary.txt"
vocabulary.write_text("\n".join(words)+"\n")
(out / "modern-lexicon.txt").write_text("\n".join(sorted(lexicon,key=lambda word:word.encode()))+"\n")
(out / "train-token-counts.json").write_text(json.dumps(token_counts,ensure_ascii=False))
manifest = {
    "lexicon_sha256": lex_sha, "train_sha256": train_sha,
    "lexicon_words": len(lexicon), "training_types": len(training), "vocabulary_words":len(words),
    "vocabulary_sha256":hashlib.sha256(vocabulary.read_bytes()).hexdigest(),
    "scope":"Entire pinned modern lexicon and original fixed training vocabulary. No development or confirmation files read.",
}
(out / "vocabulary-manifest.json").write_text(json.dumps(manifest,indent=2)+"\n")
print(json.dumps(manifest))
