#!/usr/bin/env python3
"""Validate and score synthetic installed-keyboard A/B observations.

Protocol validation and measurement are not parity or physical-device acceptance.
This program reads only explicit input files and never collects device content.
"""
import argparse
import hashlib
import json
import math
import sys
import unicodedata
from pathlib import Path

OBSERVATION_BUDGET_NS = 1_500_000_000
WINDOW_FIELDS = ("windowStartNs", "windowDeadlineNs", "windowEndNs", "budgetNs", "overrunNs")
STABLE_FIELDS = ("observedField", "candidates", "defaultSelectedText", "barStructure")


def distance(left, right):
    """Levenshtein distance in O(min(n, m)) working memory."""
    if len(left) < len(right):
        left, right = right, left
    previous = list(range(len(right) + 1))
    for i, a in enumerate(left, 1):
        current = [i]
        for j, b in enumerate(right, 1):
            current.append(min(current[-1] + 1, previous[j] + 1, previous[j - 1] + (a != b)))
        previous = current
    return previous[-1]


def text_error_counts(expected, actual):
    expected = unicodedata.normalize("NFC", expected)
    actual = unicodedata.normalize("NFC", actual)
    words = expected.split()
    return {
        "word_edits": distance(words, actual.split()),
        "reference_words": len(words),
        "character_edits": distance(expected, actual),
        "reference_characters": len(expected),
    }


def percentile(values, percentile_value):
    if not values:
        return None
    ordered = sorted(values)
    return ordered[max(0, math.ceil(percentile_value * len(ordered)) - 1)]


def ratio(numerator, denominator):
    return numerator / denominator if denominator else None


def require(condition, message):
    if not condition:
        raise ValueError(message)


def required_fields(value, fields, label):
    require(isinstance(value, dict) and set(fields.split()) <= set(value), "missing " + label + " field")


def integer(value, message, minimum=0):
    require(type(value) is int and value >= minimum, message)
    return value


def digest(data):
    return hashlib.sha256(data).hexdigest()


def hash_value(value, length=64):
    return isinstance(value, str) and len(value) == length and all(c in "0123456789abcdef" for c in value)


def text_value(value):
    return isinstance(value, str) and bool(value.strip())


def normalized(text):
    return unicodedata.normalize("NFC", text).lower().replace("’", "'")


def load_json(text):
    def pairs(items):
        result = {}
        for key, value in items:
            require(key not in result, "duplicate JSON object key")
            result[key] = value
        return result
    return json.loads(text, object_pairs_hook=pairs,
                      parse_constant=lambda _: (_ for _ in ()).throw(ValueError("nonfinite JSON number")))


def fixture_plan(fixture_bytes):
    fixture = load_json(fixture_bytes.decode("utf-8"))
    require(isinstance(fixture, dict) and fixture.get("schema") == "niv-installed-ab-fixture/1", "invalid fixture schema")
    for key in ("fixtureID", "segmentID", "expectedText"):
        require(text_value(fixture.get(key)), "missing fixture identity or expected text")
    require(fixture.get("split") in ("development", "confirmation"), "invalid fixture split")
    require(fixture.get("domain") in ("modern", "mixed", "torah", "english"), "invalid fixture domain")
    require(fixture.get("language") in ("he", "en"), "invalid fixture language")
    require(fixture.get("hebrewMode") in ("modern", "mixed", "sacred", "off"), "invalid fixture Hebrew mode")
    integer(fixture.get("referenceKeystrokes"), "invalid frozen reference keystroke count", minimum=1)
    actions = fixture.get("plannedActions")
    observations = fixture.get("plannedObservations")
    require(isinstance(actions, list) and bool(actions), "empty action plan")
    require(isinstance(observations, list) and bool(observations), "empty observation plan")
    action_map, observation_map = {}, {}
    for action in actions:
        require(isinstance(action, dict), "invalid planned action")
        key = action.get("actionID")
        require(text_value(key) and key not in action_map, "missing or duplicate planned action")
        require(action.get("kind") in ("key", "space", "delete", "pick"), "unsupported planned action")
        require(isinstance(action.get("value"), str), "invalid action value")
        integer(action.get("tokenIndex"), "invalid planned token index")
        action_map[key] = action
    for observation in observations:
        require(isinstance(observation, dict), "invalid planned observation")
        key = observation.get("eventID")
        require(text_value(key) and key not in observation_map, "missing or duplicate planned observation")
        require(observation.get("actionID") in action_map, "observation refers to unknown action")
        require(observation.get("when") in ("before", "after"), "invalid observation timing")
        require(observation.get("mode") in ("next", "prefix", "typo", "commit"), "invalid observation mode")
        require(text_value(observation.get("target")) and isinstance(observation.get("typedPrefix"), str), "invalid observation target")
        require(observation["target"].split() == [observation["target"]], "observation target must be one whitespace token")
        integer(observation.get("tokenIndex"), "invalid observation token index")
        require(observation["tokenIndex"] == action_map[observation["actionID"]]["tokenIndex"], "observation token differs from action")
        if observation["mode"] == "next":
            require(observation["typedPrefix"] == "", "next observation has a prefix")
        elif observation["mode"] in ("prefix", "typo"):
            require(normalized(observation["typedPrefix"]) != normalized(observation["target"]), "fully typed target makes literal membership ambiguous")
        else:
            require(observation["when"] == "after" and action_map[observation["actionID"]]["kind"] == "space", "commit must follow actual space")
        observation_map[key] = observation
    sequence = []
    for action in actions:
        for when in ("before", "after"):
            if when == "after":
                sequence.append(("action", action["actionID"]))
            sequence += [("observation", o["eventID"]) for o in observations
                         if o["actionID"] == action["actionID"] and o["when"] == when]
    require([key for kind, key in sequence if kind == "observation"] == list(observation_map), "observation plan is not in execution order")
    return fixture, action_map, observation_map, sequence


