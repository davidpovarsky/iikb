# Frozen HebDB/Tatoeba development experiment

This is one local model experiment, not an application asset change or an acceptance claim. The recipe was frozen before training at commit db7366bcebd018487c984b624a8283e67c512a8e. The product scorer, lexicons, corpus indexes, mode policy and correction safeguards remain unchanged.

## Source and license

The source is the 29 partial text-only Parquet extracts supplied in the parent HebDB acquisition, covering DK_pre, GK_pre, OH_pre and YO_pre. The publisher revision is cb51d1ccacba7cb1b85483f29495cfc824a71148 and the Parquet revision is 49e47eb61242e192f3a1b98878cba449f9e78b88. This is not all of HebDB. Official card: https://huggingface.co/datasets/SLPRL-HUJI/HebDB ; research paper: https://arxiv.org/abs/2407.07566 .

HebDB-LICENSE.txt preserves the source license verbatim: CC BY 4.0 with the additional AI-training-only and voice/likeness restrictions written by the publisher. Its SHA-256 is f7bc0423dd6673bf0c274b622c9f80a30613257437bc541cb9cb86fd2db0c34f. Code in this folder is separate from the source transcripts and derived model. Tatoeba attribution is copied unchanged from the original authorized pipeline. No audio, private keyboard text, confirmation sample or DictaLM training is used.

## Split and preparation

Use original text, never normalized_text, because the latter folds final letters. The frozen score cutoff is 0.3. Hash source + raw.fname to assign complete episodes to ten buckets; buckets 0 and 1 are excluded from training. Bucket 1 is not tokenized or evaluated.

The script selects at most 500 bucket-0 cases in episode-balanced hash order before training. It removes training sentences containing any selected evaluation last-four-context-words plus target sequence. No evaluation cases are filtered after seeing predictions.

The original Tatoeba v3 sentence partition remains in force. The two sources receive approximately equal token mass using deterministic sampling without repetition. The original KenLM 5-gram builder and top-12 continuation extractor are used; no weights or thresholds are fitted to benchmark results.

## Reproduction

Run prepare_train.py with --source pointing to the pinned parent acquisition, --legacy pointing to the original conversation-model-v1 tools and Tatoeba source, and --out pointing to a new owned directory. Source hashes must match recipe.json.

Run audit_split.py with the same --source and --legacy and --work pointing to the experiment directory that contains training/ and the frozen legacy development input JSON files. It independently verifies every training row's eligible origin, episode separation, artifact hashes, and development overlaps. It does not run inference or filter samples.

Run prepare_native.py --repository REPOSITORY --out NEW_PACKAGE. Compile this private package with the approved native toolchain and jobs=1. Run ContextDevelopment ORIGINAL_RESOURCES INPUT_JSON for baseline and ContextDevelopment ORIGINAL_RESOURCES INPUT_JSON CANDIDATE_MODEL_DIRECTORY for the candidate. Both runs use the same binary; only the modern KenLM and proposal files differ. Run the same selected synthetic guard tests first.

The benchmark reports cold top-three, pool coverage, two/three-letter manual completion, literal preservation, weak learning, automatic changes and host timing. Host timing is not keyboard-extension latency or an Apple comparison.

## Evaluation limits

Legacy 70 and 500 cases are development controls with explicit overlap counts, not independent generalization evidence. The new episode-separated HebDB set has weak ASR labels, not user keyboard labels. Keep the parent's independent 60 cases and HebDB bucket 1 closed. Text-bearing outputs and derived models remain in owned research staging; publish only code, exact license, aggregate results and hash receipts. Do not adopt a worse or inconclusive candidate.
