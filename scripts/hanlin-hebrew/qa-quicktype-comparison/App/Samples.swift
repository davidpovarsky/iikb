import Foundation

struct Sample {
    let id: String
    let kind: String
    let context: String
    let typed: String
    let expected: String
}
let samples: [Sample] = [
    Sample(id: "prefix-want", kind: "prefix", context: "אני ", typed: "רו", expected: "רוצה"),
    Sample(id: "prefix-hope", kind: "prefix", context: "אני מאוד ", typed: "מק", expected: "מקווה"),
    Sample(id: "prefix-check", kind: "prefix", context: "האם אפשר ", typed: "לב", expected: "לבדוק"),
    Sample(id: "prefix-thanks", kind: "prefix", context: "תודה ", typed: "ר", expected: "רבה"),
    Sample(id: "prefix-week", kind: "prefix", context: "שבוע ", typed: "ט", expected: "טוב"),
    Sample(id: "prefix-way", kind: "prefix", context: "אני כבר ", typed: "בדר", expected: "בדרך"),
    Sample(id: "next-thanks", kind: "next", context: "תודה", typed: " ", expected: "רבה"),
    Sample(id: "next-morning", kind: "next", context: "בוקר", typed: " ", expected: "טוב"),
    Sample(id: "next-want", kind: "next", context: "אני רוצה", typed: " ", expected: "לדעת"),
    Sample(id: "next-torah", kind: "next", context: "אמר רב", typed: " ", expected: "הונא"),
    Sample(id: "typo-final", kind: "typo", context: "אני ", typed: "צריכ", expected: "צריך"),
    Sample(id: "typo-repeat", kind: "typo", context: "אני כותב עם ", typed: "מקלדתת", expected: "מקלדת"),
    Sample(id: "typo-omit", kind: "typo", context: "זו ", typed: "אפלקציה", expected: "אפליקציה"),
    Sample(id: "typo-repeat2", kind: "typo", context: "אני ", typed: "רוצהה", expected: "רוצה"),
    Sample(id: "typo-context", kind: "typo", context: "אפשר ", typed: "לבדק", expected: "לבדוק"),
    Sample(id: "typo-final2", kind: "typo", context: "שלום מה ", typed: "שלומכ", expected: "שלומך"),
    Sample(
        id: "sentence", kind: "sentence", context: "", typed: "אני רוצה לדעת מה קורה", expected: "אני רוצה לדעת מה קורה"
    ),
    Sample(id: "prefix-message", kind: "prefix", context: "שלחתי לך ", typed: "הו", expected: "הודעה"),
    Sample(id: "prefix-tomorrow", kind: "prefix", context: "נתראה ", typed: "מח", expected: "מחר"),
    Sample(id: "prefix-possible", kind: "prefix", context: "אני רוצה לדעת ", typed: "אי", expected: "איך"),
    Sample(id: "prefix-settings", kind: "prefix", context: "פתח את ", typed: "הגד", expected: "ההגדרות"),
    Sample(id: "prefix-update", kind: "prefix", context: "תוכל ", typed: "לעד", expected: "לעדכן"),
    Sample(id: "prefix-problem", kind: "prefix", context: "יש לי ", typed: "בע", expected: "בעיה"),
    Sample(id: "prefix-family", kind: "prefix", context: "כל ", typed: "המשפ", expected: "המשפחה"),
    Sample(id: "next-good", kind: "next", context: "לילה", typed: " ", expected: "טוב"),
    Sample(id: "next-holiday", kind: "next", context: "חג", typed: " ", expected: "שמח"),
    Sample(id: "next-where", kind: "next", context: "אני לא", typed: " ", expected: "יודע"),
    Sample(id: "next-how", kind: "next", context: "מה", typed: " ", expected: "שלומך"),
    Sample(id: "next-contact", kind: "next", context: "תודה רבה", typed: " ", expected: "על"),
    Sample(id: "typo-missing", kind: "typo", context: "אני ", typed: "מחפשש", expected: "מחפש"),
    Sample(id: "typo-swap", kind: "typo", context: "אני ", typed: "רוצא", expected: "רוצה"),
    Sample(id: "typo-letter", kind: "typo", context: "יש לי ", typed: "בעייה", expected: "בעיה"),
    Sample(id: "typo-final3", kind: "typo", context: "בבקשה ", typed: "תעדכנ", expected: "תעדכן"),
    Sample(id: "typo-delete", kind: "typo", context: "אני לא ", typed: "מצליחח", expected: "מצליח"),
    Sample(id: "typo-missing2", kind: "typo", context: "איפה ", typed: "ההגדורת", expected: "ההגדרות"),
    Sample(
        id: "sentence2", kind: "sentence", context: "", typed: "תודה רבה על כל העזרה", expected: "תודה רבה על כל העזרה"),
    Sample(
        id: "sentence3", kind: "sentence", context: "", typed: "אני רוצה לבדוק את המקלדת",
        expected: "אני רוצה לבדוק את המקלדת"),
]