def validate_header(header, fixture, fixture_sha, keyboard, expected_niv_sha):
    required_fields(header, "recordType schema runID keyboard phase fixtureID fixtureSHA256 segmentID split domain language hebrewMode sourceSHA sourceRole buildNumber appBinarySHA256 extensionBinarySHA256 hostAppBinarySHA256 deviceUDID deviceType osVersion osBuild hostInstanceID settings preflight ordering plannedActionCount plannedObservationCount referenceKeystrokes startedEpochMs startedNs latencyDefinition", "header")
    require(header.get("recordType") == "header" and header.get("schema") == "niv-installed-ab/1", "missing run header")
    require(header.get("keyboard") == keyboard, "wrong keyboard identity")
    require(header.get("phase") in ("cold", "warm"), "invalid run phase")
    require(text_value(header.get("runID")), "missing run ID")
    require(header.get("fixtureSHA256") == fixture_sha, "fixture hash mismatch")
    require(integer(header["referenceKeystrokes"], "invalid header reference keystrokes", minimum=1) == fixture["referenceKeystrokes"], "header reference keystrokes differ from fixture")
    require(text_value(header["latencyDefinition"]), "missing latency definition")
    for key in ("fixtureID", "segmentID", "split", "domain", "language", "hebrewMode"):
        require(header.get(key) == fixture[key], "header differs from frozen fixture: " + key)
    require(hash_value(header.get("sourceSHA"), 40), "invalid source SHA")
    if keyboard == "niv":
        require(header["sourceSHA"] == expected_niv_sha, "Niv source differs from requested candidate")
    require(text_value(header.get("buildNumber")), "missing build identity")
    require(hash_value(header.get("appBinarySHA256")), "missing app binary binding")
    if keyboard == "niv":
        require(hash_value(header.get("extensionBinarySHA256")), "missing extension binary binding")
    else:
        require(header.get("extensionBinarySHA256") is None, "Apple extension identity must not be invented")
    for key in ("deviceUDID", "deviceType", "osVersion", "hostInstanceID"):
        require(text_value(header.get(key)), "missing device/host identity: " + key)
    require("ipad" in header["deviceType"].lower(), "comparison requires an iPad model")
    settings = header.get("settings")
    setting_keys = {"autocorrection", "autocapitalization", "predictive", "cloudEnabled", "sessionLog"}
    require(isinstance(settings, dict) and set(settings) == setting_keys and all(type(v) is bool for v in settings.values()), "invalid canonical settings")
    require(settings["predictive"] and not settings["sessionLog"], "predictive must be enabled and personal session logging disabled")
    require(not settings["autocapitalization"], "autocapitalization must be off")
    preflight = header.get("preflight")
    required_fields(preflight, "schema status runID keyboard phase fixtureID fixtureSHA256 sourceSHA sourceRole buildNumber appBinarySHA256 extensionBinarySHA256 hostAppBinarySHA256 deviceUDID deviceType osVersion osBuild hostInstanceID qaBundleIdentifier settings language hebrewMode verifiedAtEpochMs hostKeyboardShownAtEpochMs hostFocusRequestedAtEpochMs isolatedSyntheticDevice containsPersonalData settingsVerified settingsEvidenceSHA256 fullAccess learning defaultSelectionSemanticsVerified defaultSelectionEvidenceSHA256", "preflight")
    require(isinstance(preflight, dict) and preflight.get("schema") == "niv-installed-ab-preflight/1" and preflight.get("status") == "verified", "preflight not verified")
    for key in ("runID", "keyboard", "phase", "fixtureID", "fixtureSHA256", "sourceSHA", "buildNumber", "appBinarySHA256", "extensionBinarySHA256", "deviceUDID", "deviceType", "osVersion", "hostInstanceID", "settings", "language", "hebrewMode"):
        require(preflight.get(key) == header[key], "preflight/header mismatch: " + key)
    for key in ("sourceRole", "hostAppBinarySHA256", "osBuild"):
        require(header.get(key) == preflight.get(key), "header identity differs from preflight: " + key)
    require(preflight.get("sourceRole") == ("niv-source" if keyboard == "niv" else "qa-harness-source"), "incorrect source role")
    require(hash_value(preflight.get("hostAppBinarySHA256")) and text_value(preflight.get("osBuild")), "missing host/OS binary identity")
    require(preflight.get("isolatedSyntheticDevice") is True and preflight.get("containsPersonalData") is False, "device is not verified synthetic-only")
    require(preflight.get("settingsVerified") is True and hash_value(preflight.get("settingsEvidenceSHA256")), "settings evidence missing")
    require(text_value(preflight.get("qaBundleIdentifier")), "missing host bundle identity")
    started = integer(header.get("startedEpochMs"), "invalid run start")
    verified = integer(preflight.get("verifiedAtEpochMs"), "invalid verification time")
    shown = integer(preflight.get("hostKeyboardShownAtEpochMs"), "invalid keyboard appearance time")
    focused = integer(preflight.get("hostFocusRequestedAtEpochMs"), "invalid host focus time")
    require(focused <= shown <= verified <= started, "preflight is not bound to the current keyboard appearance")
    require(started - verified <= 300_000, "preflight is stale for this run")
    integer(header.get("startedNs"), "invalid monotonic start")
    full_access = preflight.get("fullAccess")
    if keyboard == "niv":
        required_fields(full_access, "verified fullAccess groupAvailable receiptSHA256 atEpochMs extensionAppearanceEpochMs", "Full Access")
        require(isinstance(full_access, dict) and full_access.get("verified") is True and full_access.get("fullAccess") is True and full_access.get("groupAvailable") is True, "Niv Full Access/App Group not verified")
        require(hash_value(full_access.get("receiptSHA256")), "Full Access receipt missing")
        at = integer(full_access.get("atEpochMs"), "invalid Full Access receipt time")
        appearance = integer(full_access.get("extensionAppearanceEpochMs"), "invalid extension appearance")
        require(focused <= appearance <= at <= verified, "Full Access receipt is stale for this appearance")
    else:
        require(full_access is None, "Apple Full Access must be inapplicable")
    learning = preflight.get("learning")
    required_fields(learning, "state resetVerified resetEvidenceSHA256 resetAtEpochMs previousRunID previousTerminalSHA256 previousStatus previousFixtureSHA256", "learning")
    require(isinstance(learning, dict) and learning.get("state") == header["phase"], "learning state mismatch")
    require(learning.get("resetVerified") is True and hash_value(learning.get("resetEvidenceSHA256")), "reset evidence missing")
    require(integer(learning.get("resetAtEpochMs"), "invalid reset time") <= focused, "reset happened after keyboard focus")
    if header["phase"] == "cold":
        require(all(learning.get(key) is None for key in ("previousRunID", "previousTerminalSHA256", "previousStatus", "previousFixtureSHA256")), "cold pass cannot contain warm predecessor")
    else:
        require(text_value(learning.get("previousRunID")) and hash_value(learning.get("previousTerminalSHA256")) and learning.get("previousStatus") == "complete" and learning.get("previousFixtureSHA256") == fixture_sha, "warm pass lacks a complete bound predecessor")
    ordering = header.get("ordering")
    require(isinstance(ordering, dict) and ordering.get("kind") == "visual-left-to-right" and ordering.get("rankVerified") is False, "unqualified candidate ordering")
    verified_default = preflight.get("defaultSelectionSemanticsVerified")
    require(type(verified_default) is bool and ordering.get("defaultSelectionSemanticsVerified") == verified_default, "default selection proof mismatch")
    require(hash_value(preflight.get("defaultSelectionEvidenceSHA256")) if verified_default else preflight.get("defaultSelectionEvidenceSHA256") is None, "default selection evidence mismatch")


