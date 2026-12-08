#!/usr/bin/env python
"""Prefix-aware lookup + likelihood ranking for the Dicta Unvocalized Hebrew Wordlist.

The wordlist has no prefixes. This finds, for a (possibly prefixed) surface form, which wordlist
rows it could be — an unprefixed remainder plus a Hebrew prefix (ומהשכלב...) that is grammatically
allowed to attach to that row — and ranks the readings by likelihood. Attachment follows Hebrew
morphological rules (which prefix functions may attach to which part of speech); ranking uses the
`attested` config as a corpus-frequency signal, together with register and spelling cues.

One result per (prefix, prefix-function, wordlist row) — e.g. the definite and interrogative readings
of ה are returned and ranked separately, and distinct wordlist rows are never merged (that is the
wordlist's own concern); only the same reading reached via multiple segmentations is collapsed.

GENRE: pass `genre=` (Modern / Rabbinic / Talmud / ModernPoetry / MedievalPoetry / PreModern). The
genre drives the anchor lookup, the ranking, AND the prefix-attachment rules — aramaic prefixes
(ד/א/ק) and definite-after-preposition (בה/כה/לה) in the rabbinic genres, and the register-specific
verb/copula combinations (medieval kaf, rabbinic kaleb, etc.). Attachment is decided from the
unvocalized form and its morphology.

Usage:
    from huggingface_hub import hf_hub_download
    import importlib.util
    p = hf_hub_download("dicta-il/wordlist", "wordlist_query.py", repo_type="dataset")
    spec = importlib.util.spec_from_file_location("wq", p); wq = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(wq)
    q = wq.WordlistQuery()                 # see cost note below; prints progress (verbose=False to mute)
    for m in q.get_word_options("הגדול"):  # ranked, most likely first — instant once built
        print(m.prefix, m.function, m.row["word"], m.row["lex"], m.row["pos"])

Cost: constructing WordlistQuery() downloads the two parquets once (cached by huggingface_hub) and
then builds an in-memory index over the ~4M-row default config. This one-time build will likely take
a few minutes and a couple of GB of RAM. Queries afterward are instant. The rows
themselves stay in the memory-mapped Arrow table and are materialized on demand, so the index is
lean; build one WordlistQuery and reuse it for the life of the process.

Pass `low_memory=True` to skip the index build entirely: lookups then run as DuckDB scans over the
memory-mapped parquets, so resident RAM stays near the mmap baseline (tens of MB) and startup is
near-instant, at the cost of ~1s per query instead of instant. Good for a long-running GUI
or a memory-constrained box; the default eager mode is better for heavy programmatic querying.

Pass `disk=True` (or `disk="/path/to/index.duckdb"`) for the middle ground: a one-time build of a
persistent, indexed DuckDB file (inverted spelling->id index), then opened read-only with a capped
buffer pool. Resident RAM stays near the low_memory baseline, but queries are index seeks (~tens of
ms) instead of scans (~1s). Best for bulk programmatic lookups where eager's RAM is too much. The
on-disk file (~500 MB) is rebuilt automatically when the dataset content changes (new release); that
one-time build peaks above the steady-state footprint (capped, spills to disk), so it is not itself a
low-memory operation. Call `.close()` to release the file handle (only needed in low_memory/disk mode;
required on Windows before the file can be rebuilt in-process); the instance is unusable afterward.
"""
from dataclasses import dataclass
from enum import Enum
from typing import NamedTuple
import json, importlib.util

try:  # tqdm ships with `datasets`, so it's always available; degrade gracefully just in case
    from tqdm.auto import tqdm
except Exception:
    def tqdm(it, **_): return it

REPO = "dicta-il/wordlist"
MODERN_LIKE = ("Modern", "PreModern")


# Which spelling column of the default table the matched wordform is — i.e. whether it's an expected
# unvocalized spelling of that word-object: the primary maleh `word`, the defective `haser`, or one
# of the alternate `maleh_forms`.
class Spelling(Enum):
    REAL_MALEH = "real_maleh"
    HASER = "haser"
    ALT_MALEH = "alt_maleh"

# One morphological analysis. A NamedTuple so it's hashable (used as an attested-anchor key and a
# dedup key) while still giving the attachment/ranking logic named-field access. Field order is the
# categorical-column order shared by both dataset configs.
class Morph(NamedTuple):
    pos: object; binyan: object; gender: object; number: object; person: object; tense: object
    status: object; suffix_function: object; suffix_gender: object; suffix_number: object; suffix_person: object

