# Changelog

All notable changes to the Dicta Unvocalized Hebrew Wordlist dataset.

## [1.1.6] — 2026-12-06

### Added (`default` config)
- **`rabbinic` column**: flags forms characteristic of Rabbinic Hebrew (601,173 rows).
- **Rabbinic ‑ין plurals.** Plural nouns, adjectives and participles now also appear with the Rabbinic
  ‑ין ending alongside their ‑ים form (e.g. תלמידין, סוסין, גדולין, כותבין). These are generated from the standard
  plurals, so they carry a new **`artificial`** column (always together with `rabbinic`).
  Loanwords (those marked `loazi_word`) are not included. 31,259 rows.

### Fixed (`default` config)
- Words with the same full spelling but different defective spellings are no longer merged into one
  row. Previously such a merge could give a row the wrong `haser`, or drop the word altogether: e.g. the
  future יָקוּם (root קום) was missing. It is now present, separately from the shortened יָקֹם (haser יקם).
- Recovered some loanword spellings with an extra alef (e.g. יפאן for יפן); they now
  appear in `maleh_forms`.
- Removed duplicate rows for many Aramaic suffixed verb forms.
- Some rows' `word` is now the fuller spelling, with the former spelling moved to `haser` or `maleh_forms`.
  50,256 spellings are new.

### Changed (`default` config)
- **Several function-word and number lexemes standardized.** For example, personal pronouns now all take
  the lemma הוּא, cardinal numbers the feminine (unmarked) form (שָׁלוֹשׁ, אַרְבַּע, חָמֵשׁ rather than
  שְׁלוֹשָׁה, אַרְבָּעָה, חֲמִשָּׁה), and demonstratives זֶה (Hebrew) or דֵּין (Aramaic). Some words that had
  duplicate rows under two lemmas now have one.
- Added some Talmudic proper names (e.g. אבהו, הונא, חייא, טרפון).
- 4,066,087 → 4,066,984 rows. The `default` config now uses `wordlist-v1.1.6.parquet`.

## [lookup-1.1.2] — 2026-12-06

### Changed (lookup helper)
- `wordlist_query.py` supports the new `rabbinic` and `artificial` columns (both appear in each result's `row`).
- Ranking: Rabbinic readings are ranked lower in the Modern genre, and generated (`artificial`) readings
  rank last among otherwise-equal readings.

## [1.1.5] — 2026-10-15

### Fixed (`default` config)
- Fixed a regression from 1.1.4: passive present participles in the passive binyanim (pual, hufal,
  nif'al, and the passive of pi'el / hif'il / hitpa'el) were wrongly kept with the participle form as
  their own lemma. They now take the masculine-singular past of the root in that binyan, like other
  verbs (e.g. מכותב → כֻתַּב / כותב; מוכתב → הֻכְתַּב / הוכתב). The adjectival paul (e.g. כָּתוּב) is unaffected.
- Row count unchanged (4,066,087). The `default` config now uses `wordlist-v1.1.5.parquet`.

## [lookup-1.1.1] — 2026-10-15

### Changed (lookup helper)
- `wordlist_query.py` no longer merges distinct wordlist rows. Two readings are de-duplicated only when
  they are the *same* wordlist row reached by more than one segmentation — so homographs that differ
  only in root, in Aramaic-vs-Hebrew, or in other lexical detail are now all returned, and the result
  set is the same across genres (genre still affects ordering). Result lists can be slightly longer.
- Aramaic readings are now ranked toward the end in Modern and Pre-Modern genres (a minor, low-priority
  signal); other genres are unaffected.

## [1.1.4] — 2026-10-14

### Changed (`default` config)
- **Active participles now share the verb's lemma.** A present-tense (active) participle — e.g.
  כּוֹתֵב, עוֹמֵד, מְדַבֵּר — now has its `lex`/`lex_maleh` set to the masculine-singular past of its root in
  the same binyan (כָּתַב / כתב, עָמַד / עמד, דִּיבֵּר / דיבר), matching how finite verbs are lemmatized, instead
  of to the participle form itself. Passive participles (paul, e.g. כָּתוּב) are unaffected and keep their
  own lemma.
- **Corrected a few root's past-tense lemmas** for a set of roots whose stored past form was wrong
  (e.g. הלך now lemmatizes to הָלַךְ); the correction also flows through to the participle lemmas above.
- Row count unchanged (4,066,087). The `default` config now uses `wordlist-v1.1.4.parquet`.

## [lookup-1.1.0] — 2026-10-12

### Added (lookup helper)
- `wordlist_query.py` gains two lower-memory modes; the default mode is unchanged.
  - `WordlistQuery(low_memory=True)` skips the in-memory index and answers lookups by scanning the
    memory-mapped data directly, so resident RAM stays near the mmap baseline (tens of MB) and
    startup is near-instant, at ~1s per query. Good for a long-running GUI or a memory-constrained box.
  - `WordlistQuery(disk=True)` builds a persistent indexed file once, then serves fast index-seek
    lookups (~tens of ms) at that same low footprint — a middle ground for bulk programmatic querying.

## [1.1.2] — 2026-10-11

### Fixed (`default` config)
- Fixed some small bugs in the `lex_maleh` generation, affecting ~5,800 entries.

## [1.1.0] — 2026-09-28

### Fixed (`default` config)
- Recovered ~9,300 wordforms that had been dropped in error. When a word did not have a listed root and shared its
  unvocalized spelling with a distinct rooted homograph, the rootless form was discarded, even if its lemma was distinct. For example
  שנת — the construct form of שנה ("year") — is now present. 4,056,791 → 4,066,087 rows.
- The `default` config now uses `wordlist-v1.1.0.parquet`.

## [attested-1.0.0] — 2026-08-26

### Added
- **`attested` config** — a second table of *attested wordforms*: every distinct
  `(wordform, prefix, morphology)` actually seen in a Dicta corpus, across five genres
  (Modern, Rabbinic, Talmud, ModernPoetry, MedievalPoetry). 695,870 rows.
- Columns: `wordform` (the seen unvocalized spelling, prefix removed), `prefix`, the morphology
  ClassLabels (`pos`/`binyan`/`gender`/`number`/`person`/`tense`/`status`/`suffix_*`), and
  `genres` (list of genres the form was attested in).
- Unlike the `default` table (which enumerates every *theoretically* valid word-object),
  `attested` records only spellings observed in corpora. It is ~99% a subset of the
  `default` table's known spellings (`wordform` matches `default`'s `word`, `haser`, or a
  member of `maleh_forms`); the residual is out-of-wordlist POS such as `INITIALISM` and a few other
  pathologies.

## [lookup-1.0.0] — 2026-09-14

### Added
- **Prefix-aware lookup helper** (`wordlist_query.py` + `prefix-table.json`) — a genre-aware Hebrew
  prefix analyzer and likelihood ranker. Given a (possibly prefixed) surface form it returns the
  wordlist rows it could be — an unprefixed remainder plus a grammatically valid Hebrew prefix —
  ranked by likelihood, using the `attested` config as its corpus signal plus a few other basic heuristics. Modern / Rabbinic /
  Talmud / ModernPoetry / MedievalPoetry. See the README's "Prefix-aware lookup" section.

## [1.0.0] — 2026-08-06

### Added
- **`default` config** — the Dicta Unvocalized Hebrew Wordlist: every distinct unvocalized
  (nikud-stripped) Hebrew word form Dicta knows, with morphology, lemma, and root.
  4,056,791 rows.
- All categorical columns as `ClassLabel` (integer codes + names in the Parquet metadata).
- `lemma_id` (one per unique vocalized `lex`).