def validate_frame(frame, allow_empty=False):
    require(isinstance(frame, dict) and set(frame) == {"x", "y", "width", "height"}, "invalid frame")
    require(all(type(value) in (int, float) and math.isfinite(value) for value in frame.values()), "nonfinite frame")
    require(frame["width"] >= 0 and frame["height"] >= 0 if allow_empty else frame["width"] > 0 and frame["height"] > 0, "invisible frame")


def validate_candidates(candidates):
    require(isinstance(candidates, list) and len(candidates) <= 3, "invalid visible candidate count")
    previous_x, previous_slot = None, -1
    for i, candidate in enumerate(candidates):
        required_fields(candidate, "text rawLabel kind identifier visualSlot frame rank selected enabled", "candidate")
        require(isinstance(candidate, dict) and text_value(candidate.get("text")) and isinstance(candidate.get("rawLabel"), str), "invalid candidate text")
        require(candidate.get("kind") in ("candidate", "literal", "unknown"), "invalid candidate kind")
        require(type(candidate.get("visualSlot")) is int and previous_slot < candidate["visualSlot"] <= 2 and candidate.get("rank") is None, "invalid visual slot/rank")
        require(type(candidate.get("selected")) is bool and type(candidate.get("enabled")) is bool and isinstance(candidate.get("identifier"), str), "invalid candidate attributes")
        validate_frame(candidate.get("frame"))
        x = candidate["frame"]["x"]
        require(previous_x is None or x > previous_x, "ambiguous visual candidate order")
        previous_x = x
        previous_slot = candidate["visualSlot"]