MORPH_COLS = Morph._fields

@dataclass
class Match:
    prefix: str            # attached prefix letters ("" if none)
    wordform: str          # the queried spelling that matched (may be the row's word/haser/maleh_form)
    function: dict | None   # the single prefix function this reading uses (None for no prefix)
    row: dict              # the matched default-config wordlist row (decoded)
    morph_anchor: bool     # this exact morphology was attested for (wordform, prefix) in the query genre
    spelling: Spelling = None  # which column the wordform came from (real_maleh / haser / alt_maleh)
    anchor_genres: frozenset = frozenset()  # ALL genres this (wordform, prefix, morph) was attested in


class WordlistQuery:
    low_memory = False   # class defaults: bare __new__ instances (tests) use the eager path
    disk = False

    def __init__(self, repo=REPO, genre="Modern", verbose=True, low_memory=False, disk=False):
        from huggingface_hub import hf_hub_download
        from datasets import load_dataset
        self.genre = genre
        self.disk = disk
        self.low_memory = low_memory or bool(disk)   # disk mode is DuckDB-backed too
        self._log = (lambda m: print(f"[wordlist_query] {m}", flush=True)) if verbose else (lambda m: None)
        pt = hf_hub_download(repo, "prefix-table.json", repo_type="dataset")
        self.prefixes = json.load(open(pt, encoding="utf-8"))

        # LEAN INDEX. The default config has ~4M rows; building a dict per row up front costs minutes
        # and gigabytes. Instead keep the (memory-mapped, columnar) dataset and index only
        # spelling -> [row positions]; a full row dict is materialized on demand by `_row` for the
        # handful of rows a query actually touches.
        self._log("loading default config …")
        self.ds = load_dataset(repo, "default", split="train")
        self.feats = self.ds.features
        self._rowcache = {}
        self._log("loading attested config …")
        self.ads = load_dataset(repo, "attested", split="train")

        if disk:
            # Persistent indexed DuckDB: build once (an on-disk file with an inverted spelling->id
            # index), then open read-only with a capped buffer pool. Resident RAM stays near the
            # low_memory baseline, but queries are index seeks (~tens of ms) instead of full scans
            # (~1s). Use for bulk programmatic querying; the Space uses plain low_memory.
            self._setup_disk(disk if isinstance(disk, str) else "wordlist-index.duckdb")
            self._log("ready (disk).")
            return

        if low_memory:
            # Skip the Python index/anchor dicts entirely; resolve spellings and anchors with DuckDB
            # scans over the memory-mapped parquets (see `_positions` / `_attested_at`). Resident RAM
            # stays at the mmap baseline; queries cost a columnar scan instead of a dict lookup.
            self._setup_lowmem()
            self._log("ready (low-memory).")
            return

        self._log("reading spelling columns …")
        words = self.ds.data.column("word").to_pylist()
        hasers = self.ds.data.column("haser").to_pylist()
        malehs = self.ds.data.column("maleh_forms").to_pylist()
        self.index = {}
        for i, w in enumerate(tqdm(words, desc="indexing by spelling", disable=not verbose)):
            for sp in {w, hasers[i], *(malehs[i] or ())}:   # index by every spelling of the row
                if sp: self.index.setdefault(sp, []).append(i)

        # Attested anchors: (wordform, prefix) -> {morph -> set of genres}. ~700k rows, small enough
        # to hold eagerly; decoded columnar for speed.
        awf, apre, agen = (self.ads.data.column(c).to_pylist() for c in ("wordform", "prefix", "genres"))
        gnames = self.ads.features["genres"].feature.names
        mnames = {c: self.ads.features[c].names for c in MORPH_COLS}
        mcols = {c: self.ads.data.column(c).to_pylist() for c in MORPH_COLS}
        self.attested = {}
        for i in tqdm(range(len(awf)), desc="building anchors", disable=not verbose):
            m = Morph(*(None if (v := mcols[c][i]) is None or v < 0 else mnames[c][v] for c in MORPH_COLS))
            genres = {gnames[g] for g in (agen[i] or ())}
            self.attested.setdefault((awf[i], apre[i]), {}).setdefault(m, set()).update(genres)
        self._log("ready.")

    # low_memory backing: DuckDB scans over the memory-mapped Arrow tables (registered zero-copy, so
    # resident RAM stays at the mmap baseline). Rows are built straight from the query result, so there
    # is no positional round-trip through `self.ds`.
    _ROW_SCALARS = ("id", "lemma_id", "word", "haser", "maleh_forms", "lex", "lex_maleh", "root",
                    "shortened_form", "inversive_vav", "extended_form", "poetry", "aramaic",
                    "pre_modern_form", "loazi_word", "passive", "tanakh", "artificial", "rabbinic")

    def _setup_lowmem(self):
        import duckdb
        self._con = duckdb.connect()
        self._con.register("wl", getattr(self.ds.data, "table", self.ds.data))
        self._con.register("att", getattr(self.ads.data, "table", self.ads.data))
        self._gnames = self.ads.features["genres"].feature.names
        self._mnames = {c: self.ads.features[c].names for c in MORPH_COLS}
        self._mnames_def = {c: self.feats[c].names for c in MORPH_COLS}

    def _setup_disk(self, path):
        import duckdb, os
        self._gnames = self.ads.features["genres"].feature.names
        self._mnames = {c: self.ads.features[c].names for c in MORPH_COLS}
        self._mnames_def = {c: self.feats[c].names for c in MORPH_COLS}

        # Rebuild if missing or stale. Compare a content fingerprint of BOTH configs (default + attested,
        # since the file snapshots both), not just row count: a release can change lex/spelling — or the
        # attested anchors — without changing the row count, and that must not be answered from an old index.
        fp = "|".join(getattr(d, "_fingerprint", None) or str(d.num_rows) for d in (self.ds, self.ads))
        fresh = os.path.exists(path)
        if fresh:
            c = None
            try:
                c = duckdb.connect(path, read_only=True)
                fresh = c.execute("SELECT fp FROM meta").fetchone()[0] == fp
            except Exception:
                fresh = False
            finally:
                if c is not None: c.close()   # must close before a stale file can be os.replace'd on Windows
        if not fresh:
            # Build to a fixed temp file and swap it in with os.replace, so an interrupted build leaves
            # the orphan at a known name (cleaned below next time) rather than a half-built file at `path`,
            # and a reader opening `path` sees either the whole old index or the whole new one.
            # (os.replace is atomic on POSIX; on Windows it still raises if another process holds `path`.)
            self._log(f"building disk index at {path} (one-time) …")
            # ponytail: fixed temp name — a second process building the same `path` at once would collide;
            # fine for a single-user helper, add a pid/lock if concurrent first-time builds matter.
            tmp = f"{path}.tmp"
            for p in (tmp, f"{tmp}.wal"):
                if os.path.exists(p): os.remove(p)
            # Cap the one-time build too (DuckDB spills to disk when capped) so it doesn't briefly grab
            # ~80% of RAM on the very box where disk mode was chosen to avoid eager's footprint. The build
            # still peaks above steady-state; it just won't balloon.
            b = duckdb.connect(tmp, config={"memory_limit": "1GB"})
            try:
                b.register("wl", getattr(self.ds.data, "table", self.ds.data))
                b.register("att", getattr(self.ads.data, "table", self.ads.data))
                b.execute("CREATE TABLE wlt AS SELECT * FROM wl")
                b.execute("CREATE TABLE spell AS "
                          "SELECT word AS spelling, id FROM wlt WHERE word IS NOT NULL "
                          "UNION ALL SELECT haser, id FROM wlt WHERE haser IS NOT NULL "
                          "UNION ALL SELECT unnest(maleh_forms) AS spelling, id FROM wlt WHERE len(maleh_forms) > 0")
                b.execute("CREATE INDEX i_spell ON spell(spelling)")
                b.execute("CREATE INDEX i_id ON wlt(id)")
                b.execute("CREATE TABLE attt AS SELECT * FROM att")
                b.execute("CREATE INDEX i_att ON attt(wordform, prefix)")
                b.execute("CREATE TABLE meta(fp VARCHAR)")
                b.execute("INSERT INTO meta VALUES (?)", [fp])
            finally:
                b.close()
            os.replace(tmp, path)
        self._con = duckdb.connect(path, read_only=True, config={"memory_limit": "512MB"})

    def close(self):
        con = getattr(self, "_con", None)
        if con is not None: con.close()
        self._con = None

    def _lookup_rows(self, spelling):
        if not self.low_memory:
            return [self._row(p) for p in self.index.get(spelling, [])]
        cols = ",".join(f'"{c}"' for c in (*self._ROW_SCALARS, *MORPH_COLS))
        if self.disk:
            res = self._con.execute(
                f"SELECT {cols} FROM wlt WHERE id IN (SELECT id FROM spell WHERE spelling = ?) ORDER BY id",
                [spelling]).fetchall()
        else:
            res = self._con.execute(
                f"SELECT {cols} FROM wl "
                "WHERE word = ? OR haser = ? OR list_contains(maleh_forms, ?) ORDER BY id",
                [spelling, spelling, spelling]).fetchall()
        rows = []
        for r in res:
            d = dict(zip(self._ROW_SCALARS, r))
            d["maleh_forms"] = d["maleh_forms"] or []
            morph_vals = r[len(self._ROW_SCALARS):]
            d["morph"] = Morph(*(None if v is None or v < 0 else self._mnames_def[c][v]
                                 for c, v in zip(MORPH_COLS, morph_vals)))
            rows.append(d)
        return rows

    def _attested_at(self, wordform, prefix):
        if not self.low_memory:
            return self.attested.get((wordform, prefix), {})
        cols = ",".join(f'"{c}"' for c in MORPH_COLS)
        rows = self._con.execute(
            f"SELECT {cols}, genres FROM {'attt' if self.disk else 'att'} WHERE wordform = ? AND prefix = ?",
            [wordform, prefix]).fetchall()
        out = {}
        for r in rows:
            m = Morph(*(None if v is None or v < 0 else self._mnames[c][v] for c, v in zip(MORPH_COLS, r)))
            genres = {self._gnames[g] for g in (r[-1] or ())}
            out.setdefault(m, set()).update(genres)
        return out

    # Materialize the full default-config row dict for a position (cached). Every scalar column plus
    # `morph` (categorical morphology as a NamedTuple); `id` is the join key back to the default table.
    def _row(self, pos):
        row = self._rowcache.get(pos)
        if row is None:
            r = self.ds[pos]
            m = Morph(*(None if r[c] is None or r[c] < 0 else self.feats[c].int2str(r[c]) for c in MORPH_COLS))
            row = {"id": r["id"], "lemma_id": r["lemma_id"], "word": r["word"], "haser": r["haser"],
                   "maleh_forms": r["maleh_forms"] or [], "lex": r["lex"], "lex_maleh": r["lex_maleh"],
                   "root": r["root"], "shortened_form": r["shortened_form"], "inversive_vav": r["inversive_vav"],
                   "extended_form": r["extended_form"], "poetry": r["poetry"], "aramaic": r["aramaic"],
                   "pre_modern_form": r["pre_modern_form"], "loazi_word": r["loazi_word"],
                   "passive": r["passive"], "tanakh": r["tanakh"], "artificial": r["artificial"],
                   "rabbinic": r["rabbinic"], "morph": m}
            self._rowcache[pos] = row
        return row

    def _candidates(self, q):
        aramaic, _, rabbinic = _genre_flags(self.genre)
        yield "", q
        for n in range(1, 7):
            if n >= len(q): break
            pre, main_word = q[:n], q[n:]
            if pre not in self.prefixes: continue
            if not aramaic and any(c in "דאק" for c in pre): continue  # aramaic prefixes: Rabbinic/Talmud only
            if not rabbinic and _def_after_prep(pre): continue          # [בכל]ה def-after-prep: rabbinic genres only
            yield pre, main_word

    def get_word_options(self, query):
        _, medieval, rabbinic = _genre_flags(self.genre)
        matches = []
        for pre, main_word in self._candidates(query):
            rows = self._lookup_rows(main_word)
            if not rows: continue
            anc = self._attested_at(main_word, pre)
            for row in rows:
                genres = frozenset(anc.get(row["morph"], ()))
                genre_anchor = self.genre in genres
                sp = _classify_spelling(main_word, row)
                if pre == "":
                    matches.append(Match("", main_word, None, row, genre_anchor, sp, genres))
                    continue
                if "ק" in pre and not row["aramaic"]:   # a ק-prefix attaches only to aramaic words
                    continue
                for fn in self.prefixes[pre]["fns"]:
                    if _combines(fn, row, pre, main_word[0], medieval, rabbinic):
                        matches.append(Match(pre, main_word, fn, row, genre_anchor, sp, genres))
        matches = _drop_redundant_interrogatives(matches)
        # Collapse only a genuinely-identical reading reached via multiple candidate segmentations: same
        # prefix, same prefix-function, same source row. `id` is the wordlist's own row key, so distinct
        # rows always stay distinct — deduping the wordlist's rows is the wordlist's responsibility, not
        # ours. Rank only orders the output; it never decides identity (and so never couples to genre).
        best = {}
        for m in matches:
            fk = None if m.function is None else tuple(sorted(m.function.items()))
            best.setdefault((m.prefix, fk, m.row["id"]), m)
        return sorted(best.values(), key=self._rank_key, reverse=True)

    # Likelihood ranking as a strict priority hierarchy: highest-priority signal first. Sorting the
    # tuples with reverse=True puts True before False, so a higher tuple ranks first. Genre-gated tiers
    # read self.genre.
    def _rank_key(self, m):
        g = self.genre
        row, fn, mo = m.row, m.function, m.row["morph"]
        modern_like = g in MODERN_LIKE
        prefix_rare = m.prefix != "" and self.prefixes[m.prefix]["rare"].get(g, False)
        rare_verb = mo.pos == "VERB" and (mo.tense == "BAREINFINITIVE" or mo.suffix_function is not None)
        is_maleh = m.wordform == row["word"] or m.wordform in row["maleh_forms"]
        return (
            m.morph_anchor,                                              # exact morph attested (genre)
            fn is None or not fn["interrog"],                           # not an interrogative reading
            g == "MedievalPoetry" or not row["poetry"],                # not poetry (gated off for that genre)
            not (g == "PreModern" or row["pre_modern_form"]),          # not pre-modern
            not (g == "Modern" and row["rabbinic"]),                    # rabbinic demoted in Modern only
            modern_like and (not row["tanakh"] or mo.pos == "PROPERNAME"),  # not tanakh-only (names ok)
            modern_like and is_maleh,                                   # matched a maleh spelling
            not rare_verb and not prefix_rare,                         # not a rare verb / rare prefix
            not (modern_like and row["aramaic"]),                       # aramaic pushed to the end in modern-like genres; neutral elsewhere
            not row["artificial"],                                      # artificial: lowest-priority tiebreaker
        )


