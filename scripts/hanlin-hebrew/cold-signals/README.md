# Cold prediction signal decomposition

This is an original-model diagnostic, not a new scoring policy. The executable
freezes source `3036aa74483adf737616af798447888725c531c3` on product base
`c10ec6309f6a6694071c29f5cd05f0362f551849`. Core, native providers and all
fourteen original data resources remain unchanged.

## Reproduction and evidence

`prepare.py` copies the original Core, KenLM, SymSpell and native adapter into
a standalone macOS package. `main.swift` accepts only the original resource
directory and an authorized development JSON file. It cannot select a candidate
model. Every reconstructed candidate score must match the actual product scorer
within 1e-9. The maximum observed difference was 1.4210854715202004e-14.

Native binary: 6,845,792 bytes,
SHA-256 `f4b61476988821a78ad920bd0a190ee51b5430d95fc6dad7866f60a82821227e`.
macOS 27.2.1 / Xcode 27.2 / Swift 6.4.2 / arm64, host-only.
Build job `job_56233d5d34e1` passed at 21:28:42 UTC, 2026-12-14.
Diagnostic job `job_76acde4e6dcf` ran 21:33:55–21:34:15 UTC, all three runs exit 0.
All 241 staged source hashes and 14 resource hashes remained identical.
The six diagnostic PIDs were absent in two observations at 21:35:20 UTC.
The original 57 guard tests were not rerun for this diagnostic; their sources
are byte-identical to the completed HebDB guard run documented on branch
`experiment/niv-hebdb-e7c1ae98`, commit
`7fe2dee3cb715d48c78646d843bfc04c405ee3ba`.

`aggregate.py` reports signals within the unchanged candidate pool.
For corpus masses and KenLM lift, nonpositive entries are excluded: an
alphabetical tie between zero-signal candidates is not a prediction.
Signal-only rankings are ablations, not product recommendations.

Public receipts are aggregate-only, with hashes of the original raw results.
The raw text-bearing results, executable and full logs are preserved in the
owned Mac and GCP staging directories. The verified 13,289,081-byte archive has
SHA-256 `ded3fac9a2aa53f84c888ff12c122258a7e2ed1e8c82178893b87e796ee86fd2`.
No raw podcast text, private keyboard text, credentials, independent 60-case
confirmation set or HebDB bucket 1 is included or read.

## Results

All previous baseline top-three and pool counts were reproduced exactly.

| Development set / mode | Actual top 3 | Pool | Scorer before legacy fusion | No KenLM lift |
| --- | ---: | ---: | ---: | ---: |
| Modern synthetic 70 / modern | 5 | 19 | 5 | 5 |
| Modern synthetic 70 / mixed | 7 | 22 | 6 | 6 |
| Public modern 500 / modern | 116 | 233 | 116 | 120 |
| Public modern 500 / mixed | 117 | 246 | 109 | 116 |
| HebDB development 500 / modern | 75 | 188 | 75 | 74 |
| HebDB development 500 / mixed | 61 | 212 | 69 | 67 |
| Torah synthetic 35 / mixed | 6 | 12 | 5 | 5 |
| Torah synthetic 35 / sacred | 5 | 10 | 5 | 5 |

“No KenLM lift” ranks the original pool using the existing pre-lift probability;
for mixed rows it also precedes legacy reciprocal-rank fusion. It is not a
separately measured product configuration.

Among the 14 missed modern-70 targets already in the pool, three rank 4–6,
two rank 7–12, and nine rank 13 or lower. Ten have primary-corpus evidence,
five additional-corpus evidence, and thirteen their union. Every such corpus
target contribution occurs only in a one-word context. Six have positive KenLM
lift. Removing that lift changes one win and one loss, with top-three count
remaining five. There is no evidence that a strong longer-context signal was
discarded by the scorer.

Mixed legacy reciprocal-rank fusion helps 15 and harms 7 public-500 rows, but
helps 2 and harms 10 HebDB-500 rows. It also adds one successful modern-70 and
one Torah-35 prediction. The existing source contract deliberately retains an
independent older-corpus ranking. These conflicting results do not justify a
global removal or an arbitrary retuned weight.

## Decision

**DIAGNOSTIC COMPLETE; NO SCORING CHANGE ADOPTED.** The findings distinguish the
lack of contextual model evidence from an implementation loss. They do not
establish cold-modern acceptance. Continue with independently reproducible
context/completion source gaps. Preserve the original model rejection and both
closed confirmation sets.
