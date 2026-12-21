import hashlib
import unittest

from strict_barmatch import compare as strict_compare


def ordering(a, b, kind="ranked"):
    return {name: {"kind": kind, "provenance": "synthetic fixture: ordering specified by the case", "sha256": hashlib.sha256(text.encode("utf-8")).hexdigest()} for name, text in (("apple", a), ("niv", b))}


def compare(manifest, apple, niv):
    return strict_compare(manifest, apple, niv, order_metadata=ordering(apple, niv))


class StrictBarMatchTests(unittest.TestCase):
    manifest = "אני רוצה\n"
    a = "0|0|אני|אני,הוא|“א”,אני,אם|“אנ”,אני,אנחנו\n0|1|רוצה|רוצה,צריך|“ר”,רוצה,רבה|“רו”,רוצה,רוצים\n"
    b = "0|0|אני|הוא,אני|א,אם,אני|אנ,אנחנו,אני\n0|1|רוצה|צריך,רוצה|ר,רבה,רוצה|רו,רוצים,רוצה\n"

    def test_complete_pair_and_rank(self):
        r = compare(self.manifest, self.a, self.b)
        self.assertEqual(r["words"], 2)
        self.assertEqual(r["metrics"]["next"]["apple_top1"], 2)
        self.assertEqual(r["metrics"]["next"]["niv_top1"], 0)
        for stage in r["metrics"].values():
            self.assertEqual(stage["n"], 2)
            self.assertEqual(stage["both_top3"], 2)
            self.assertEqual(stage["delta_top3_percentage_points"], 0)

    def test_missing_rows_in_both_rejected(self):
        a = self.a.splitlines()[0] + "\n"
        with self.assertRaisesRegex(ValueError, "missing rows"):
            compare(self.manifest, a, a)

    def test_duplicate_rejected(self):
        with self.assertRaisesRegex(ValueError, "duplicate"):
            compare(self.manifest, self.a + self.a.splitlines()[0] + "\n", self.b)

    def test_wrong_target_rejected(self):
        with self.assertRaisesRegex(ValueError, "target mismatch"):
            compare(self.manifest, self.a, self.b.replace("|רוצה|צריך", "|רוצים|צריך"))

    def test_truncated_stage_rejected(self):
        b = self.b.replace("|רו,רוצים,רוצה", "")
        with self.assertRaisesRegex(ValueError, "missing or extra stage"):
            compare(self.manifest, self.a, b)

    def test_ambiguous_empty_capture_rejected(self):
        with self.assertRaisesRegex(ValueError, "ambiguous empty"):
            compare(self.manifest, self.a, self.b.replace("|הוא,אני|", "||"))

    def test_verified_empty_is_miss_not_omitted(self):
        r = compare(self.manifest, self.a, self.b.replace("|הוא,אני|", "|@EMPTY@|"))
        m = r["metrics"]["next"]
        self.assertEqual(m["n"], 2)
        self.assertEqual(m["only_apple_top3"], 1)
        self.assertEqual(m["delta_top3_percentage_points"], -50)

    def test_extra_row_rejected(self):
        with self.assertRaisesRegex(ValueError, "unexpected row"):
            compare(self.manifest, self.a, self.b + "0|2|שלום|שלום|ש,שלום|של,שלום\n")

    def test_fourth_slot_is_ambiguous_and_rejected(self):
        with self.assertRaisesRegex(ValueError, "more than three visible slots"):
            compare(self.manifest, self.a, self.b.replace("|הוא,אני|", "|הוא,היא,את,אני|"))

    def test_exclude_fully_typed_stage(self):
        r = compare("לא\n", "0|0|לא|לא|ל,לא|לא\n", "0|0|לא|לא|ל,לא|לא\n")
        self.assertNotIn("prefix2", r["metrics"])
        self.assertEqual(r["metrics"]["prefix1"]["both_top3"], 1)

    def test_no_empty_manifest(self):
        with self.assertRaisesRegex(ValueError, "empty manifest"):
            compare("", "", "")

    def test_paired_loss_detected(self):
        r = compare(self.manifest, self.a, self.b.replace("|צריך,רוצה|", "|צריך,אפשר|"))
        self.assertEqual(r["metrics"]["next"]["only_apple_top3"], 1)
        self.assertEqual(r["metrics"]["next"]["niv_top3"], 1)


    def test_unquoted_prefix_is_a_real_candidate_not_a_literal(self):
        bar = "0|0|and|and,are|a,and,as|an,and,any\n"
        result = compare("and\n", bar, bar)
        self.assertEqual(result["metrics"]["prefix1"]["apple_top1"], 0)
        self.assertEqual(result["metrics"]["prefix1"]["apple_slot1"], 0)

    def test_explicit_literal_keeps_its_physical_slot(self):
        bar = "0|0|and|and|“a”,and,as|“an”,and,any\n"
        result = compare("and\n", bar, bar)
        self.assertEqual(result["metrics"]["prefix1"]["apple_top1"], 1)
        self.assertEqual(result["metrics"]["prefix1"]["apple_slot1"], 0)

    def test_visual_order_cannot_prove_top1(self):
        meta = ordering(self.a, self.b, "visual-rtl")
        result = strict_compare(self.manifest, self.a, self.b, order_metadata=meta)
        self.assertIsNone(result["metrics"]["next"]["apple_top1"])
        self.assertIsNone(result["metrics"]["next"]["niv_top1"])
        self.assertEqual(result["metrics"]["next"]["apple_slot1"], 2)

    def test_order_provenance_must_bind_this_capture(self):
        meta = ordering(self.a, self.b)
        meta["apple"]["sha256"] = "0" * 64
        with self.assertRaisesRegex(ValueError, "does not bind"):
            strict_compare(self.manifest, self.a, self.b, order_metadata=meta)
        with self.assertRaisesRegex(ValueError, "order metadata required"):
            strict_compare(self.manifest, self.a, self.b)

    def test_unknown_order_cannot_establish_rank(self):
        meta = ordering(self.a, self.b, "AX-traversal")
        with self.assertRaisesRegex(ValueError, "unknown ordering"):
            strict_compare(self.manifest, self.a, self.b, order_metadata=meta)

    def test_continuous_capture_order_must_match_manifest(self):
        reverse = "\n".join(self.a.splitlines()[::-1]) + "\n"
        with self.assertRaisesRegex(ValueError, "out-of-order"):
            compare(self.manifest, self.a, reverse)

    def test_hebrew_marks_are_one_character_in_collector(self):
        bar = "0|0|אָ|אָ|“אָ”\n"
        result = compare("אָ\n", bar, bar)
        self.assertEqual(result["metrics"]["next"]["apple_top3"], 1)
        self.assertNotIn("prefix1", result["metrics"])

    def test_unicode_normalization_does_not_change_character_stages(self):
        bar = "0|0|café|café|“c”,café|“ca”,café\n"
        result = compare("cafe\u0301\n", bar, bar)
        self.assertEqual(result["metrics"]["prefix2"]["apple_top1"], 1)
        pointed = "0|0|אֶרֶץ|אֶרֶץ|“אֶ”,אֶרֶץ|“אֶרֶ”,אֶרֶץ\n"
        result = compare("אֶרֶץ\n", pointed, pointed)
        self.assertEqual(result["metrics"]["prefix1"]["apple_top1"], 1)

    def test_unsupported_graphemes_fail_instead_of_misscoring(self):
        bar = "0|0|👩‍💻|👩‍💻|👩‍💻|👩‍💻\n"
        with self.assertRaisesRegex(ValueError, "unsupported grapheme"):
            compare("👩‍💻\n", bar, bar)


if __name__ == "__main__":
    unittest.main()