def validate_structure(value, candidates, keyboard, prefix):
    required_fields(value, "kind containerIdentifier containerRawLabel containerFrame buttonCount nodes emptyBasis", "bar structure")
    require(value["kind"] == ("apple-prediction-buttons" if keyboard == "apple" else "niv-known-slots"), "unknown AX bar structure")
    require(isinstance(value["containerIdentifier"], str) and isinstance(value["containerRawLabel"], str), "invalid bar container identity")
    validate_frame(value["containerFrame"])
    nodes = value["nodes"]
    require(isinstance(nodes, list), "missing AX structural nodes")
    for node in nodes:
        required_fields(node, "elementType identifier rawLabel frame enabled isCandidateSlot", "structural node")
        integer(node["elementType"], "invalid AX element type")
        require(isinstance(node["identifier"], str) and isinstance(node["rawLabel"], str)
                and type(node["enabled"]) is bool and type(node["isCandidateSlot"]) is bool, "invalid AX structural attributes")
        validate_frame(node["frame"], allow_empty=True)
    slots = sorted((n for n in nodes if n["isCandidateSlot"]), key=lambda n: n["frame"]["x"])
    count = integer(value["buttonCount"], "invalid declared slot count")
    require(count == len(slots) and 1 <= count <= 3, "AX structure does not prove candidate slots")
    if keyboard == "niv":
        require(count == 3 and len(nodes) == 3 and {n["identifier"] for n in slots} == {"iikb.suggestion." + str(i) for i in range(3)}, "Niv known slots incomplete or duplicated")
    else:
        require(value["containerIdentifier"] == "Typing Predictions" or value["containerRawLabel"] == "Typing Predictions", "unknown Apple prediction container")
        slot_labels = {n["rawLabel"] for n in slots}
        require(all(n["rawLabel"] == "" or n["isCandidateSlot"] or n["rawLabel"] in slot_labels for n in nodes), "unrecognized Apple nonbutton candidate text")
    previous_x = None
    for slot in slots:
        validate_frame(slot["frame"])
        require(previous_x is None or slot["frame"]["x"] > previous_x, "ambiguous structural slot order")
        previous_x = slot["frame"]["x"]
        require(slot["rawLabel"] != "" or not slot["enabled"], "blank enabled AX slot is not an observed empty item")
    visible = [(i, slot) for i, slot in enumerate(slots) if slot["rawLabel"] != ""]
    require(len(visible) == len(candidates), "candidate list omits or invents an AX slot")
    for candidate, (index, slot) in zip(candidates, visible):
        require(candidate["visualSlot"] == index, "candidate visual slot differs from raw AX order")
        for key in ("identifier", "rawLabel", "frame", "enabled"):
            require(candidate[key] == slot[key], "candidate differs from raw AX structural slot")
        if candidate["kind"] == "literal":
            raw = candidate["rawLabel"]
            require(raw.startswith("“") and raw.endswith("”") and candidate["text"] == raw[1:-1]
                    and unicodedata.normalize("NFC", candidate["text"]) == unicodedata.normalize("NFC", prefix), "literal is not proven by its raw AX label")
        else:
            require(candidate["text"] == candidate["rawLabel"], "candidate text differs from raw AX label")
    if not candidates:
        require(value["emptyBasis"] == "recognized-disabled-empty-slots"
                and all(n["rawLabel"] == "" for n in nodes)
                and all(not n["enabled"] for n in slots), "empty bar lacks recognized disabled-slot evidence")
    else:
        require(value["emptyBasis"] is None, "nonempty bar has an empty-bar attestation")


def sample_state(sample):
    return {key: sample[key] for key in STABLE_FIELDS}


def final_suffix_start(samples):
    index = len(samples) - 1
    while index > 0 and sample_state(samples[index - 1]) == sample_state(samples[-1]):
        index -= 1
    return index


def validate_observation(record, header):
    required_fields(record, "recordType schema runID segmentID phase eventID actionID when tokenIndex mode target typedPrefix captureStatus inputCause inputStartNs inputEndNs snapshotStartNs snapshotEndNs stableObservedAtNs observedField candidates defaultSelectedText defaultSelectedProvenance samples error", "observation")
    required_fields(record, "barStructure " + " ".join(WINDOW_FIELDS), "observation window")
    require(record.get("captureStatus") == "observed" and record.get("error") is None, "capture is unavailable, ambiguous or unstable")
    require(record.get("inputCause") in ("initial", "action"), "unknown input cause")
    require(isinstance(record.get("observedField"), str), "missing actual field snapshot")
    times = [integer(record.get(key), "invalid observation timestamp") for key in ("inputStartNs", "inputEndNs", "snapshotStartNs", "snapshotEndNs")]
    require(times == sorted(times), "observation timestamps are out of order")
    validate_candidates(record.get("candidates"))
    samples = record.get("samples")
    require(isinstance(samples, list), "missing sampling evidence")
    if record["mode"] == "commit":
        require(record["candidates"] == [] and samples == [] and record.get("stableObservedAtNs") is None and record.get("defaultSelectedText") is None and record.get("defaultSelectedProvenance") is None, "commit must be a field observation, not a bar result")
        require(record["barStructure"] is None and all(record[key] is None for key in WINDOW_FIELDS), "commit cannot invent an AX observation window")
        return
    require(len(samples) >= 2, "stable bar requires two original observations")
    window_start, deadline, window_end, budget, overrun = [integer(record[key], "invalid observation window timestamp") for key in WINDOW_FIELDS]
    require(budget == OBSERVATION_BUDGET_NS and deadline == window_start + budget, "observation window changed the original 1500ms budget")
    require(times[1] <= window_start <= times[2] and window_end >= times[3] >= deadline, "observation does not cover the complete original window")
    require(overrun == max(0, times[3] - deadline), "incorrect original AX call overrun")
    require(isinstance(samples[0], dict) and times[2] == samples[0].get("startNs"), "snapshot start does not bind first sample")
    end = times[1]
    for sample in samples:
        required_fields(sample, "startNs endNs observedField captureStatus candidates defaultSelectedText barStructure", "sample")
        require(isinstance(sample, dict), "invalid sampling record")
        start = integer(sample.get("startNs"), "invalid sample start")
        finish = integer(sample.get("endNs"), "invalid sample end")
        require(end <= start <= finish, "sampling timestamps are out of order")
        require(window_start <= start < deadline, "AX call started outside the original observation window")
        end = finish
        require(sample.get("captureStatus") == "observed", "window contains an unavailable or ambiguous original AX sample")
        require(sample.get("observedField") == record["observedField"], "actual field changed during AX window")
        validate_candidates(sample.get("candidates"))
        validate_structure(sample["barStructure"], sample["candidates"], header["keyboard"], record["typedPrefix"])
    require(end == times[3], "snapshot end does not bind final sample")
    final_pair = samples[-2:]
    require(all(sample["captureStatus"] == "observed" for sample in final_pair), "final samples are not observed")
    for key in STABLE_FIELDS:
        require(final_pair[0].get(key) == final_pair[1].get(key) == record.get(key), "stable snapshot contents differ")
    stable = integer(record.get("stableObservedAtNs"), "missing observed stability time")
    require(times[1] <= stable <= times[3], "stability timestamp is outside observation")
    suffix_start = final_suffix_start(samples)
    require(len(samples) - suffix_start >= 2 and stable == samples[suffix_start]["endNs"], "stability time is not the first snapshot in the final identical suffix")
    selected = record.get("defaultSelectedText")
    provenance = record.get("defaultSelectedProvenance")
    if selected is None:
        require(provenance is None, "unavailable default cannot have invented provenance")
    else:
        preflight = header["preflight"]
        require(preflight["defaultSelectionSemanticsVerified"] is True and isinstance(provenance, dict)
                and provenance.get("kind") == "AX.isSelected-with-external-default-semantics-proof"
                and provenance.get("evidenceSHA256") == preflight["defaultSelectionEvidenceSHA256"], "default selection lacks semantic proof")
        selected_candidates = [candidate for candidate in record["candidates"] if candidate["selected"] and candidate["enabled"] and candidate["kind"] != "literal"]
        require(len(selected_candidates) == 1 and selected_candidates[0]["text"] == selected, "ambiguous default selection")
    field = record["observedField"]
    if record["mode"] == "next":
        require(field == "" or field.endswith(" "), "next snapshot is not at a word boundary")
    else:
        require(unicodedata.normalize("NFC", field.split(" ")[-1]) == unicodedata.normalize("NFC", record["typedPrefix"]), "snapshot prefix differs from planned typed prefix")