def _classify_spelling(wordform, row):
    if wordform == row["word"]: return Spelling.REAL_MALEH
    if wordform == row["haser"]: return Spelling.HASER
    return Spelling.ALT_MALEH   # the index only maps word/haser/maleh_forms, so this is a maleh_form


def _is_interrog(m):
    return m.function is not None and m.function["interrog"]


# The attested table records (wordform, prefix, base-morph) with no prefix function, so it can't tell
# an interrogative ה from a definite/relativizer ה and would over-anchor the interrogative reading.
# Per-group fix: for readings sharing (prefix, wordform, morph), drop the interrogative one(s) when a
# non-interrogative function also explains that word+morph; keep interrogative only when it's the sole
# valid function (e.g. ה on a past verb). Only heh prefixes ever carry an interrogative function.
def _drop_redundant_interrogatives(matches):
    groups = {}
    for m in matches:
        groups.setdefault((m.prefix, m.wordform, m.row["lemma_id"], m.row["morph"]), []).append(m)
    kept = []
    for grp in groups.values():
        has_alt = any(not _is_interrog(m) for m in grp)
        kept += [m for m in grp if not (has_alt and _is_interrog(m))]
    return kept


def _def_after_prep(pre):
    return any(pre[i] in "בכל" and pre[i + 1] == "ה" for i in range(len(pre) - 1))


