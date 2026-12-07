"""Produce the merged TSV and mapped contexts from the pinned corpus pack."""
from pathlib import Path
import re, subprocess, sys
pack, destination = map(Path, sys.argv[1:3])
destination.mkdir(parents=True, exist_ok=True)
here = Path(__file__).resolve().parent
entries = {}
for line in (pack / "he-rank.tsv").read_text().splitlines():
    word, count = line.split("\t")
    entries[word] = float(count)
for line in (here / "extra-words.tsv").read_text().splitlines():
    word, count = line.split("\t")
    entries.setdefault(word, float(count))
(destination / "he-rank-merged.tsv").write_text("".join(
    f"{word}\t{count:g}\n" for word, count in sorted(entries.items()) if re.fullmatch("[א-ת׳״']+", word)
))
subprocess.run([sys.executable, str(here / "pack_contexts.py"), str(pack / "he-context-ranked.tsv"),
                str(destination / "he.contexts")], check=True)