def parse_run(capture_bytes, fixture_bytes, keyboard, expected_niv_sha):
    fixture, actions, observations, sequence = fixture_plan(fixture_bytes)
    records, record_texts = [], []
    lines = capture_bytes.decode("utf-8").split("\n")
    if lines[-1] == "":
        lines.pop()
    for line in lines:
        if line.endswith("\r"):
            line = line[:-1]
        if line.startswith("NIV_AB_JSON|"):
            line = line[len("NIV_AB_JSON|"):]
        require(bool(line.strip()), "blank capture record")
        record = load_json(line)
        require(isinstance(record, dict), "capture record is not an object")
        records.append(record)
        record_texts.append(line)
    require(len(records) == len(sequence) + 2, "missing or extra capture records")
    header, terminal = records[0], records[-1]
    validate_header(header, fixture, digest(fixture_bytes), keyboard, expected_niv_sha)
    require(integer(header.get("plannedActionCount"), "invalid header action count") == len(actions) and integer(header.get("plannedObservationCount"), "invalid header observation count") == len(observations), "header coverage differs from manifest")
    actual_actions, actual_observations = {}, {}
    previous_end = header["startedNs"]
    previous_field = ""
    for record, (kind, key) in zip(records[1:-1], sequence):
        require(record.get("recordType") == kind and record.get("schema") == "niv-installed-ab/1", "unexpected or out-of-order record type")
        for field in ("runID", "segmentID", "phase"):
            require(record.get(field) == header[field], "record identity mismatch")
        if kind == "action":
            required_fields(record, "recordType schema runID segmentID phase actionID tokenIndex kind value inputStartNs inputEndNs beforeText afterText status keyIdentifier keyLabel keyFrame pickedCandidate", "action")
            planned = actions[key]
            for field in ("actionID", "kind", "value", "tokenIndex"):
                require(record.get(field) == planned[field], "action differs from frozen plan")
            require(record.get("status") == "performed", "action not performed")
            require(isinstance(record.get("beforeText"), str) and isinstance(record.get("afterText"), str), "action field snapshots missing")
            require(record["beforeText"] == previous_field, "action beforeText breaks actual field continuity")
            require(record["afterText"] != record["beforeText"], "performed action did not change field")
            previous_field = record["afterText"]
            start = integer(record.get("inputStartNs"), "invalid action start")
            end = integer(record.get("inputEndNs"), "invalid action end")
            require(previous_end <= start <= end, "action overlaps or precedes prior observation")
            previous_end = end
            validate_frame(record.get("keyFrame"))
            require(isinstance(record.get("keyIdentifier"), str) and (text_value(record.get("keyLabel")) or planned["kind"] == "space" and record.get("keyLabel") == " "), "actual input element missing")
            if planned["kind"] == "pick":
                picked = record.get("pickedCandidate")
                require(isinstance(picked, str) and picked == planned["value"], "unverified candidate tap")
            else:
                require(record.get("pickedCandidate") is None, "unexpected candidate tap")
            actual_actions[key] = record
        else:
            planned = observations[key]
            for field in ("eventID", "actionID", "when", "tokenIndex", "mode", "typedPrefix"):
                require(record.get(field) == planned[field], "observation differs from frozen plan")
            require(record.get("target") == planned["target"], "observation target differs from manifest")
            require(record.get("observedField") == previous_field, "observation field breaks actual field continuity")
            validate_observation(record, header)
            require(previous_end <= record["snapshotStartNs"], "observation precedes prior input or observation")
            previous_end = record["snapshotEndNs"] if record["mode"] == "commit" else record["windowEndNs"]
            actual_observations[key] = record
        integer(record.get("tokenIndex"), "invalid raw token index")
    required_fields(terminal, "recordType schema runID segmentID phase status actionCount observationCount actualText expectedText endedNs error", "terminal")
    for field in ("runID", "segmentID", "phase"):
        require(terminal.get(field) == header[field], "terminal identity mismatch")
    require(terminal.get("recordType") == "terminal" and terminal.get("schema") == "niv-installed-ab/1" and terminal.get("status") == "complete" and terminal.get("error") is None, "collector did not complete")
    require(integer(terminal.get("actionCount"), "invalid terminal action count") == len(actions) and integer(terminal.get("observationCount"), "invalid terminal observation count") == len(observations), "terminal coverage mismatch")
    require(isinstance(terminal.get("actualText"), str) and terminal.get("expectedText") == fixture["expectedText"], "terminal text binding mismatch")
    require(integer(terminal.get("endedNs"), "invalid terminal timestamp") >= previous_end, "terminal predates completed observations")
    require(terminal["actualText"] == list(actual_actions.values())[-1]["afterText"], "terminal changed after last recorded action")
    action_keys = list(actions)
    for row in actual_observations.values():
        index = action_keys.index(row["actionID"])
        if row["when"] == "before":
            index -= 1
        if index < 0:
            require(row["inputCause"] == "initial", "initial observation has a fake action cause")
            require(header["startedNs"] <= row["inputStartNs"] == row["inputEndNs"], "initial observation has invalid input window")
        else:
            preceding = actual_actions[action_keys[index]]
            require(row["inputCause"] == "action" and row["inputStartNs"] == preceding["inputStartNs"]
                    and row["inputEndNs"] == preceding["inputEndNs"], "observation is not bound to preceding input")
    return {"fixture": fixture, "header": header, "terminal": terminal, "terminalRecordSHA256": digest(record_texts[-1].encode("utf-8")),
            "captureSHA256": digest(capture_bytes), "actions": actual_actions, "observations": actual_observations}


