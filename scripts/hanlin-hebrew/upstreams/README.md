# Original Hebrew dictionary dependencies

The keyboard engine and UI are still iikb. Source-specific logic lives here; the upstream `main` branch remains untouched.

## Original sources (immutable snapshots)
- Android LatinIME: original `dictionaries/iw_wordlist.combined.gz` and `NOTICE`, pinned to 127336e9f29d69607eab55982324b210279ae8c5.
- DICTA Unvocalized Hebrew Wordlist: default v1.1.6, attested v1.0.0, original prefix-table.json, wordlist_query.py, README, CHANGELOG and .gitattributes, pinned to 070dbcf1cfaeeb65fdaef14a6694351dc7570536. Full tables retained byte-for-byte under `/mnt/development/projects/hanlin-keyboard-language-data-20261208/vendor-original` on the development host. Hashes and immutable upstream URLs in the two source-lock.json files. The original helper and prefix table are also included here unmodified for review; the compiler calls the helper from the selected upstream snapshot rather than a fork.

## Updating from upstream
1. In the data workspace run `python3 sync_upstreams.py --root vendor-original --discover`.
2. Review the new commits, dataset schema/class labels, version, license and changelog. Run `sync_upstreams.py --root vendor-original --latinime <full SHA> --dicta <full SHA>`. Old snapshots are preserved; any hash mismatch or unexpected license/configuration stops the operation.
3. With Python 3.12 and pyarrow 22.0.0, run `compile_wordlists.py --latinime <pinned snapshot dir> --dicta <pinned snapshot dir> --base <prior corpus he-rank.tsv> --extra ../extra-words.tsv --out <new pack>`. The compiler reads the original morphology labels, prefix rules and both original tables. Run from this directory with explicit paths.
4. On the Mac, run `build_runtime.py --pack <pack> --builder <upstream LexiconBuilder binary> --out <new staging dir>` for this private lab. Copy generated assets and manifest to KeyboardStore/Resources/Languages after reviewing changes; rename runtime-manifest.json to he-vendor-runtime-manifest.json. Copy the two new locks to this directory, and replace the preserved helper/table/changelog from the same reviewed upstream revision. Do not merge generated data into the pristine upstream iikb branch. Run `verify_runtime.py --resources <Languages>`, native core regression, actual typed-prefix tests and iPad/iPhone build QA before making an IPA.

The ranked trie is an adaptation, not a verbatim copy of the original Parquet. All source rows are preserved separately. LatinIME scores are converted monotonically to heuristic priors, not represented as corpus counts; Dicta attestation is a presence signal, not frequency. Attested surfaces and a bounded set of productive prefixes are added to the ranked dictionary. Prefix generation uses the upstream Python helper and prefix table directly. All supported bare spellings and observed/generated surfaces are indexed separately as a mapped, front-coded validation-only dictionary, which avoids suggesting millions of unusual theoretical forms. No user text is collected.

## Attribution and source licenses
DICTA Wordlist: CC BY-NC 4.0, attribution to DICTA — The Israel Center for Text Analysis. Its original license and notices are retained, and its data remain separate from the base LatinIME-derived dictionary. LatinIME source NOTICE is retained. Source data are not relicensed under MIT. These license terms apply independently of our build tooling. The verification script checks resource integrity only; it imposes no usage or distribution policy.
