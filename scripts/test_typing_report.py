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
        self.assertIn("סיבות להתעלמות", old["חסר ביומן"])
        self.assertIn("מוני תיקון וביטול", old["חסר ביומן"])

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
        row = [{"key": {"_0": {"action": {"character": {"_0": c}}}}} for c in "קראטוןםפ"]
        setup = {"input": {"host": {}}, "words": {"grid": {"layout": {"rows": [row]}}}}
        result = analyze({"steps": [setup, bar("מחר"), *typed("ק ל פ")]})
        self.assertEqual([h["צעד"] for h in result["חשד להחמצת הסרגל"]], [2, 6])

    def test_lone_letter_uses_first_letter_row_and_current_bar(self):
        def row(text):
            return [{"key": {"_0": {"action": {"character": {"_0": c}}}}} for c in text]
        grid = {"input": {"grid": {"_0": {"layout": {"rows": [row("123"), row("פש"), row("א")]}}}}}
        steps = [grid, *typed("ש "), bar("חוף"), *typed("ש א שפ "), dict(bar("שיר"), stale=True), key("ש")]
        hits = analyze({"steps": steps})["חשד להחמצת הסרגל"]
        self.assertEqual([(h["צעד"], h["צעד הצעה"], h["מקור"]) for h in hits], [(4, 3, "הסקה")])

    def test_digit_between_hebrew_letters(self):
        steps = typed("אב3ג 3אב אב3 123 abc3d")
        hits = analyze({"steps": steps, "layout": "iPad"})["חשד להחלקה מטה"]
        self.assertEqual([(h["צעד"], h["מקור"]) for h in hits], [(2, "הסקה")])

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