def paired_gate(apple, niv):
    for key in ("fixtureSHA256", "phase", "domain", "language", "hebrewMode", "deviceType", "osVersion", "settings"):
        require(apple["header"][key] == niv["header"][key], "paired run mismatch: " + key)
    for key in ("osBuild", "hostAppBinarySHA256", "qaBundleIdentifier"):
        require(apple["header"]["preflight"][key] == niv["header"]["preflight"][key], "paired preflight mismatch: " + key)
    require(apple["header"]["deviceUDID"] != niv["header"]["deviceUDID"], "paired variants require distinct dedicated devices")
    require(apple["header"]["runID"] != niv["header"]["runID"], "paired variants require distinct run identities")
    require(apple["header"]["hostInstanceID"] != niv["header"]["hostInstanceID"], "paired host instances cannot be identical")


def membership(observation):
    target = normalized(observation["target"])
    return target in {normalized(c["text"]) for c in observation["candidates"] if c["kind"] != "literal" and c["enabled"]}


def window_metrics(rows):
    late_changes, transitions, sample_count, maximum_gap = 0, 0, 0, 0
    for row in rows:
        samples = row["samples"]
        states = [sample_state(sample) for sample in samples]
        sample_count += len(samples)
        transitions += sum(a != b for a, b in zip(states, states[1:]))
        early_equal = next((i for i in range(1, len(states)) if states[i] == states[i - 1]), None)
        late_changes += int(early_equal is not None and any(state != states[early_equal] for state in states[early_equal + 1:]))
        maximum_gap = max(maximum_gap, max((b["startNs"] - a["endNs"] for a, b in zip(samples, samples[1:])), default=0))
    return {"n": len(rows), "budget_ms": OBSERVATION_BUDGET_NS / 1_000_000, "original_sample_count": sample_count,
            "state_transitions": transitions, "changed_after_early_equal_pair": late_changes,
            "max_inter_snapshot_gap_ms": maximum_gap / 1_000_000 if rows else None,
            "max_last_call_overrun_ms": max((row["overrunNs"] for row in rows), default=0) / 1_000_000 if rows else None,
            "later_than_recorded_window": "unknown"}


