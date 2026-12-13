import copy
import hashlib
import json
import unittest

from score_installed_ab import compare, parse_run, percentile, text_error_counts


NIV_SHA = "a" * 40


def encode(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")


def stream(records):
    return b"\n".join(encode(record) for record in records) + b"\n"


def manifest():
    return {
        "schema": "niv-installed-ab-fixture/1", "fixtureID": "synthetic-protocol-only",
        "split": "development", "segmentID": "synthetic-one-word", "domain": "english",
        "language": "en", "hebrewMode": "off", "expectedText": "and ", "referenceKeystrokes": 4,
        "plannedActions": [{"actionID": "a" + str(i), "kind": "space" if i == 4 else "key",
                            "value": value, "tokenIndex": 0} for i, value in enumerate("and ", 1)],
        "plannedObservations": [
            {"eventID": "o1", "actionID": "a1", "when": "before", "tokenIndex": 0, "mode": "next", "typedPrefix": "", "target": "and"},
            {"eventID": "o2", "actionID": "a1", "when": "after", "tokenIndex": 0, "mode": "prefix", "typedPrefix": "a", "target": "and"},
            {"eventID": "o3", "actionID": "a4", "when": "after", "tokenIndex": 0, "mode": "commit", "typedPrefix": "and", "target": "and"},
        ],
    }


def capture(fixture_bytes, keyboard, *, miss=False, selected=False):
    fixture = json.loads(fixture_bytes)
    fixture_hash = hashlib.sha256(fixture_bytes).hexdigest()
    run_id = "synthetic-run-" + keyboard
    header = {
        "recordType": "header", "schema": "niv-installed-ab/1", "runID": run_id,
        "keyboard": keyboard, "phase": "cold", "fixtureSHA256": fixture_hash,
        **{key: fixture[key] for key in ("fixtureID", "segmentID", "split", "domain", "language", "hebrewMode")},
        "sourceSHA": NIV_SHA if keyboard == "niv" else "b" * 40,
        "sourceRole": "niv-source" if keyboard == "niv" else "qa-harness-source",
        "buildNumber": "synthetic-build", "appBinarySHA256": "1" * 64 if keyboard == "apple" else "2" * 64,
        "extensionBinarySHA256": "3" * 64 if keyboard == "niv" else None, "hostAppBinarySHA256": "1" * 64,
        "deviceUDID": "synthetic-device-" + keyboard, "deviceType": "iPad synthetic fixture",
        "osVersion": "synthetic-OS", "osBuild": "synthetic-build", "hostInstanceID": "synthetic-host-" + keyboard,
        "settings": {"autocorrection": True, "autocapitalization": False, "predictive": True, "cloudEnabled": False, "sessionLog": False},
        "ordering": {"kind": "visual-left-to-right", "rankVerified": False, "defaultSelectionSemanticsVerified": selected},
        "plannedActionCount": 4, "plannedObservationCount": 3, "startedEpochMs": 2000, "startedNs": 1_000_000_000,
        "referenceKeystrokes": fixture["referenceKeystrokes"],
        "latencyDefinition": "synthetic fixture implements documented original AX-pair contract",
    }
    preflight_keys = ("runID", "keyboard", "phase", "fixtureID", "fixtureSHA256", "sourceSHA", "sourceRole", "buildNumber",
                     "appBinarySHA256", "extensionBinarySHA256", "hostAppBinarySHA256", "deviceUDID", "deviceType", "osVersion", "osBuild",
                     "hostInstanceID", "settings", "language", "hebrewMode")
    preflight = {key: copy.deepcopy(header[key]) for key in preflight_keys}
    preflight.update({
        "schema": "niv-installed-ab-preflight/1", "status": "verified", "qaBundleIdentifier": "synthetic.qa",
        "verifiedAtEpochMs": 1000, "hostFocusRequestedAtEpochMs": 800, "hostKeyboardShownAtEpochMs": 850,
        "isolatedSyntheticDevice": True, "containsPersonalData": False, "settingsVerified": True, "settingsEvidenceSHA256": "4" * 64,
        "fullAccess": {"verified": True, "receiptSHA256": "5" * 64, "atEpochMs": 900, "extensionAppearanceEpochMs": 820,
                       "fullAccess": True, "groupAvailable": True} if keyboard == "niv" else None,
        "learning": {"state": "cold", "resetVerified": True, "resetEvidenceSHA256": "6" * 64, "resetAtEpochMs": 500,
                     "previousRunID": None, "previousTerminalSHA256": None, "previousStatus": None, "previousFixtureSHA256": None},
        "defaultSelectionSemanticsVerified": selected, "defaultSelectionEvidenceSHA256": "7" * 64 if selected else None,
    })
    header["preflight"] = preflight
    records = [header]
    base = {"schema": "niv-installed-ab/1", "runID": run_id, "segmentID": fixture["segmentID"], "phase": "cold"}
    now = header["startedNs"] + 1_000_000
    field = ""

    def observe(plan, input_start, input_end, initial=False):
        nonlocal now
        row = {**base, **plan, "recordType": "observation", "captureStatus": "observed", "inputCause": "initial" if initial else "action",
               "inputStartNs": input_start, "inputEndNs": input_end, "observedField": field, "error": None,
               "defaultSelectedText": None, "defaultSelectedProvenance": None, "samples": [], "candidates": [], "stableObservedAtNs": None}
        if plan["mode"] == "commit":
            row["snapshotStartNs"] = now + 1_000_000
            row["snapshotEndNs"] = now + 2_000_000
            now += 2_000_000
        else:
            words = ["any", "are", "as"] if miss and plan["mode"] == "next" else (["a", "and", "ask"] if plan["mode"] == "prefix" else ["and", "are", "as"])
            candidates = [{"text": word, "rawLabel": word, "kind": "literal" if word == "a" else "unknown",
                           "identifier": "synthetic-candidate-" + str(i), "visualSlot": i,
                           "frame": {"x": i * 10, "y": 0, "width": 9, "height": 9}, "rank": None,
                           "selected": selected and word == "and", "enabled": True} for i, word in enumerate(words)]
            default = "and" if selected and "and" in words else None
            for i in range(2):
                row["samples"].append({"startNs": now + (1 + i * 2) * 1_000_000, "endNs": now + (2 + i * 2) * 1_000_000,
                                       "observedField": field, "captureStatus": "observed", "candidates": copy.deepcopy(candidates), "defaultSelectedText": default})
            row.update({"snapshotStartNs": row["samples"][0]["startNs"], "snapshotEndNs": row["samples"][-1]["endNs"],
                        "stableObservedAtNs": row["samples"][0]["endNs"], "candidates": candidates, "defaultSelectedText": default,
                        "defaultSelectedProvenance": {"kind": "AX.isSelected-with-external-default-semantics-proof", "evidenceSHA256": "7" * 64} if default else None})
            now += 4_000_000
        records.append(row)

    observe(fixture["plannedObservations"][0], now, now, initial=True)
    for action in fixture["plannedActions"]:
        before = field
        field += action["value"]
        if miss and action["kind"] == "space":
            field = "bad "
        start, end = now + 1_000_000, now + 2_000_000
        records.append({**base, **action, "recordType": "action", "inputStartNs": start, "inputEndNs": end,
                        "beforeText": before, "afterText": field, "status": "performed", "keyIdentifier": "synthetic-key", "keyLabel": action["value"],
                        "keyFrame": {"x": 0, "y": 0, "width": 1, "height": 1}, "pickedCandidate": None})
        now = end
        if action["actionID"] == "a1":
            observe(fixture["plannedObservations"][1], start, end)
        if action["actionID"] == "a4":
            observe(fixture["plannedObservations"][2], start, end)
    records.append({**base, "recordType": "terminal", "status": "complete", "actionCount": 4, "observationCount": 3,
                    "actualText": field, "expectedText": fixture["expectedText"], "endedNs": now + 1_000_000, "error": None})
    return records


def warm_records(cold_records, fixture_bytes):
    warm = copy.deepcopy(cold_records)
    header = warm[0]
    old_run_id = header["runID"]
    run_id = old_run_id + "-warm"
    for record in warm:
        record["runID"] = run_id
        record["phase"] = "warm"
        for key in ("startedNs", "endedNs", "inputStartNs", "inputEndNs", "snapshotStartNs", "snapshotEndNs", "stableObservedAtNs"):
            if record.get(key) is not None:
                record[key] += 1_000_000_000
        for sample in record.get("samples", []):
            sample["startNs"] += 1_000_000_000
            sample["endNs"] += 1_000_000_000
    header["startedEpochMs"] += 10_000
    preflight = header["preflight"]
    preflight["runID"], preflight["phase"] = run_id, "warm"
    preflight["learning"].update({"state": "warm", "previousRunID": old_run_id,
                                  "previousTerminalSHA256": hashlib.sha256(encode(cold_records[-1])).hexdigest(),
                                  "previousStatus": "complete", "previousFixtureSHA256": hashlib.sha256(fixture_bytes).hexdigest()})
    return warm


class InstalledABScorerTests(unittest.TestCase):
    def setUp(self):
        self.fixture = encode(manifest())
        self.apple = capture(self.fixture, "apple")
        self.niv = capture(self.fixture, "niv", miss=True)

    def score(self, apple=None, niv=None, fixture=None, **kwargs):
        return compare(fixture or self.fixture, stream(apple or self.apple), stream(niv or self.niv), expected_niv_sha=NIV_SHA, **kwargs)

    def test_complete_denominator_preserves_loss_and_false_correction(self):
        result = self.score()
        self.assertEqual(result["bars"]["all"]["n"], 2)
        self.assertEqual(result["bars"]["all"]["only_apple_top3"], 1)
        self.assertEqual(result["bars"]["all"]["delta_top3_percentage_points"], -50)
        self.assertEqual(result["niv"]["commit"]["false_corrections"], 1)
        self.assertEqual(result["niv"]["text_errors"]["WER"], 1)
        self.assertEqual(result["niv"]["text_errors"]["CER"], .5)
        self.assertEqual(result["niv"]["keystrokes"]["saved"], 0)

    def test_initial_next_is_counted_but_has_no_input_latency(self):
        result = self.score()
        self.assertEqual(result["bars"]["next"]["n"], 1)
        self.assertIsNone(result["bars"]["next"]["apple_latency_ms"]["p50"])
        self.assertEqual(result["bars"]["all"]["apple_latency_ms"]["n"], 1)
        self.assertEqual(result["bars"]["all"]["apple_latency_ms"]["initial_observations_not_timed"], 1)
        self.assertEqual(result["bars"]["prefix"]["apple_latency_ms"]["p95"], 2)
        self.assertEqual(result["bars"]["prefix"]["apple_latency_ms"]["including_synchronous_tap"]["p95"], 3)

    def test_ax_visual_order_is_not_top1(self):
        top = self.score()["bars"]["all"]["apple_top1"]
        self.assertIsNone(top["hits"])
        self.assertEqual(top["default_unavailable"], 2)

    def test_explicit_semantic_proof_allows_default_selected(self):
        result = self.score(capture(self.fixture, "apple", selected=True), capture(self.fixture, "niv", selected=True))
        self.assertEqual(result["bars"]["all"]["apple_top1"]["hits"], 2)
        self.assertEqual(result["bars"]["all"]["niv_top1"]["default_observed"], 2)

    def test_missing_records_on_both_sides_do_not_disappear(self):
        del self.apple[1]
        del self.niv[1]
        with self.assertRaisesRegex(ValueError, "missing or extra"):
            self.score()

    def test_out_of_order_actions_are_rejected(self):
        self.niv[2], self.niv[3] = self.niv[3], self.niv[2]
        with self.assertRaisesRegex(ValueError, "out-of-order"):
            self.score()

    def test_settings_and_os_must_match(self):
        self.niv[0]["settings"]["autocorrection"] = False
        self.niv[0]["preflight"]["settings"]["autocorrection"] = False
        with self.assertRaisesRegex(ValueError, "paired run mismatch"):
            self.score()

    def test_actual_candidate_source_must_match_requested_sha(self):
        self.niv[0]["sourceSHA"] = self.niv[0]["preflight"]["sourceSHA"] = "c" * 40
        with self.assertRaisesRegex(ValueError, "requested candidate"):
            self.score()

    def test_full_access_receipt_cannot_precede_current_focus(self):
        self.niv[0]["preflight"]["fullAccess"]["extensionAppearanceEpochMs"] = 799
        with self.assertRaisesRegex(ValueError, "stale for this appearance"):
            self.score()

    def test_full_access_before_didshow_is_legitimate(self):
        self.assertLess(self.niv[0]["preflight"]["fullAccess"]["extensionAppearanceEpochMs"], self.niv[0]["preflight"]["hostKeyboardShownAtEpochMs"])
        self.score()

    def test_same_device_cannot_supply_both_variants(self):
        self.niv[0]["deviceUDID"] = self.niv[0]["preflight"]["deviceUDID"] = self.apple[0]["deviceUDID"]
        with self.assertRaisesRegex(ValueError, "distinct dedicated"):
            self.score()

    def test_unknown_capture_is_not_an_empty_bar(self):
        self.niv[1]["captureStatus"] = "unavailable"
        with self.assertRaisesRegex(ValueError, "unavailable"):
            self.score()

    def test_observed_empty_bar_is_a_counted_miss(self):
        for row in (self.niv[1], self.niv[3]):
            row["candidates"] = []
            for sample in row["samples"]:
                sample["candidates"] = []
        result = self.score()
        self.assertEqual(result["bars"]["all"]["niv_top3"], 0)
        self.assertEqual(result["bars"]["all"]["only_apple_top3"], 2)

    def test_disabled_word_is_not_selectable_and_slots_do_not_shift(self):
        row = self.niv[3]
        row["candidates"][1]["enabled"] = False
        for sample in row["samples"]:
            sample["candidates"][1]["enabled"] = False
        self.assertEqual(self.score()["bars"]["prefix"]["niv_top3"], 0)

    def test_terminal_failure_is_never_a_quality_pass(self):
        self.niv[-1]["status"] = "failed"
        with self.assertRaisesRegex(ValueError, "did not complete"):
            self.score()

    def test_timing_must_bind_the_original_final_equal_pair(self):
        self.niv[3]["stableObservedAtNs"] += 1
        with self.assertRaisesRegex(ValueError, "first successful final-pair"):
            self.score()

    def test_input_timing_cannot_be_borrowed_from_another_action(self):
        self.niv[3]["inputEndNs"] -= 1
        with self.assertRaisesRegex(ValueError, "preceding input"):
            self.score()

    def test_target_and_raw_plan_are_bound_to_frozen_manifest(self):
        self.niv[3]["target"] = "changed"
        with self.assertRaisesRegex(ValueError, "target differs"):
            self.score()

    def test_duplicate_json_keys_are_rejected(self):
        raw = stream(self.apple).replace(b'"recordType":"header"', b'"recordType":"header","recordType":"header"', 1)
        with self.assertRaisesRegex(ValueError, "duplicate JSON"):
            compare(self.fixture, raw, stream(self.niv), expected_niv_sha=NIV_SHA)

    def test_missing_nullable_fields_are_not_silently_inferred(self):
        for name, path, field in (
            ("header", [0], "extensionBinarySHA256"),
            ("preflight", [0, "preflight"], "fullAccess"),
            ("learning", [0, "preflight", "learning"], "previousRunID"),
            ("action", [2], "pickedCandidate"),
            ("observation", [1], "defaultSelectedText"),
            ("sample", [1, "samples", 0], "defaultSelectedText"),
            ("candidate", [1, "candidates", 0], "rank"),
            ("terminal", [-1], "error"),
        ):
            with self.subTest(record=name):
                apple = copy.deepcopy(self.apple)
                obj = apple
                for part in path:
                    obj = obj[part]
                del obj[field]
                with self.assertRaisesRegex(ValueError, "missing .* field"):
                    self.score(apple=apple)

    def test_field_chain_cannot_be_replaced_between_actions(self):
        self.niv[4]["beforeText"] = "invented"
        with self.assertRaisesRegex(ValueError, "beforeText breaks actual field continuity"):
            self.score()

    def test_initial_field_must_be_empty(self):
        self.niv[1]["observedField"] = "invented"
        with self.assertRaisesRegex(ValueError, "observation field breaks actual field continuity"):
            self.score()

    def test_first_action_before_must_be_empty(self):
        self.niv[2]["beforeText"] = "invented"
        with self.assertRaisesRegex(ValueError, "beforeText breaks actual field continuity"):
            self.score()

    def test_committed_field_cannot_differ_from_actual_space_result(self):
        self.niv[7]["observedField"] = "and "
        with self.assertRaisesRegex(ValueError, "observation field breaks actual field continuity"):
            self.score()

    def test_actual_typo_correction_uses_the_recorded_before_and_after(self):
        self.niv[5]["afterText"] = "anf"
        self.niv[6]["beforeText"] = "anf"
        self.niv[6]["afterText"] = self.niv[7]["observedField"] = self.niv[-1]["actualText"] = "and "
        commit = self.score()["niv"]["commit"]
        self.assertEqual(commit["incorrect_input_n"], 1)
        self.assertEqual(commit["corrected_inputs"], 1)
        self.assertEqual(commit["correction_accuracy"], 1)
        self.assertEqual(commit["false_corrections"], 0)

    def test_sample_start_must_bind_original_capture(self):
        self.niv[3]["snapshotStartNs"] += 1
        with self.assertRaisesRegex(ValueError, "snapshot start does not bind"):
            self.score()

    def test_visual_slot_gaps_are_retained_and_fourth_slot_rejected(self):
        for row in (self.niv[3],):
            del row["candidates"][0]
            for sample in row["samples"]:
                del sample["candidates"][0]
        self.assertEqual(self.score()["bars"]["prefix"]["niv_top3"], 1)
        self.niv[3]["candidates"][-1]["visualSlot"] = 3
        with self.assertRaisesRegex(ValueError, "invalid visual slot"):
            self.score()

    def test_equal_candidate_positions_cannot_invent_an_order(self):
        self.niv[3]["candidates"][1]["frame"]["x"] = 0
        with self.assertRaisesRegex(ValueError, "ambiguous visual candidate order"):
            self.score()

    def test_warm_requires_original_cold_capture_and_exact_receipt(self):
        warm_apple, warm_niv = warm_records(self.apple, self.fixture), warm_records(self.niv, self.fixture)
        with self.assertRaisesRegex(ValueError, "original cold pair"):
            self.score(warm_apple, warm_niv)
        result = self.score(warm_apple, warm_niv, cold_pair=(stream(self.apple), stream(self.niv)))
        self.assertEqual(result["learning"]["top3_hit_delta"]["all"]["niv"], 0)
        warm_niv[0]["preflight"]["learning"]["previousTerminalSHA256"] = "0" * 64
        with self.assertRaisesRegex(ValueError, "receipt does not bind"):
            self.score(warm_apple, warm_niv, cold_pair=(stream(self.apple), stream(self.niv)))

    def test_confirmation_results_do_not_echo_raw_text(self):
        fixture = manifest()
        fixture["split"] = "confirmation"
        data = encode(fixture)
        result = self.score(capture(data, "apple"), capture(data, "niv"), fixture=data)
        self.assertNotIn("expectedText", json.dumps(result))
        self.assertNotIn("observedField", json.dumps(result))

    def test_text_errors_preserve_case_punctuation_and_normalize_unicode(self):
        self.assertEqual(text_error_counts("café", "cafe\u0301")["character_edits"], 0)
        self.assertEqual(text_error_counts("A!", "a")["character_edits"], 2)
        self.assertEqual(percentile([1, 2, 3, 4], .5), 2)
        self.assertEqual(percentile([1, 2, 3, 4], .95), 4)


if __name__ == "__main__":
    unittest.main()
