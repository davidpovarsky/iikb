import CJNI
import KeyboardCore

/// A chat's message line (docs/extensions.md): while one is open, the engine types into it as into any field, with
/// suggestions and autocorrect, and never into the app's field.
struct LineState: Encodable {
    var text: String
    var caret: Int
}

extension TypingEngine {
    mutating func enterField(_ document: some TextDocument) {
        leaveField()
        documentChanged(document)
    }
}

@_cdecl("Java_com_shahidy_iikb_keyboard_Native_lineOpen")
public func lineOpen(env: Env, _: jclass, handle: jlong, text: jbyteArray?) {
    with(env, handle) { $0.line = LineDocument(env.string(text) ?? "") }
}

@_cdecl("Java_com_shahidy_iikb_keyboard_Native_lineClose")
public func lineClose(env: Env, _: jclass, handle: jlong) {
    with(env, handle) { $0.line = nil }
}

/// The line's text and caret, as JSON, or nothing when no chat is open.
@_cdecl("Java_com_shahidy_iikb_keyboard_Native_lineState")
public func lineState(env: Env, _: jclass, handle: jlong) -> jbyteArray? {
    guard let line = keyboard(handle).line else { return nil }
    return env.array(Json.encode(LineState(text: line.text, caret: line.caret)))
}

/// All of the line, left empty, for the box's send, once the word being typed is finished as a space would finish it;
/// nothing when no chat is open.
@_cdecl("Java_com_shahidy_iikb_keyboard_Native_lineTake")
public func lineTake(env: Env, _: jclass, handle: jlong) -> jbyteArray? {
    let keyboard = keyboard(handle)
    guard let line = keyboard.line else { return nil }
    keyboard.engine.finishWord(in: line)
    let text = line.take()
    keyboard.engine.documentChanged(line)
    return env.array(text)
}
