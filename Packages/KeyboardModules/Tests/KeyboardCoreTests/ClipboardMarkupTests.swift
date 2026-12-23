import Testing

@testable import KeyboardCore

/// Ordinary words copied with an app's fonts, colors and wrappers paste with a tap; formatting worth keeping doesn't.
struct ClipboardMarkupTests {
    private func html(_ text: String) -> Bool? { ClipboardMarkup.isPlain(html: Array(text.utf8)) }
    private func rtf(_ text: String) -> Bool? { ClipboardMarkup.isPlain(rtf: Array(text.utf8)) }

    @Test(arguments: [
        "שלום English",
        "<p>שלום</p>",
        "<html><head><meta charset=\"utf-8\"><title>x</title></head><body><p dir=\"rtl\">שלום English</p></body></html>",
        // Safari and every other browser on iOS: the page's computed style on a span.
        """
        <meta charset="UTF-8"><span style="caret-color: rgb(34, 34, 34); color: rgb(34, 34, 34); \
        font-family: &quot;Helvetica Neue&quot;, Arial; font-size: 16px; font-style: normal; font-variant-caps: normal; \
        font-weight: 400; letter-spacing: normal; text-align: start; text-decoration: none; white-space: normal; \
        background-color: rgb(255, 255, 255); display: inline !important; float: none;">טקסט רגיל</span>
        """,
        // Google Docs wraps everything in a bold tag that isn't bold.
        """
        <meta charset='utf-8'><b style="font-weight:normal;" id="docs-internal-guid-1"><p dir="rtl" \
        style="line-height:1.38;text-align:right;"><span style="font-size:11pt;font-family:Arial,sans-serif;\
        color:#000000;font-weight:400;font-style:normal;text-decoration:none;vertical-align:baseline;">שלום</span></p></b>
        """,
        // Word: styles it defines but doesn't use, and names that only sound bold.
        """
        <html xmlns:o="urn:schemas-microsoft-com:office:office"><head><style><!-- @font-face {font-family:"Arial Bold";}
        /* Style Definitions */ p.MsoNormal, li.MsoNormal {margin:0cm; font-size:12.0pt;} h1 {font-weight:bold;}
        a:link, span.MsoHyperlink {color:#0563C1; text-decoration:underline;} @page WordSection1 {size:612.0pt;} -->
        </style></head><body lang=EN-US><!--StartFragment--><p class=MsoNormal dir=RTL><span lang=HE \
        style='font:12.0pt "Arial Bold"'>שלום<o:p></o:p></span></p><!--EndFragment--></body></html>
        """,
        // Cocoa's own writer.
        """
        <!DOCTYPE html><html><head><style type="text/css">p.p1 {margin: 0.0px; font: 17.0px '.AppleSystemUIFont'}
        span.s1 {font-family: 'UICTFontTextStyleBody'; font-weight: normal; font-style: normal; font-size: 17.00px}
        </style></head><body><p class="p1"><span class="s1">ordinary</span></p></body></html>
        """,
        "<p>see <a href=\"https://example.com/a?b=1&amp;c=2\">https://example.com/a?b=1&amp;c=2</a></p>",
        "<a href='https://www.example.com/'><u>example.com</u></a>",
        "<a href='https://example.com/%D7%A9%D7%9C%D7%95%D7%9D'>https://example.com/שלום</a>",
        "<a href='mailto:a@example.com'>a@example.com</a> <a href='tel:+15550100'>+1 (555) 01-00</a>",
        "<a href='x-apple-data-detectors://0' style='text-decoration:underline'>tomorrow at 5</a>",
        "<p>text<b></b><strong> </strong><i>&nbsp;</i> more <span style='display:none'><b>x</b></span></p>",
        // A few words from inside a list or a page laid out with a table.
        "<li style='font-weight:400'>one thing</li>",
        "<table><tbody><tr><td></td><td>cell</td></tr></tbody></table>",
        "<blockquote type=\"cite\"><div>words of a message</div></blockquote>",
        "1 < 2 & 3 > 2",
    ])
    func noiseIsPlain(_ text: String) { #expect(html(text) == true) }

    @Test(arguments: [
        "<b>שלום</b>", "<p>one <strong>two</strong></p>", "<em>a</em>", "<u>a</u>", "<s>a</s>", "x<sup>2</sup>",
        "<h2>כותרת</h2>", "<ul><li>one</li><li>two</li></ul>", "<p>before</p><ul><li>one</li></ul>",
        "<table><tr><td>a</td><td>b</td></tr></table>", "text <img src='a.png'>", "<pre>let a</pre>",
        "<blockquote>said</blockquote>",
        "<a href='https://example.com/a'>this page</a>", "<a href='https://example.com/a'>https://example.com/b</a>",
        "<a href='https://example.com/'><b>https://example.com</b></a>",
        "<span style=\"font-weight: 700\">a</span>", "<span style='font: italic bold 12px/30px Georgia'>a</span>",
        "<span style='text-decoration-line: underline'>a</span>", "<span style='vertical-align:super'>a</span>",
        "<b style='font-weight:normal'><span style='font-weight:700'>שלום</span></b>",
        "<u><span style='text-decoration:none'>still underlined</span></u>",
        "<style>.t{color:red} span.s2, p.x {font-weight: bold}</style><p>a <span class='q s2'>b</span></p>",
        "<p class=MsoListParagraph style='mso-list:l0 level1 lfo1'><![if !supportLists]>"
            + "<span style='mso-list:Ignore'>1.</span><![endif]>one</p>",
    ])
    func formattingIsKept(_ text: String) { #expect(html(text) == false) }

    @Test(arguments: [
        #"{\rtf1\ansi\ansicpg1252\cocoartf2822{\fonttbl\f0\fnil\fcharset0 Arial-BoldMT;}{\colortbl;\red0\green0\blue0;}"#
            + #"{\*\expandedcolortbl;;}\pard\qr\f0\b0\i0\fs34 \cf0 \uc0\u1513 \u1500 \u1493 \u1501  English}"#,
        #"{\rtf1\ansi{\stylesheet{\s1\b\ul heading 1;}{\*\cs10\b Strong;}}{\info{\title T}}\pard\plain"#
            + #"\rtlch\fcs1 \ab0\af0 \ltrch\fcs0 \lang1037 \'f9\'ec\par}"#,
        #"{\rtf1 {\b }text{\b\~}\ulnone\strike0\up0 \nosupersub more}"#,
        #"{\rtf1 {\field{\*\fldinst{HYPERLINK "https://example.com/a"}}{\fldrslt \cf2\ul https://example.com/a}} now}"#,
        #"{\rtf1 {\*\listtable{\list\b x}}\pard {\listtext\'95\tab}\ls1\ilvl0 one thing}"#,
        #"{\rtf1 \trowd\intbl cell\cell\row}"#,
    ])
    func rtfNoiseIsPlain(_ text: String) { #expect(rtf(text) == true) }

    @Test(arguments: [
        #"{\rtf1\b @SentinelX}"#, #"{\rtf1 one {\i two}}"#, #"{\rtf1 \ul a}"#, #"{\rtf1 \strike a}"#,
        #"{\rtf1 x\super 2}"#, #"{\rtf1 \rtlch\ab\af1 \u1513 ?}"#, #"{\rtf1 a {\*\shppict{\pict 00}}}"#,
        #"{\rtf1 a {{\NeXTGraphic a.png \width20}}}"#,
        #"{\rtf1 \pard\ls1 one\par two\par}"#, #"{\rtf1 \trowd\intbl a\cell b\cell\row}"#,
        #"{\rtf1 {\field{\*\fldinst{HYPERLINK "https://example.com/a"}}{\fldrslt this page}}}"#,
    ])
    func rtfFormattingIsKept(_ text: String) { #expect(rtf(text) == false) }

    @Test func whatCantBeReadIsNeverCalledPlain() {
        #expect(html("") == nil)
        #expect(html("<p><br></p>") == nil)
        #expect(ClipboardMarkup.isPlain(html: [0x3C, 0, 0x70, 0]) == nil)
        #expect(rtf("שלום") == nil)
        #expect(html(String(repeating: "a", count: ClipboardMarkup.maximumBytes + 1)) == nil)
        #expect(html(String(repeating: "<div>", count: 600) + "a") == nil)
        #expect(rtf(#"{\rtf1 "# + String(repeating: "{", count: 600) + "a") == nil)
    }

    @Test func brokenMarkupEndsTheReading() {
        for text in ["<", "<p", "<p style='", "</", "<!--", "<a href=", "<style>p{", "&", "&#x110000;", "<b"] {
            _ = html(text)
            _ = html("a" + text)
        }
        for text in [#"{\rtf"#, #"{\rtf1 \"#, #"{\rtf1 \'"#, #"{\rtf1 \*"#, #"{\rtf1 \bin99 "#, #"{\rtf1 }}}"#] {
            _ = rtf(text)
        }
    }
}