def bar_metrics(apple, niv):
    keys = [key for key, row in apple["observations"].items() if row["mode"] != "commit"]
    groups = {"all": keys}
    for mode in ("next", "prefix", "typo"):
        groups[mode] = [key for key in keys if apple["observations"][key]["mode"] == mode]
    result = {}
    for name, selected in groups.items():
        counts = {"n": len(selected), "apple_top3": 0, "niv_top3": 0, "both_top3": 0,
                  "only_apple_top3": 0, "only_niv_top3": 0, "neither_top3": 0}
        for key in selected:
            a, b = membership(apple["observations"][key]), membership(niv["observations"][key])
            counts["apple_top3"] += int(a)
            counts["niv_top3"] += int(b)
            counts["both_top3" if a and b else "only_apple_top3" if a else "only_niv_top3" if b else "neither_top3"] += 1
        for provider, run in (("apple", apple), ("niv", niv)):
            counts[provider + "_observation_window"] = window_metrics([run["observations"][key] for key in selected])
            known = [run["observations"][key] for key in selected if run["observations"][key]["defaultSelectedText"] is not None]
            complete = len(known) == len(selected) and bool(selected)
            counts[provider + "_top1"] = {
                "hits": sum(normalized(row["defaultSelectedText"]) == normalized(row["target"]) for row in known) if complete else None,
                "n": len(selected), "default_observed": len(known), "default_unavailable": len(selected) - len(known),
                "basis": "explicit default-selected candidate with external semantic proof",
                "reason": None if complete else "default selection not proven for the complete denominator",
            }
            timed = [run["observations"][key] for key in selected if run["observations"][key]["inputCause"] == "action"]
            durations = [(row["stableObservedAtNs"] - row["inputEndNs"]) / 1_000_000 for row in timed]
            start_durations = [(row["stableObservedAtNs"] - row["inputStartNs"]) / 1_000_000 for row in timed]
            counts[provider + "_latency_ms"] = {
                "n": len(durations), "p50": percentile(durations, .5), "p95": percentile(durations, .95),
                "max": max(durations) if durations else None,
                "initial_observations_not_timed": len(selected) - len(timed),
                "origin": "inputEndNs; synchronous tap overhead excluded from these top-level percentiles",
                "including_synchronous_tap": {"origin": "inputStartNs", "p50": percentile(start_durations, .5), "p95": percentile(start_durations, .95), "max": max(start_durations) if start_durations else None},
            }
        counts["delta_top3_percentage_points"] = 100 * (counts["niv_top3"] - counts["apple_top3"]) / len(selected) if selected else None
        result[name] = counts
    return result


def last_word(text):
    return text.split()[-1] if text.split() else ""


def run_metrics(run):
    terminal = run["terminal"]
    errors = text_error_counts(terminal["expectedText"], terminal["actualText"])
    errors["WER"] = ratio(errors["word_edits"], errors["reference_words"])
    errors["CER"] = ratio(errors["character_edits"], errors["reference_characters"])
    commits = [row for row in run["observations"].values() if row["mode"] == "commit"]
    hits, correct_inputs, false_corrections, no_word = 0, 0, 0, 0
    incorrect_inputs, corrected_inputs = 0, 0
    for row in commits:
        before = run["actions"][row["actionID"]]["beforeText"]
        after = row["observedField"]
        target = normalized(row["target"])
        hit = normalized(last_word(after)) == target
        hits += int(hit)
        if not before or before[-1].isspace():
            no_word += 1
        elif normalized(last_word(before)) == target:
            correct_inputs += 1
            false_corrections += int(not hit)
        else:
            incorrect_inputs += 1
            corrected_inputs += int(hit)
    action_count = len(run["actions"])
    reference_keys = run["fixture"].get("referenceKeystrokes")
    if reference_keys is not None:
        integer(reference_keys, "invalid frozen reference keystroke count", minimum=1)
    return {
        "text_errors": errors,
        "commit": {"n": len(commits), "target_hits": hits, "accuracy": ratio(hits, len(commits)),
                   "correct_input_n": correct_inputs, "false_corrections": false_corrections,
                   "false_correction_rate": ratio(false_corrections, correct_inputs), "empty_input_commits": no_word,
                   "incorrect_input_n": incorrect_inputs, "corrected_inputs": corrected_inputs,
                   "correction_accuracy": ratio(corrected_inputs, incorrect_inputs)},
        "keystrokes": {"performed_actions": action_count,
                       "candidate_taps": sum(a["kind"] == "pick" for a in run["actions"].values()),
                       "delete_taps": sum(a["kind"] == "delete" for a in run["actions"].values()),
                       "reference": reference_keys,
                       "saved": reference_keys - action_count if reference_keys is not None else None,
                       "saved_fraction": ratio(reference_keys - action_count, reference_keys) if reference_keys is not None else None,
                       "reason": None if reference_keys is not None else "plain-typing reference keystrokes were not frozen in the fixture"},
    }


def identity(run):
    header = run["header"]
    fields = ("runID", "keyboard", "phase", "sourceSHA", "buildNumber", "appBinarySHA256", "extensionBinarySHA256", "deviceUDID", "deviceType", "osVersion", "hostInstanceID")
    result = {key: header[key] for key in fields}
    result.update({"sourceRole": header["preflight"]["sourceRole"], "osBuild": header["preflight"]["osBuild"],
                   "captureSHA256": run["captureSHA256"], "terminalRecordSHA256": run["terminalRecordSHA256"]})
    return result


def validate_warm_predecessor(warm, cold):
    learning = warm["header"]["preflight"]["learning"]
    require(cold["header"]["phase"] == "cold", "warm reference is not cold")
    require(warm["header"]["runID"] != cold["header"]["runID"], "warm run requires a new run identity")
    require(warm["header"]["hostInstanceID"] != cold["header"]["hostInstanceID"], "warm run requires a fresh host instance")
    require(learning["previousRunID"] == cold["header"]["runID"] and learning["previousTerminalSHA256"] == cold["terminalRecordSHA256"], "warm predecessor receipt does not bind supplied cold run")
    for key in ("keyboard", "fixtureSHA256", "sourceSHA", "sourceRole", "buildNumber", "appBinarySHA256", "extensionBinarySHA256", "hostAppBinarySHA256", "deviceUDID", "deviceType", "osVersion", "osBuild", "settings"):
        require(warm["header"][key] == cold["header"][key], "warm/cold identity mismatch: " + key)
    cold_learning = cold["header"]["preflight"]["learning"]
    for key in ("resetAtEpochMs", "resetEvidenceSHA256"):
        require(learning[key] == cold_learning[key], "warm pass has a different reset")
    require(warm["header"]["startedNs"] > cold["terminal"]["endedNs"], "warm pass does not follow cold")


