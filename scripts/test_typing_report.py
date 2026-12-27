import json
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("typing-report")
analyze = runpy.run_path(str(SCRIPT))["analyze"]


def insert(text):
    return {"insert": {"_0": text}}


def delete(count):
    return {"delete": {"_0": count}}


def key(c):
    action = {"space": {}} if c == " " else {"character": {"_0": c}}
    return {"input": {"event": {"_0": {"type": {"_0": {"action": action}, "_1": {"key": c}}}}},
            "edits": [insert(c)]}


def tap(pressed, y, selected=None):
    step = key(pressed)
    event = step["input"]["event"]["_0"]["type"]
    event["_1"]["y"] = y
    if selected:
        event["_0"]["secondary"] = selected
        event["_1"]["key"] = selected
        step["edits"] = [insert(selected)]
    return step


def grid(*rows, height=44, top=0, short=0):
    def row(text):
        return [{"key": {"_0": {"action": {"character": {"_0": c}}}}} for c in text]
    return {"layout": {"rows": [row(text) for text in rows], "shortRows": short},
            "metrics": {"keyHeight": height, "numberRowHeight": height / 2, "topInset": top}}


def typed(text):
    return [key(c) for c in text]


def erase(n=1):
    return {"input": {"event": {"_0": {"down": {"_0": {"action": {"delete": {}}}}}}}, "edits": [delete(n)]}


def offer(text, kind="candidate"):
    return {"kind": {kind: {}}, "text": text}


def bar(*words):
    return {"input": {"ranked": {}}, "bar": {"words": [offer(w) for w in words], "emoji": []}}