# Per-genre attachment flags: (allow-aramaic-prefixes, medieval-poetry rules, rabbinic rules). Drives
# both candidate generation and the genre-specific attachment branches.
def _genre_flags(genre):
    return (genre in ("Rabbinic", "Talmud"),                    # aramaic prefixes (ד/א/ק)
            genre in ("MedievalPoetry", "CombinedPoetry"),      # medieval-poetry rules
            genre in ("Rabbinic", "Talmud", "PreModern"))       # rabbinic prefix-combination rules


# Decides whether a prefix — carrying one grammatical function `fn` — may attach to a wordlist row,
# from the unvocalized form and its morphology. `pre` is the full prefix string; `medieval`/`rabbinic`
# are the genre flags that toggle the register-specific verb/copula rules.
def _combines(fn, row, pre, first, medieval=False, rabbinic=False):
    if row["inversive_vav"]: return False
    mo = row["morph"]
    final = pre[-1]
    is_def, is_rel = fn["def"], fn["rel"]
    pos, tense, person = mo.pos, mo.tense, mo.person
    is_construct = mo.status in ("CONSTRUCT", "ABSOLUTECONSTRUCT")
    is_only_construct = mo.status == "CONSTRUCT"
    has_suffix = mo.suffix_function is not None
    lex = row["lex"]

    if final == "ו": return True
    if final == "ה":
        # A final ה attaches only as the definite article, the interrogative, or the relativizer
        # (heh ha-zika); no other ה function attaches to a word.
        if not (is_def or fn["interrog"] or is_rel): return False
        # The relativizer ה (heh ha-zika) attaches only as the prefix "ה" or one ending in "וה".
        if is_rel and not is_def and not fn["interrog"] and len(pre) > 1 and pre[-2] != "ו":
            return False
        # The interrogative ה attaches only as the single-letter prefix "ה" (never inside a longer
        # cluster such as 'וה').
        if fn["interrog"] and not is_def and len(pre) > 1:
            return False
        verb_present = pos == "VERB" and tense == "PRESENT"
        if is_rel and not is_def and not verb_present: return False
        if is_def and verb_present: return False
    if pos == "COPULA":
        if lex in ("אֵין", "לֵית") and (final in ("ה", "ק") or is_def): return False
        if lex == "היי" and final not in "שוד": return False
        if lex == "הוּא" and final not in "שוד": return False
        return True
    if pos == "SHEL_PREP":
        return not (is_def or final == "ק")
    if pos == "PROPERNAME":
        return not is_def   # proper names don't take the definite article
    if pos == "NOUN" or (pos == "VERB" and tense == "PRESENT"):
        if is_only_construct or has_suffix:
            if final == "ק": return False
            if is_def:
                if pos == "NOUN" or not has_suffix: return False
                if final != "ה": return False
        elif pos == "NOUN" and final == "ק":
            return False
        return True
    if pos == "ADJECTIVE" and final == "ק":   # only ק is blocked on an adjective here; other prefixes
        return False                          # fall through to the default definite+construct/suffix rule
    if pos == "VERB" and tense in ("PAST", "FUTURE"):
        if medieval and final == "כ":                          # shira: non-def kaf
            return not is_def
        if rabbinic and person == "3" and final in "כלב":      # rabbinic: non-def kaleb on 3rd person
            return not is_def
        return not (final not in "שדה" or is_def)              # default: only ש/ד/ה non-def
    if pos == "VERB" and tense == "IMPERATIVE":
        return False
    if pos == "VERB" and tense == "TOINFINITIVE" and first == "ל":
        if not medieval and not rabbinic and final == "ב":     # modern: non-def bet
            return not is_def
        if rabbinic and final == "כ" and not has_suffix:       # rabbinic: non-def kaf, no suffix
            return not is_def
        return not (final not in "משדה" or is_def)             # default: only מ/ש/ד/ה non-def
    if pos == "VERB" and tense == "TOINFINITIVE":   # bare infinitive (first letter != ל)
        return not (final in "קא" or is_def)
    if is_def and (has_suffix or is_construct or (pos == "VERB" and tense == "BAREINFINITIVE")):
        return False
    return True


if __name__ == "__main__":
    import sys
    args = sys.argv[1:]
    low = "--low-memory" in args
    disk = next((a.split("=", 1)[1] or True for a in args if a.startswith("--disk=")), "--disk" in args)
    args = [a for a in args if a != "--low-memory" and a != "--disk" and not a.startswith("--disk=")]
    q = WordlistQuery(low_memory=low, disk=disk)
    for arg in args:
        print(f"\n=== {arg} ===")
        for m in q.get_word_options(arg):
            fn = "-" if m.function is None else ",".join(k for k, v in m.function.items() if v)
            a = "*" if m.morph_anchor else " "
            mo = m.row["morph"]
            print(f" {a}[{m.prefix or '∅'}/{fn}] {m.wordform} ({m.spelling.value}) lex={m.row['lex']} {mo.pos}/{mo.tense}")