def compare(fixture_bytes, apple_bytes, niv_bytes, *, expected_niv_sha, cold_pair=None):
    require(hash_value(expected_niv_sha, 40), "an explicit expected Niv source SHA is required")
    apple = parse_run(apple_bytes, fixture_bytes, "apple", expected_niv_sha)
    niv = parse_run(niv_bytes, fixture_bytes, "niv", expected_niv_sha)
    paired_gate(apple, niv)
    learning = None
    if apple["header"]["phase"] == "warm":
        require(isinstance(cold_pair, tuple) and len(cold_pair) == 2, "warm scoring requires the original cold pair")
        cold_apple = parse_run(cold_pair[0], fixture_bytes, "apple", expected_niv_sha)
        cold_niv = parse_run(cold_pair[1], fixture_bytes, "niv", expected_niv_sha)
        paired_gate(cold_apple, cold_niv)
        validate_warm_predecessor(apple, cold_apple)
        validate_warm_predecessor(niv, cold_niv)
        before = bar_metrics(cold_apple, cold_niv)
        after = bar_metrics(apple, niv)
        learning = {
            "basis": "within-stream cold-to-warm repetition; not held-out generalization",
            "cold_identities": {"apple": identity(cold_apple), "niv": identity(cold_niv)},
            "top3_hit_delta": {mode: {"n": after[mode]["n"], "apple": after[mode]["apple_top3"] - before[mode]["apple_top3"],
                                      "niv": after[mode]["niv_top3"] - before[mode]["niv_top3"]} for mode in after},
        }
    else:
        require(cold_pair is None, "cold run cannot accept a warm-reference input")
    fixture = apple["fixture"]
    return {
        "status": "complete_paired_measurement_not_parity_or_release",
        "schema": "niv-installed-ab-score/1", "fixtureID": fixture["fixtureID"], "fixtureSHA256": digest(fixture_bytes),
        "split": fixture["split"], "domain": fixture["domain"], "language": fixture["language"], "phase": apple["header"]["phase"],
        "coverage": {"planned_actions_per_variant": len(fixture["plannedActions"]),
                     "planned_observations_per_variant": len(fixture["plannedObservations"]), "missing": 0, "excluded_failed_captures": 0},
        "identities": {"apple": identity(apple), "niv": identity(niv)}, "settings": apple["header"]["settings"],
        "bars": bar_metrics(apple, niv), "apple": run_metrics(apple), "niv": run_metrics(niv), "learning": learning,
        "definitions": {
            "bar_and_commit_matching": "NFC, lowercase and typographic-apostrophe folding only; no punctuation deletion, edit-distance credit or unseen candidates. Full-stream WER/CER use the stricter definition below.",
            "top3": "Selectable displayed-set membership in the three observed visual slots; confirmed literals/disabled slots excluded without promoting a fourth slot; incomplete/typo targets differ from the literal prefix.",
            "top1": "Explicit default-selected nonliteral candidate with external semantic proof for the complete denominator; otherwise unavailable.",
            "latency": "Both input-end and input-start to the first observed snapshot in the final identical suffix, after sampling the entire original window. The latter includes synchronous tap overhead. Both include AX observation overhead; these are observational windows, not native engine/device latency or proof of no later changes.",
            "observation_window": "AX calls start only before the original 1500ms deadline; the final synchronous call may cross it once and its overrun is retained. The final two samples must agree and the stable suffix must be exact. Changed-after-early-equal-pair counts observed state changes, not proven engine staleness. Changes beyond the recorded window remain unknown.",
            "percentiles": "Nearest-rank p50/p95; all observations caused by actual input included, initial observations separately counted as not timed.",
            "text_errors": "Full-stream Levenshtein edits; NFC only, case and punctuation preserved. WER uses whitespace tokens; CER uses Unicode code points including whitespace.",
            "false_corrections": "The actual last token immediately before a space was correct and changed away from the intended single-token target in the observed commit. This last-token count does not detect changes to earlier material; full-stream WER/CER retain those errors.",
            "keystrokes": "Actual performed key/space/delete/pick actions against a frozen plain-typing reference count; no inferred potential savings. Paired fixed-action plans have equal action counts and cannot establish suggestion-use savings without actual pick actions; negative savings represent typo/delete overhead.",
            "acceptance": "This is a synthetic installed-simulator measurement protocol. Physical iPad acceptance and release gates remain separate.",
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixture", type=Path)
    parser.add_argument("apple", type=Path)
    parser.add_argument("niv", type=Path)
    parser.add_argument("--expected-niv-sha", required=True)
    parser.add_argument("--cold-apple", type=Path)
    parser.add_argument("--cold-niv", type=Path)
    args = parser.parse_args()
    try:
        require(bool(args.cold_apple) == bool(args.cold_niv), "both cold predecessor captures are required")
        cold_pair = (args.cold_apple.read_bytes(), args.cold_niv.read_bytes()) if args.cold_apple else None
        report = compare(args.fixture.read_bytes(), args.apple.read_bytes(), args.niv.read_bytes(),
                         expected_niv_sha=args.expected_niv_sha, cold_pair=cold_pair)
    except (OSError, UnicodeError, ValueError, TypeError, KeyError, IndexError) as exc:
        print("INCOMPLETE_PAIRED_MEASUREMENT: " + str(exc), file=sys.stderr)
        return 2
    print(json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