class ReportTests(unittest.TestCase):
    def cli(self, steps, *flags):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "invented.json"
            path.write_text(json.dumps({"steps": steps}), encoding="utf-8")
            return subprocess.run([sys.executable, SCRIPT, path, *flags], encoding="utf-8",
                                  capture_output=True, check=True).stdout

    def test_archive_and_multiple_inputs_keep_problem_locations_and_aggregate_samples(self):
        problem = {"input": {"pick": {"_0": offer("ים")}}, "ignored": "stale",
                   "touch": {"downLateMS": 12}, "words": {"memoryDelta": {"counts": {"סוד": 3}}}}
        sessions = [{"steps": [problem], "savedAt": "2026-12-22T21:00:00Z"},
                    {"steps": [key("א"), problem], "startedAt": "2026-12-24T00:15:00+02:00",
                     "rankings": [{"step": 1, "used": False}]}]
        with tempfile.TemporaryDirectory() as tmp:
            first, second = Path(tmp) / "one.json", Path(tmp) / "two.json"
            first.write_text(json.dumps({"version": 1, "sessions": sessions}))
            second.write_text(json.dumps({"steps": typed("ים ")}))

            def report(*args):
                result = subprocess.run([sys.executable, SCRIPT, first, second, "--json", *args],
                                        check=True, capture_output=True, encoding="utf-8")
                self.assertNotIn("סוד", result.stdout)
                return json.loads(result.stdout)

            all_logs = report()
            self.assertEqual(all_logs["סיכום"]["מילים"], 2)
            self.assertEqual([(r["מפגש"], r["צעד"]) for r in all_logs["לחיצות שלא התקבלו"]], [(1, 0), (2, 1)])
            self.assertEqual(all_logs["צעדי דירוג שנפסל"], [{"מפגש": 2, "צעד": 1}])
            timing = all_logs["זמנים באלפיות שנייה"]["איחור בלחיצה"]
            self.assertEqual(timing["דגימות"], 2)
            self.assertEqual(timing["צעד מרבי"], {"מפגש": 2, "צעד": 1})
            self.assertEqual(report("--from", "2026-12-23", "--to", "2026-12-23"), report("--session", "2"))
            self.assertEqual(report("--to", "2026-12-22")["מפגש"], 1)
            self.assertEqual(report("--session", "2")["לחיצות שלא התקבלו"][0]["מפגש"], 2)
            self.assertEqual(report("--session", "3")["סיכום"]["מילים"], 1)
            self.assertEqual(report("--from", "2026-12-22")["מפגשים"], [1, 2])
            text = subprocess.check_output([sys.executable, SCRIPT, first], encoding="utf-8")
            self.assertIn("מפגש 2 · צעד 1", text)

    def test_unknown_archive_or_missing_session_fails_without_exposing_input(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "input.json"
            for data in ({"version": 9, "sessions": [{"steps": typed("סוד")}]},
                         {"steps": typed("סוד")}, {"version": 1, "sessions": []}):
                path.write_text(json.dumps(data))
                result = subprocess.run([sys.executable, SCRIPT, path, "--session", "2"], capture_output=True,
                                        encoding="utf-8")
                self.assertEqual(result.returncode, 2)
                self.assertNotIn("סוד", result.stdout + result.stderr)

    def test_memory_is_neither_a_blacklist_nor_a_source(self):
        setup = {"input": {"host": {}}, "words": {"memory": {"counts": {"שלום": 2, "עולם": 1, "נעלם": 3}}}}
        steps = [setup, bar("שלום"), *typed("שלום עולם")]
        for flags in ([], ["--json"]):
            out = self.cli(steps, "--words", *flags)
            self.assertIn("שלום", out)
            self.assertIn("עולם", out)
            self.assertNotIn("נעלם", out)

    def test_split_on_the_completed_word_does_not_count_as_an_early_offer(self):
        steps = [*typed("ביתספר"), bar("בית ספר", "ביתספר"), key(" ")]
        report = analyze({"steps": steps})
        self.assertEqual(report["חשד למילים מחוברות"][0]["צעד הצעה"], 6)
        self.assertNotIn("מקום", report["מילים"][0])

    def test_masking_has_no_effect_on_inferred_undo(self):
        change = dict(key(" "), edits=[delete(4), insert("סירה"), insert(" ")])
        undo = {"input": {"action": {"_0": {"undo": {}}}}, "edits": [delete(5), insert("סור")]}
        session = {"steps": [*typed("סירא"), change, undo]}
        self.assertEqual(analyze(session, hide_text=True)["סיכום"], analyze(session)["סיכום"])

    def test_unlinked_engine_undo_is_still_counted(self):
        step = {"input": {"pick": {"_0": offer("ים", "revert")}}, "undos": 1, "edits": [insert("ים")]}
        result = analyze({"steps": [step]})
        self.assertEqual(result["סיכום"]["ביטולים שזוהו"], 1)
        self.assertEqual(result["צעדי ביטול ללא תיקון מזוהה"], [0])

    def test_immediate_snippet_and_quoted_contact(self):
        setup = {"input": {"host": {}}, "words": {"names": {"dana": "Dana"}},
                 "setup": {"snippets": [{"keyword": "abc", "text": "סודבדוי"}]}}
        expand = dict(key("c"), edits=[insert("c"), delete(3), insert("סודבדוי")])
        steps = [setup, *typed("ab"), expand, *typed(" dana” "), bar("Dana”"),
                 {"input": {"pick": {"_0": offer("Dana”")}}, "ignored": "missing"}]
        for flags in ([], ["--json"]):
            out = self.cli(steps, "--words", *flags)
            self.assertIn("[מוסתר]", out)
            for word in ("סודבדוי", "abc", "dana"):
                self.assertNotIn(word, out.casefold())

    def test_expansion_stays_private_when_typing_continues(self):
        setup = {"input": {"host": {}}, "setup": {"snippets": [{"keyword": "abc", "text": "סודבדוי"}]}}
        expand = dict(key("c"), edits=[insert("c"), delete(3), insert("סודבדוי")])
        steps = [setup, *typed("ab"), expand, *typed("א "), *typed("פתוח")]
        for flags in ([], ["--json"]):
            out = self.cli(steps, "--words", *flags)
            self.assertNotIn("סודבדוי", out)
            self.assertIn("פתוח", out)

    def test_prefix_key_expansion_and_continuation_never_reach_output(self):
        setup = {"input": {"host": {}}, "setup": {"snippets": [{"keyword": "!abc", "text": "SecretSample"}]}}
        prefix = dict(key("!"))
        prefix["input"]["event"]["_0"]["type"]["_0"]["action"] = {"snippetPrefix": {"_0": "!"}}
        expand = dict(key("c"), edits=[insert("c"), delete(4), insert("SecretSample")])
        steps = [setup, prefix, *typed("ab"), expand, *typed("suffix"), bar("SecretSamples", "Secret Samples"),
                 *typed(" public ")]
        for flags in ([], ["--json"]):
            out = self.cli(steps, "--words", *flags)
            for private in ("Secret", "suffix", "abc"):
                self.assertNotIn(private, out)
            self.assertIn("public", out)

    def test_private_continuation_retains_touch_locations_without_letters(self):
        setup = {"input": {"host": {}}, "setup": {"snippets": [{"keyword": "!abc", "text": "Sample"}]}}
        prefix = {"input": {"action": {"_0": {"snippetPrefix": {"_0": "!"}}}}, "edits": [insert("!")]}
        expansion = dict(key("c"), edits=[insert("c"), delete(4), insert("Sample")])
        steps = [setup, {"input": {"grid": {"_0": grid("פ")}}}, prefix, *typed("ab"), expansion,
                 bar("Sampleפ"), tap("פ", 0), tap("ק", 25, "3"), erase(2), key(" ")]
        report = analyze({"steps": steps})
        for group, index in [("חשד להחמצת הסרגל", 7), ("חשד להחלקה מטה", 8)]:
            item, = report[group]
            self.assertEqual(item["צעד"], index)
            self.assertTrue(item["נמחק לאחר מכן"])
            self.assertEqual(item["מילה"], "[מוסתר]")
        self.assertNotIn("Sample", json.dumps(report, ensure_ascii=False))

    def test_composed_private_words_in_offers_picks_and_deleted_touches(self):
        for private in [{"words": {"names": {"secret": "סודבדוי"}}},
                        {"words": {"replacements": {"secret": "סודבדוי"}}},
                        {"setup": {"snippets": [{"keyword": "!abc", "text": "סודבדוי"}]}}]:
            steps = [dict(private, input={"host": {}}), {"input": {"grid": {"_0": grid("ס")}}},
                     bar("סוד בדוים"), tap("ס", 0), *typed("ודבדוים"), erase(8),
                     *typed("סודבדוים"), tap("ק", 25, "3"), erase(9), *typed("סודבדוים "),
                     {"input": {"pick": {"_0": offer("סודבדוים")}}, "ignored": "missing"}]
            for flags in ([], ["--json"], ["--json", "--hide-text"]):
                out = self.cli(steps, "--words", *flags)
                self.assertNotIn("סוד", out)
                self.assertNotIn("בדוי", out)
                self.assertIn("[מוסתר]", out)

    def test_replay_rejects_a_second_file_before_running_coretest(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            script = root / "replay"
            script.write_bytes(SCRIPT.with_name("replay").read_bytes())
            for name in ("a.json", "b.json", "second"):
                (root / name).write_text("{}")
            for name in ("b.json", "missing.json", "second", "../second"):
                result = subprocess.run(["bash", script, "a.json", name], cwd=tmp, capture_output=True)
                self.assertEqual(result.returncode, 2)
                self.assertIn(b"usage:", result.stderr)

    def test_hide_text_and_default_order(self):
        change = dict(key(" "), edits=[delete(4), insert("סירה"), insert(" ")], corrections=1)
        steps = [bar("חוף", "סירה"), *typed("סירא"), change, *typed("ארץ"), erase(), *typed("ז "),
                 bar("בית ספר"), *typed("ביתספר "), {"input": {"pick": {"_0": offer("בחירה")}}, "ignored": "stale"},
                 {"input": {"pick": {"_0": offer("מסך")}}, "edits": [insert("מסך")]}]
        default = json.loads(self.cli(steps, "--json"))
        self.assertNotIn("מילים", default)
        self.assertEqual(list(default)[0:2], ["סיכום", "תיקונים אוטומטיים"])
        self.assertEqual(list(default)[-2:], ["זמנים באלפיות שנייה", "חסר ביומן"])
        self.assertNotIn("מילים (", self.cli(steps))
        for flags in ([], ["--json"]):
            out = self.cli(steps, "--words", "--hide-text", *flags)
            for word in ("סירה", "סירא", "ארז", "ארץ", "מסך", "בחירה", "בית", "חוף"):
                self.assertNotIn(word, out)
            if flags:
                hidden = json.loads(out)
                self.assertEqual(hidden["מילים"][0]["מקום"], 2)
                self.assertEqual(hidden["מילים"][0]["צעד הצעה"], 0)
                self.assertEqual(hidden["סיכום"], default["סיכום"])

    def test_missing_measurements_are_not_claimed(self):
        old = analyze({"steps": typed("שלג")})
        self.assertNotIn("נרשמו", " ".join(old["פירוש"]))
        self.assertIn("זמני צעדים", old["חסר ביומן"])
        self.assertNotIn("סיבות להתעלמות", old["חסר ביומן"])
        self.assertEqual(old["סיבות להתעלמות"], [{"מצב": "לא נרשמו"}])
        self.assertIn("מוני תיקון וביטול", old["חסר ביומן"])

    def test_no_ignored_taps_does_not_imply_missing_support(self):
        steps = [dict(key("א"), timeMS=1, corrections=0, undos=0)]
        report = analyze({"steps": steps})
        self.assertNotIn("סיבות להתעלמות", report["חסר ביומן"])
        self.assertIn("לא נרשמו", self.cli(steps))
        steps.append({"input": {"pick": {"_0": offer("ים")}}, "ignored": "stale"})
        report = analyze({"steps": steps})
        self.assertFalse(report["סיבות להתעלמות"])
        self.assertEqual(len(report["לחיצות שלא התקבלו"]), 1)

    def test_memory_omissions_and_limits_are_attributed_without_exposing_text(self):
        sessions = [{"steps": typed("סוד"), "omittedMemorySteps": [0, 2], "cut": "eventBudget"},
                    {"steps": typed("ים"), "cut": "encodedBytes"}, {"steps": []},
                    {"segment": {"number": 0}, "steps": [], "cut": "memory"}]
        with tempfile.TemporaryDirectory() as tmp:
            file = Path(tmp) / "invented.json"
            file.write_text(json.dumps({"version": 1, "sessions": sessions}))
            cmd = [sys.executable, SCRIPT, file, "--words", "--hide-text"]
            text = subprocess.check_output(cmd, encoding="utf-8")
            self.assertNotIn("סוד", text)
            self.assertIn("מגבלת נפח האירועים", text)
            self.assertIn("מגבלת גודל הקובץ", text)
            self.assertIn("מעט זיכרון פנוי במכשיר", text)
            self.assertIn("זיכרון משוער", text)
            report = json.loads(subprocess.check_output([*cmd, "--json"]))
            self.assertEqual(report["צעדים שבהם תמונת הזיכרון לא נשמרה"], [{"מפגש": 1, "צעד": i} for i in [0, 2]])
            self.assertEqual(report["שחזור עם זיכרון משוער מצעד"], [{"מפגש": 1, "צעד": 0}])
            self.assertEqual([(item["מפגש"], item["צעד"]) for item in report["הקלטות שנקטעו"]],
                             [(1, 3), (2, 2), (4, 0)])
            self.assertEqual(analyze(sessions[0])["צעדים שבהם תמונת הזיכרון לא נשמרה"], [0, 2])
            self.assertFalse(analyze(sessions[2])["הקלטות שנקטעו"])

    def test_continuous_hebrew_and_missing_learned_memory(self):
        session = {"segment": {"number": 0}, "steps": typed("גינול " * 3000), "omittedMemorySteps": [0]}
        session["steps"][0]["words"] = {"memory": {}}
        with tempfile.TemporaryDirectory() as tmp:
            file = Path(tmp) / "invented.json"
            file.write_text(json.dumps({"version": 1, "sessions": [session]}))
            cmd = [sys.executable, SCRIPT, file]
            text = subprocess.check_output(cmd, encoding="utf-8")
            self.assertIn("הזיכרון שנלמד לא נשמר ביומן.", text)
            self.assertIn("אין להסיק מכך שהוא היה ריק", text)
            report = json.loads(subprocess.check_output([*cmd, "--json"]))
            self.assertEqual(report["סיכום"]["מילים"], 3000)
            self.assertEqual(report["שחזור עם זיכרון משוער מצעד"], [{"מפגש": 1, "צעד": 0}])

    def test_missing_segment_warns_and_keeps_private_collections_masked(self):
        opening = {"number": 3, "words": {"names": {"גינול": "גינול"}, "memory": {}}}
        tail = {"segment": opening, "steps": typed("גינול ")}
        report = analyze(tail)
        self.assertIn("חסרים קטעים", report["אזהרות"][0]["הודעה"])
        self.assertIn("הזיכרון שנלמד", report["אזהרות"][1]["הודעה"])
        self.assertNotIn("גינול", json.dumps(report, ensure_ascii=False))

    def test_multiword_correction_and_revert(self):
        change = dict(key(" "), edits=[delete(8), insert("We’ll see"), insert(" ")], corrections=1)
        revert = {"input": {"pick": {"_0": offer("Well see", "revert")}},
                  "edits": [delete(9), insert("Well see"), insert(" ")], "undos": 1}
        result = analyze({"steps": [*typed("Well see"), change, erase(), revert]})
        self.assertEqual(result["תיקונים אוטומטיים"], [
            {"לפני": "Well see", "אחרי": "We’ll see", "צעד": 8, "בוטל בצעד": 10, "מקור": "מונה המנוע"}])
        self.assertEqual(result["סיכום"]["ביטולים שזוהו"], 1)
        self.assertEqual([w["מילה"] for w in result["מילים"]], ["Well", "see"])

    def test_late_and_clipped_host_echo_but_not_a_new_field(self):
        def host(text):
            return {"input": {"host": {}}, "reads": [{"before": text}]}
        steps = [*typed("אב"), host("א"), key("ג"), host("בג"), host("אחר"), key("ד")]
        self.assertEqual([w["מילה"] for w in analyze({"steps": steps})["מילים"]], ["אבג", "ד"])

    def test_delete_across_words(self):
        result = analyze({"steps": [*typed("בית ספר "), erase(6), key("ם")]})
        self.assertEqual([w["מילה"] for w in result["מילים"]], ["בים"])
        self.assertEqual(result["מחיקה והקלדה חוזרת"][0]["לפני"], "בית")

    def test_emoji_occludes_last_slot(self):
        row = bar("one", "two", "and", "extra")
        row["bar"]["emoji"] = ["🍕"]
        result = analyze({"steps": [*typed("pizza "), row, *typed("and extra two")]})
        self.assertEqual([w.get("מקום") for w in result["מילים"]], [None, None, None, 2])

    def test_repeated_backspace_across_words(self):
        steps = [*typed("בית ספר "), *[erase() for _ in range(6)], key("ם")]
        result = analyze({"steps": steps})
        self.assertEqual([w["מילה"] for w in result["מילים"]], ["בים"])
        self.assertEqual(result["מחיקה והקלדה חוזרת"][0]["לפני"], "בית")

    def test_undo_redo(self):
        undo = {"input": {"action": {"_0": {"undo": {}}}}, "edits": [delete(4)]}
        redo = {"input": {"action": {"_0": {"redo": {}}}}, "edits": [insert("שלום")]}
        self.assertEqual(analyze({"steps": [*typed("שלום"), undo, redo]})["מילים"],
                         [{"מילה": "שלום", "צעד": 5}])

    def test_emoji_is_one_swift_character(self):
        for emoji in ("👨‍👩‍👧‍👦", "👍🏽", "🇮🇱"):
            steps = [*typed("אב"), key(emoji), erase(), key("ג")]
            self.assertEqual([w["מילה"] for w in analyze({"steps": steps})["מילים"]], ["אבג"])

    def test_separate_inserts_can_extend_a_swift_character(self):
        for cluster in ("נִ", "👨‍👩‍👧‍👦", "🇮🇱"):
            steps = [*typed("אב" + cluster), erase(), key("ג")]
            self.assertEqual([w["מילה"] for w in analyze({"steps": steps})["מילים"]], ["אבג"])

    def test_middle_final_but_not_punctuation(self):
        for final in "םןץףך":
            steps = typed(f"א{final}ב א{final}׳ב א{final}״ב א{final}'ב א{final}\"ב א{final} ")
            hits = analyze({"steps": steps})["חשד להחמצת הסרגל"]
            self.assertEqual([(h["צעד"], h["מקור"]) for h in hits], [(1, "הסקה")])

    def test_top_row_from_hebrew_layout_and_words_snapshot(self):
        setup = {"input": {"host": {}}, "words": {"grid": grid("קראטוןםפ", "שדגכעיחלךף")}}
        steps = [setup, bar("מחר"), tap("ק", -5), key(" "), tap("ל", -5), key(" "), tap("פ", 2),
                 tap("ק", 0), tap("פ", 23), key(" "), tap("ם", 23), key(" ")]
        result = analyze({"steps": steps})
        self.assertEqual([(h["צעד"], h["גובה מגע"]) for h in result["חשד להחמצת הסרגל"]],
                         [(2, -5), (6, 2), (7, 0)])

    def test_edge_uses_physical_first_row_height_and_current_bar(self):
        setup = {"input": {"grid": {"_0": grid("פש", "א")}}}
        steps = [setup, tap("ש", 1), key(" "), bar("חוף"), tap("ש", 1), key(" "), tap("א", 0),
                 key(" "), tap("ש", 23), tap("פ", 23), key(" "), dict(bar("שיר"), stale=True), tap("ש", -5)]
        hits = analyze({"steps": steps})["חשד להחמצת הסרגל"]
        self.assertEqual([(h["צעד"], h["צעד הצעה"], h["מקור"]) for h in hits], [(4, 3, "הסקה")])
        for height, expected in [(32, False), (64, True)]:
            setup = {"input": {"grid": {"_0": grid("פש", height=height, top=2)}}}
            hits = analyze({"steps": [setup, bar("חוף"), tap("ש", 8)]})["חשד להחמצת הסרגל"]
            self.assertEqual(bool(hits), expected)
        numbers = {"input": {"grid": {"_0": grid("123", "פש", short=1)}}}
        self.assertFalse(analyze({"steps": [numbers, bar("חוף"), tap("ש", 1), tap("3", 4)]})["חשד להחמצת הסרגל"])

    def test_no_edge_guess_without_grid_or_tap(self):
        setup = {"input": {"grid": {"_0": grid("ק")}}}
        no_tap = key("ק")
        del no_tap["input"]["event"]["_0"]["type"]["_1"]
        for steps, missing in [([bar("קר"), tap("ק", 0)], "מידות רשת המקשים"),
                               ([setup, bar("קר"), no_tap], "גובה מגע במקש")]:
            report = analyze({"steps": steps})
            self.assertFalse(report["חשד להחמצת הסרגל"])
            self.assertIn(missing, report["חסר ביומן"])

    def test_digit_between_hebrew_letters_is_not_a_flick(self):
        steps = typed("אב3ג 3אב אב3 123 abc3d") + [tap("3", 3, "ק"), key("א")]
        alternate = tap("ק", 25, "4")
        alternate["input"]["event"]["_0"]["type"]["_0"]["secondary"] = "3"
        result = analyze({"steps": steps + [alternate, erase()], "layout": "iPad"})
        self.assertFalse(result["חשד להחלקה מטה"])
        self.assertFalse(result["החלקות מטה ללא חשד לטעות"])

    def test_flick_is_recorded_but_accident_is_inferred(self):
        steps = [tap("ק", 24, "3"), key("א"), key(" "), key("ז"), tap("ש", 65, "!"), key(" "),
                 tap("פ", 42, "0"), key(" "), tap("ד", 65, "@"), erase()]
        result = analyze({"steps": steps})
        hits = result["חשד להחלקה מטה"]
        self.assertEqual([(h["צעד"], h["תו"], h["נמחק לאחר מכן"]) for h in hits],
                         [(0, "3", False), (4, "!", False), (8, "@", True)])
        self.assertTrue(all(h["מקור"] == "אירוע הקלדה" and h["טעות בשוגג"] == "הסקה" for h in hits))
        self.assertEqual([h["צעד"] for h in result["החלקות מטה ללא חשד לטעות"]], [6])

    def test_legacy_flick_pair_but_not_a_long_press_or_reversed_event(self):
        steps = []
        for c, result, extra in [("ק", "3", {}), ("ק", "3", {"holdPick": "3"}),
                                 ("ק", "4", {}), ("3", "ק", {}), ("ש", "!", {})]:
            step = tap(c, 25, result)
            pressed = step["input"]["event"]["_0"]["type"]["_0"]
            del pressed["secondary"]
            pressed.update(extra)
            steps.extend([step, erase()])
        hits = analyze({"steps": steps})["חשד להחלקה מטה"]
        self.assertEqual([item["צעד"] for item in hits], [0, 8])

    def test_deleted_problems_survive_merged_and_separate_files(self):
        setup = {"input": {"grid": {"_0": grid("קראטוןםפ")}}}
        steps = [setup, tap("ק", 23, "3"), key("ג"), erase(2), bar("גינה"), tap("פ", -2), erase(),
                 *typed("בית"), bar("בית חוף"), bar("הוחלף"), *typed("םחוף"), erase(7)]
        session = {"steps": steps}
        merged = {"version": 1, "sessions": [{"steps": []}, session], "skipped": 2}
        with tempfile.TemporaryDirectory() as tmp:
            one, many = Path(tmp) / "one.json", Path(tmp) / "many.json"
            one.write_text(json.dumps(session))
            many.write_text(json.dumps(merged))
            for files, numbers, skipped in [([one], [1], 0), ([many], [2], 2), ([one, many], [1, 3], 2),
                                             ([many, many, "--session", "4"], [4], 4)]:
                args = [sys.executable, SCRIPT, *files, "--hide-text"]
                out = subprocess.check_output([*args, "--json"], encoding="utf-8")
                text = subprocess.check_output(args, encoding="utf-8")
                for secret in ("בית", "חוף", "גינה", "הוחלף", "3ג"):
                    self.assertNotIn(secret, out + text)
                report = json.loads(out)
                self.assertEqual(report.get("מפגשים שדולגו בייצוא", 0), skipped)
                if skipped:
                    self.assertIn(f"מפגשים שדולגו בייצוא — {skipped}", text)
                self.assertEqual(report["סיכום"]["מילים"], 0)
                for label, positions in [("חשד להחלקה מטה", [1]), ("חשד להחמצת הסרגל", [5, 12]),
                                         ("חשד למילים מחוברות", [15])]:
                    self.assertEqual([(h.get("מפגש", report.get("מפגש")), h["צעד"]) for h in report[label]],
                                     [(n, i) for n in numbers for i in positions])
                    self.assertTrue(all(h["נמחק לאחר מכן"] for h in report[label]))
                self.assertEqual(report["חשד למילים מחוברות"][0]["צעד הצעה"], 10)
                for hit in report["חשד להחלקה מטה"]:
                    self.assertEqual((hit["מקש"], hit["תו"], hit["מילה"]), ("[מוסתר]",) * 3)

    def test_split_and_final_are_preserved_on_backspacing(self):
        steps = [*typed("של"), bar("שלום רב"), bar("חדש"), *typed("ומרב"), erase(), erase(), erase()]
        result = analyze({"steps": steps})
        self.assertEqual([h["צעד"] for h in result["חשד למילים מחוברות"]], [7])
        self.assertFalse(result["חשד להחמצת הסרגל"])
        result = analyze({"steps": [*typed("שלוםרב"), bar("שלום רב"), erase(2)]})
        self.assertEqual(result["חשד להחמצת הסרגל"][0]["צעד"], 3)
        self.assertFalse(result["חשד להחמצת הסרגל"][0]["נמחק לאחר מכן"])
        self.assertTrue(result["חשד למילים מחוברות"][0]["נמחק לאחר מכן"])

    def test_wrong_final_can_replace_one_letter_of_an_offered_split(self):
        for word, expected in [("ביתםפר", 1), ("ביתמפר", 0), ("ביתםפק", 0)]:
            steps = [*typed("בית"), bar("בית ספר"), bar("אחר"), *typed(word[3:]), erase(len(word))]
            found = analyze({"steps": steps})["חשד למילים מחוברות"]
            self.assertEqual(len(found), expected)

    def test_deleted_findings_hide_private_collections(self):
        for setup in [{"words": {"names": {"person": "פלוני"}}},
                      {"words": {"replacements": {"abbr": "פלוני"}}},
                      {"setup": {"snippets": [{"keyword": "abc", "text": "פלוני"}]}}]:
            steps = [dict(setup, input={"host": {}}), {"input": {"grid": {"_0": grid("פ")}}},
                     bar("פלוני"), tap("פ", -1), *typed("לוני"), erase(5),
                     bar("פלוני שם"), *typed("פלונישם"), erase(7)]
            for flags in ([], ["--json"]):
                out = self.cli(steps, "--words", *flags)
                self.assertNotIn("פלוני", out)
                self.assertIn("[מוסתר]", out)

    def test_private_word_with_deleted_flick_is_masked(self):
        step = {"input": {"host": {}}, "words": {"replacements": {"abbr": "סודבדוי"}}}
        report = analyze({"steps": [step, *typed("סודבדוי"), tap("ק", 30, "3"), erase(8)]})
        finding, = report["חשד להחלקה מטה"]
        self.assertEqual(finding["מילה"], "[מוסתר]")
        self.assertNotIn("סודבדוי", json.dumps(report, ensure_ascii=False))

    def test_punctuation_and_space_replacements_are_not_word_corrections(self):
        for old in [" ", "!", "...", "׳"]:
            replacement = dict(key("."), edits=[delete(len(old)), insert(". ")])
            for step in [replacement, dict(replacement, corrections=1)]:
                result = analyze({"steps": [*typed("ים" + old), step]})
                self.assertFalse(result["תיקונים אוטומטיים"])
                self.assertEqual(result["סיכום"]["תיקונים"], 0)
                self.assertFalse(result["מחיקה והקלדה חוזרת"])

    def test_offered_split_must_match_the_joined_word(self):
        steps = [*typed("בית"), bar("בית ספר"), *typed("ספר בית ספר ביתספק ")]
        hits = analyze({"steps": steps})["חשד למילים מחוברות"]
        self.assertEqual([(h["צעד"], h["צעד הצעה"], h["מקור"]) for h in hits], [(6, 3, "הסקה")])

    def test_old_correction_and_revert(self):
        correction = dict(key(" "), edits=[delete(4), insert("שלום"), insert(" ")])
        undo = {"input": {"pick": {"_0": offer("שלומ", "revert")}},
                "edits": [delete(4), insert("שלומ"), insert(" ")]}
        result = analyze({"steps": typed("שלומ") + [correction, erase(), undo]})
        self.assertEqual(result["תיקונים אוטומטיים"], [
            {"צעד": 4, "לפני": "שלומ", "אחרי": "שלום", "בוטל בצעד": 6, "מקור": "הסקה"}])
        self.assertEqual(result["מילים"], [{"מילה": "שלומ", "צעד": 6}])
        self.assertIn("זמני מגע", result["חסר ביומן"])
        self.assertIn("דירוגים מתוזמנים", result["חסר ביומן"])

    def test_manual_partial_and_whole_word_retyping(self):
        steps = typed("שלור") + [erase()] + typed("ם בית ") + [erase(4)] + typed("חתול ")
        result = analyze({"steps": steps})
        self.assertEqual(result["מחיקה והקלדה חוזרת"], [
            {"לפני": "שלור", "אחרי": "שלום", "צעד מחיקה": 4, "צעד": 6},
            {"לפני": "בית", "אחרי": "חתול", "צעד מחיקה": 11, "צעד": 16}])
        self.assertEqual(len(result["מילים"]), 2)

    def test_early_offer_final_letters_quotes_and_late_offer(self):
        steps = [bar("שר", "צה״ל"), *typed('צה"ל '), bar("מלכ"), *typed("מלך "),
                 bar("ג׳אז"), *typed("ג'אז "), *typed("בית"), bar("בית"), key(" ")]
        result = analyze({"steps": steps})
        self.assertEqual([w.get("מקום") for w in result["מילים"]], [2, 1, 1, None])
        self.assertEqual(result["בסרגל לפני ההשלמה"]["אחוז"], 75)
        self.assertEqual(result["בסרגל לפני ההשלמה"]["לפי מקום"], {"1": 2, "2": 1})

    def test_accepted_ignored_and_unknown(self):
        pick = {"input": {"pick": {"_0": offer("ספר")}}}
        emoji = {"input": {"pickEmoji": {"_0": "🐳"}}}
        result = analyze({"steps": [dict(pick, ignored="stale"), dict(emoji, ignored="missing"),
                                    dict(pick, edits=[insert("ספר"), insert(" ")]), emoji]})
        self.assertEqual([i["צעד"] for i in result["לחיצות שלא התקבלו"]], [0, 1])
        self.assertEqual(result["בחירות"], [{"צעד": 2, "סוג": "מילה", "הצעה": "ספר"}])
        self.assertEqual(result["לחיצות ללא עריכה שסיבתן אינה ידועה"], [3])

    def test_reranking_same_bar_and_stale_bar(self):
        stale = {"input": {"host": {}}, "stale": True}
        fresh = {"input": {"ranked": {}}, "stale": False}
        steps = [bar("שלום"), stale, *[dict(k, stale=True) for k in typed("שלום ")], fresh, *typed("שלום")]
        words = analyze({"steps": steps})["מילים"]
        self.assertNotIn("מקום", words[0])
        self.assertEqual(words[1]["מקום"], 1)
        self.assertEqual(words[1]["צעד הצעה"], 0)

    def test_counter_overrides_replacement_heuristic(self):
        edit = dict(key(" "), edits=[delete(3), insert("שלום"), insert(" ")])
        steps = [*typed("שלם"), dict(edit, corrections=0), *typed("שלם"), dict(edit, corrections=1)]
        changes = analyze({"steps": steps})["תיקונים אוטומטיים"]
        self.assertEqual(changes, [{"צעד": 7, "לפני": "שלם", "אחרי": "שלום", "מקור": "מונה המנוע"}])

    def test_swift_event_wrapper_and_action_in_one_session(self):
        steps = []
        for c in "שלור":
            steps += [{"input": {"event": {"_0": {"down": {"_0": {"action": {"character": {"_0": c}}}}}}}},
                      key(c), {"input": {"event": {"_0": {"up": {}}}}}]
        steps += [erase(), {"input": {"event": {"_0": {"up": {}}}}},
                  {"input": {"action": {"_0": {"character": {"_0": "ם"}}}}, "edits": [insert("ם")]}]
        self.assertEqual(analyze({"steps": steps})["מחיקה והקלדה חוזרת"],
                         [{"לפני": "שלור", "אחרי": "שלום", "צעד מחיקה": 12, "צעד": 14}])

    def test_rank_time_and_latency(self):
        steps = [dict(key("ב"), timeMS=i, touch={"upLateMS": i}) for i in range(1, 21)]
        result = analyze({"steps": steps, "rankings": [
            {"step": 2, "requestedMS": 1, "startedMS": 3, "finishedMS": 8, "receivedMS": 10,
             "checkerMS": 1, "used": False}]})
        times = result["זמנים באלפיות שנייה"]
        self.assertEqual(times["איחור בשחרור"], {"חציון": 10.5, "אחוזון 95": 19, "מרבי": 20,
                                                "דגימות": 20, "צעד מרבי": 19, "צעדים מאחוזון 95": [19, 18]})
        self.assertEqual(times["חישוב הדירוג"]["מרבי"], 5)
        self.assertEqual(result["צעדי דירוג שנפסל"], [2])

    def test_cli_never_emits_private_collections_or_their_expansions(self):
        private = ["פרטיזיכרון", "שםסודי", "תוכןקטע", "ביטויסודי"]
        setup = {"input": {"host": {}}, "words": {"memory": {"counts": {private[0]: 4}},
                 "names": {"person": private[1]}, "replacements": {"abbr": private[3]}},
                 "setup": {"snippets": [{"name": private[0], "text": private[2]}]}}
        session = {"steps": [setup, *typed(" ".join(private) + " יפה "),
                             *typed("abbr"), dict(key(" "), edits=[delete(4), insert(private[3]), insert(" ")])]}
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "invented.json"
            path.write_text(json.dumps(session, ensure_ascii=False), encoding="utf-8")
            for args in ([], ["--json"]):
                run = subprocess.run([sys.executable, SCRIPT, path, "--words", *args], encoding="utf-8",
                                     capture_output=True, check=True)
                self.assertIn("יפה", run.stdout)
                for word in private + ["abbr"]:
                    self.assertNotIn(word, run.stdout + run.stderr)
                if args:
                    self.assertEqual(json.loads(run.stdout), analyze(session))
            self.assertEqual(list(Path(tmp).iterdir()), [path])


if __name__ == "__main__":
    unittest.main()
