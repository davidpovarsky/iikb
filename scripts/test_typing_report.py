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
                 "setup": {"snippets": [{"text": private[2]}]}}
        session = {"steps": [setup, *typed(" ".join(private) + " יפה "),
                             *typed("abbr"), dict(key(" "), edits=[delete(4), insert(private[3]), insert(" ")])]}
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "invented.json"
            path.write_text(json.dumps(session, ensure_ascii=False), encoding="utf-8")
            for args in ([], ["--json"]):
                run = subprocess.run([sys.executable, SCRIPT, path, *args], encoding="utf-8",
                                     capture_output=True, check=True)
                self.assertIn("יפה", run.stdout)
                for word in private + ["abbr"]:
                    self.assertNotIn(word, run.stdout + run.stderr)
                if args:
                    self.assertEqual(json.loads(run.stdout), analyze(session))
            self.assertEqual(list(Path(tmp).iterdir()), [path])


if __name__ == "__main__":
    unittest.main()
