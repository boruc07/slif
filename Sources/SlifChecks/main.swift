// Tests. A plain program so it runs with any version of Apple's tools:  swift run SlifChecks
import Foundation
import SlifCore

var failures = 0, total = 0
func check(_ ok: Bool, _ name: String) {
    total += 1
    if !ok { failures += 1; print("FAIL:", name) }
}

let slack = "<meta charset='utf-8'>hey <span data-stringify-type=\"mention\" data-member-id=\"U1\">@alex</span>, the <b>nightly</b> job <a href=\"https://x.io/?a=1&amp;b=2\">logs here</a> run <code>make run &lt;x&gt;</code><br>it block us"
let rich = RichText(html: slack)!
check(rich.marked == "hey <x1/>, the <t2>nightly</t2> job <t3>logs here</t3> run <x4/>\nit block us", "markers: \(rich.marked)")

let same = rich.rebuild(rich.marked)!
check(same.html == slack, "unchanged text rebuilds identical HTML: \(same.html)")
check(same.plain == "hey @alex, the nightly job logs here run make run <x>\nit block us", "plain: \(same.plain)")

let fixed = rich.rebuild("hey <x1/>, the <t2>Nightly</t2> job <t3>logs here</t3> run <x4/>\nit blocks us & them")!
check(fixed.html.contains("<b>Nightly</b>") && fixed.html.contains("href=\"https://x.io/?a=1&amp;b=2\""), "formatting kept")
check(fixed.html.contains("data-member-id=\"U1\">@alex</span>"), "mention kept")
check(fixed.html.hasSuffix("it blocks us &amp; them"), "new text is escaped")

check(rich.rebuild("hey, the <t2>Nightly</t2> job <t3>logs</t3> run <x4/>") == nil, "lost mention is refused")
check(rich.rebuild("hey <x1/> <x1/> <t2>a</t2> <t3>b</t3> <x4/>") == nil, "duplicated mention is refused")
check(rich.rebuild("hey <x1/> <t2>a <t3></t2> b</t3> <x4/>") == nil, "crossed markers are refused")
check(rich.rebuild("hey <x1/> <t2>a</t2> <t3>b</t3> <x4/> <x9/>") == nil, "invented marker is refused")

let list = RichText(html: "<ul><li>first thing</li><li>secnd thing</li></ul>")!
let listOut = list.rebuild(list.marked.replacingOccurrences(of: "secnd", with: "second"))!
check(listOut.html == "<ul><li>first thing</li><li>second thing</li></ul>", "list kept: \(listOut.html)")
check(listOut.plain == "- first thing\n- second thing", "list plain: \(listOut.plain)")
check(list.marked == "- first thing\n- secnd thing", "list items read as a list: \(list.marked.debugDescription)")
check(list.rebuild("- a\n\n- b")?.html == "<ul><li>a</li><li>b</li></ul>", "blank lines between items add no gaps")

// The shape of an email: styled pieces, a list, a blank line and a signature.
let style = #"<span style="color: rgb(34, 34, 34);">"#
let mail = "<meta charset='utf-8'>\(style)Hello, about </span>\(style)screws</span>\(style) M5. Also these nuts:</span><div><ul><li>Din 21</li><li>din 38</li></ul><div><br></div></div><div><span>Sam</span></div><div><div><span>engineer</span><span> manager</span></div></div>"
let email = RichText(html: mail)!
check(email.marked == "<t1>Hello, about screws M5. Also these nuts:</t1>\n- Din 21\n- din 38\n<t2>Sam</t2>\n<t3>engineer manager</t3>", "email reads as clean lines: \(email.marked.debugDescription)")
let back = email.rebuild(email.marked)!
func strip(_ html: String) -> String { html.replacingOccurrences(of: #"</span><span[^>]*>"#, with: "", options: .regularExpression) }
check(strip(back.html) == strip(mail), "email formatting survives: \(back.html)")
check(back.plain == "Hello, about screws M5. Also these nuts:\n- Din 21\n- din 38\nSam\nengineer manager", "email plain: \(back.plain.debugDescription)")
let grown = email.rebuild(email.marked.replacingOccurrences(of: "nuts:</t1>", with: "nuts:</t1>\nSome more words."))!
check(grown.html.contains("Some more words.") && grown.plain.contains("\nSome more words.\n"), "a line can be added: \(grown.plain.debugDescription)")
let whole = RichText(html: "<div><b>all bold</b></div>")!
check(whole.hasMarkers && whole.rebuild(whole.marked)!.html == "<div><b>all bold</b></div>", "a fully bold line stays bold")
check(RichText(html: "<b>broken") == nil, "unbalanced HTML is rejected")
check(RichText(html: "just text")!.hasMarkers == false, "plain text has no markers")

check(Prompts.standard.system(for: .fix, protected: false).contains("Nothing to change"), "fix prompt")
check(Prompts.standard.system(for: .flow, protected: true).contains("Formatting markers"), "marker rules")
check(stripKeyword("bf this is it").keyword && stripKeyword("this is it bf").text == "this is it", "bf keyword")
check(!stripKeyword("bfg is a gun").keyword, "bf only as a whole word")
check(countEdits("i think its ok", "I think it's ok") == 2, "edit count")
check(countEdits("", "") == 0, "edit count empty")

let request = try! Claude(apiKey: "test-key").request(system: "s", message: "m")
let sent = try! JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
check(sent["model"] as? String == "claude-haiku-5-5", "model")
check((try? Claude(apiKey: "").request(system: "s", message: "m")) == nil, "no key")
func body(_ model: String, _ effort: Claude.Effort) -> (json: [String: Any], beta: String?) {
    let request = try! Claude(apiKey: "k", model: model, effort: effort).request(system: "s", message: "m")
    let json = try! JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
    return (json, request.value(forHTTPHeaderField: "anthropic-beta"))
}
func effortSent(_ json: [String: Any]) -> String? { (json["output_config"] as? [String: String])?["effort"] }
let quick = body("claude-haiku-5-5", .low)
check(quick.json["thinking"] != nil && effortSent(quick.json) == "low" && quick.beta == nil, "Haiku low: no thinking")
let harder = body("claude-haiku-5-5", .high)
check(harder.json["thinking"] == nil && effortSent(harder.json) == "high", "Haiku high: may think")
for model in ["claude-sonnet-5-6", "claude-opus-5-6"] {
    let sent = body(model, .medium)
    check(sent.json["thinking"] == nil && effortSent(sent.json) == "medium", "\(model): thinking can't be turned off")
    check(sent.json["fallbacks"] as? String == "default" && sent.beta != nil, "\(model): fallback on refusal")
}
let other = body("my-model", .high)
check(other.json["output_config"] == nil && other.json["thinking"] == nil && other.json["fallbacks"] == nil, "unknown model gets no extras")
func reply(_ json: String, _ status: Int = 200) -> Result<String, Error> {
    Result { try Claude.parse(status: status, data: Data(json.utf8)) }
}
check((try? reply(#"{"stop_reason":"end_turn","content":[{"type":"text","text":" ok \n"}]}"#).get()) == "ok", "parse")
check((try? reply(#"{"stop_reason":"max_tokens","content":[{"type":"text","text":"half"}]}"#).get()) == nil, "truncated refused")
check((try? reply(#"{"stop_reason":"refusal","content":[]}"#).get()) == nil, "refusal")
check((try? reply(#"{"error":{"message":"nope"}}"#, 401).get()) == nil, "401")

// Slack. The names and links here are made up.
/// Merges neighbouring pieces with the same style, so two messages can be compared.
func canonical(_ texty: String) -> [NSDictionary] {
    let ops = (try! JSONSerialization.jsonObject(with: Data(texty.utf8)) as! [String: Any])["ops"] as! [[String: Any]]
    var out: [[String: Any]] = []
    for op in ops {
        if let last = out.last, let a = last["insert"] as? String, let b = op["insert"] as? String,
           NSDictionary(dictionary: last["attributes"] as? [String: Any] ?? [:]).isEqual(to: op["attributes"] as? [String: Any] ?? [:]) {
            out[out.count - 1]["insert"] = a + b
        } else { out.append(op) }
    }
    return out.map { $0 as NSDictionary }
}

let texty = #"{"ops":[{"insert":"it "},{"attributes":{"bold":true},"insert":"looks"},{"insert":" good:"},{"attributes":{"list":"ordered"},"insert":"\n"},{"insert":"a "},{"attributes":{"italic":true},"insert":"italic"},{"insert":" word"},{"attributes":{"indent":1,"list":"bullet"},"insert":"\n"},{"insert":"some "},{"attributes":{"code":true},"insert":"inline code"},{"attributes":{"indent":1,"list":"bullet"},"insert":"\n"},{"attributes":{"slackmention":{"id":"U1","label":"@Jo Doe"}},"insert":"@Jo Doe"},{"insert":" "},{"insert":{"slackemoji":{"name":"tada"}}},{"insert":" \nrun this\nx = 1"},{"attributes":{"code-block":true},"insert":"\n"},{"attributes":{"link":"https://example.com/a?b=1"},"insert":"link"}]}"#
let note = SlackMessage(texty: texty)!
check(note.marked == "1. it <t1>looks</t1> good:\n  - a <t2>italic</t2> word\n  - some <x3/>\n<x4/> <x5/> \nrun this\n<x6/>\n<t7>link</t7>", "slack markers: \(note.marked.debugDescription)")
let untouched = note.rebuild(note.marked)!
check(canonical(untouched.texty) == canonical(texty), "slack round trip: \(untouched.texty)")
check(untouched.plain == "it looks good:\na italic word\nsome inline code\n@Jo Doe  \nrun this\nx = 1\nlink", "slack plain: \(untouched.plain.debugDescription)")
let improved = note.rebuild(note.marked.replacingOccurrences(of: "good:", with: "great:"))!
check(canonical(improved.texty) == canonical(texty.replacingOccurrences(of: " good:", with: " great:")), "slack edit keeps styles")
check(note.rebuild(note.marked.replacingOccurrences(of: "<x4/>", with: "Jo")) == nil, "slack lost mention is refused")
check(note.rebuild(note.marked.replacingOccurrences(of: "<t2>italic</t2>", with: "italic")) == nil, "slack lost italic is refused")

let packed = Slack.pack([("public.utf8-plain-text", "it’s 🎉"), ("slack/texty", texty)])
check(Slack.customData(packed)["public.utf8-plain-text"] == "it’s 🎉", "custom data packs and unpacks")
check(SlackMessage(customData: packed)?.marked == note.marked, "read from clipboard data")
check(SlackMessage(texty: #"{"ops":[{"insert":"just text\nmore"}]}"#)?.hasMarkers == false, "plain Slack message")
check(SlackMessage(texty: "not json") == nil, "unreadable Slack data")
check(Slack.customData(Data([1, 2, 3])).isEmpty, "garbage data is ignored")

// Prompt settings.
let plainPrompt = Prompts.standard.system(for: .fix, protected: false)
for word in ["em dash", "period at the end", "commas"] {
    check(!plainPrompt.contains(word), "default prompt has no personal habit: \(word)")
}
var mine = Prompts.standard
mine.habits = [.noEmDash, .noFinalPeriod]
let minePrompt = mine.system(for: .flow, protected: false)
check(minePrompt.contains("em dashes") && minePrompt.contains("period at the end") && !minePrompt.contains("Go easy on commas"), "only chosen habits")
let saved = try! JSONEncoder().encode(mine)
check(try! JSONDecoder().decode(Prompts.self, from: saved) == mine, "prompts survive saving")
let partial = try! JSONDecoder().decode(Prompts.self, from: Data(#"{"words":"x","habits":["fewCommas","gone"],"fix":"mine"}"#.utf8))
check(partial.mode("fix")?.instructions == "mine" && partial.mode("flow") == .flow && partial.habits == [.fewCommas], "old or partial settings load")

// Your own types.
var types = Prompts.standard
check(types.menuModes.map(\.id) == ["fix", "flow", "concise"], "quick menu starts with the built-ins")
let added = types.add(id: "a")
check(added.name == "New type" && !added.inMenu && !added.isBuiltIn && added.tint == .teal, "new type")
check(types.add(id: "b").name == "New type 2", "names don't repeat")
types.setInMenu("a", true)
check(types.menuModes.count == 3 && types.mode("a")?.inMenu == false && types.menuProblem("a") != nil, "no fourth place in the menu")
types.setInMenu("concise", false)
types.setInMenu("a", true)
check(types.menuModes.map(\.id) == ["fix", "flow", "a"], "swap one for your own")
types.remove("fix")
check(types.mode("fix") != nil, "built-ins can't be deleted")
types.remove("b")
check(types.mode("b") == nil, "your own can")
var lonely = Prompts.standard
lonely.setInMenu("fix", false); lonely.setInMenu("flow", false); lonely.setInMenu("concise", false)
check(lonely.menuModes.map(\.id) == ["concise"], "the menu keeps at least one")
var changed = types.mode("fix")!
(changed.name, changed.instructions, changed.tint, changed.shortcut) = ("Tidy", "tidy it", .rose, nil)
types.update(changed)
types.reset("fix")
check(types.mode("fix")?.name == "Fix" && types.mode("fix")?.tint == .plum && types.mode("fix")?.shortcut == nil, "reset keeps your shortcut choice")
check(try! JSONDecoder().decode(Prompts.self, from: JSONEncoder().encode(types)) == types, "types survive saving")
var crowded = types
for i in crowded.modes.indices { crowded.modes[i].inMenu = true }
check(try! JSONDecoder().decode(Prompts.self, from: JSONEncoder().encode(crowded)).menuModes.count == 3
      && JSONDecoder().decode(Prompts.self, from: JSONEncoder().encode(crowded)).modes.filter(\.inMenu).count == 3, "never more than three")

var translate = types.mode("a")!
do { _ = try Job(text: "x", requested: translate, prompts: types); check(false, "empty type must fail") }
catch { check(error as? Job.Failure == .noInstructions, "a type without instructions is refused") }
translate.instructions = "Translate to English"
types.update(translate)
let own = try! Job(text: "cześć", requested: translate, prompts: types)
check(own.system.contains("Translate to English") && own.system.contains("follow these instructions"), "your instructions win over shared rules")
check(!Prompts.standard.system(for: .fix, protected: false).contains("follow these instructions"), "built-ins keep the rules")

// A whole edit, with the AI's answer faked.
func job(_ text: String, html: String? = nil, custom: Data? = nil, mode: Mode = .fix, instruction: String = "") -> Job? {
    try? Job(text: text, html: html, custom: custom, requested: mode, instruction: instruction, prompts: .standard)
}
let simple = job("i think its ok")!
check(simple.message == "i think its ok" && simple.mode == .fix, "plain job")
check((try? simple.finish("I think it's ok"))??.edited == Edited(plain: "I think it's ok"), "plain answer")
/// True when the answer means "leave the message alone" (and it didn't fail).
func leftAlone(_ job: Job, _ answer: String) -> Bool {
    do { if case .none = try job.finish(answer) { return true }; return false } catch { return false }
}
check(leftAlone(simple, "Nothing to change"), "nothing to change")
check(leftAlone(simple, "Nothing to change."), "nothing to change, with a period")
check(leftAlone(simple, "i think its ok"), "same text is left alone")
let keyword = job("this is it bf")!
check(keyword.mode == .flow && keyword.message == "this is it", "keyword picks the mode")
check((try? keyword.finish("Nothing to change"))??.edited.plain == "this is it", "keyword is removed even with nothing to fix")
let longer = job("x", mode: .flow, instruction: "  make it longer ")!.system
check(longer.contains("for this message only:\nmake it longer\n") && longer.contains("takes priority over the mode and every rule above"), "extra instruction outranks the rules")
check(longer.range(of: "takes priority")!.lowerBound > longer.range(of: "Match the message length")!.lowerBound, "and comes after them")
check(!job("x", instruction: "   ")!.system.contains("Extra instruction"), "blank instruction is ignored")

let bold = job("so goood", html: "so <b>goood</b>")!
check(bold.message == "so <t1>goood</t1>" && bold.system.contains("Formatting markers"), "formatted job")
check((try? bold.finish("so <t1>good</t1>"))??.edited == Edited(plain: "so good", html: "so <b>good</b>"), "formatted answer")
do { _ = try bold.finish("so good"); check(false, "lost bold must fail") }
catch { check(error as? Job.Failure == .lostFormatting, "lost bold is reported") }
check(job("x", html: "<b>broken") == nil, "unreadable formatting is refused")
check(job("x", html: "<span>x")?.message == "x", "harmless broken HTML falls back to text")
check(job("x", custom: Slack.pack([("slack/texty", "not json")])) == nil, "unreadable Slack message is refused")
let fromSlack = job("it looks good", custom: packed)!
check(fromSlack.message == note.marked, "Slack job uses Slack's formatting")
let slackOut = try! fromSlack.finish(note.marked.replacingOccurrences(of: "good:", with: "great:"))!
check(slackOut.edited.custom != nil && slackOut.edited.html == nil && slackOut.edited.plain.contains("great:"), "Slack answer goes back as Slack data")

// Awkward text.
check(job("use <t1> tags", html: "use &lt;t1&gt; <b>tags</b>") == nil, "text that looks like a marker is left alone")
check(job("use <t1> tags")?.message == "use <t1> tags", "plain text with angle brackets is fine")
let entities = RichText(html: "<b>a</b> &#8217;&#x1F389;&amp;lt;&hellip; &unknown;")!
check(entities.rebuild(entities.marked)!.plain == "a ’🎉&lt;… &unknown;", "entities: \(entities.rebuild(entities.marked)!.plain)")
let long = String(repeating: "word ", count: 4000)
check(job(long)?.message == long, "very long text is sent whole")
check(job("zażółć gęślą 🎉")?.message == "zażółć gęślą 🎉", "Polish and emoji")
check((try? reply(#"{"stop_reason":"end_turn","content":[{"type":"text","text":"<message>\nhi\n</message>"}]}"#).get()) == "hi", "wrapper tags removed")
check((try? reply(#"{"stop_reason":"end_turn","content":[{"type":"text","text":"keep <message> here"}]}"#).get()) == "keep <message> here", "tags inside your text are kept")
check((try? reply(#"{"stop_reason":"end_turn","content":[]}"#).get()) == nil, "empty answer refused")
check((try? reply("not json", 529).get()) == nil, "overloaded server")

// A second try when the first answer can't be used.
func attempt(_ job: Job, _ answers: [String]) async -> (text: String, asks: [String], notes: [String]) {
    var left = answers, asks: [String] = [], notes: [String] = []
    do {
        let result = try await job.perform(ask: { asks.append($0); return left.removeFirst() }, notes: { notes.append($0) })
        return (result?.edited.plain ?? "(unchanged)", asks, notes)
    } catch { return ("(\(error.localizedDescription))", asks, notes) }
}
let good = await attempt(bold, ["so <t1>good</t1>"])
check(good.text == "so good" && good.asks.count == 1 && good.notes.isEmpty, "a good answer is asked for once")
let repaired = await attempt(bold, ["so very good", "so <t1>very good</t1>"])
check(repaired.text == "so very good" && repaired.asks.count == 2 && repaired.asks[1].contains("missing </t1> <t1>"), "broken formatting is retried with what was wrong")
check(!repaired.notes.joined().contains("very"), "notes carry none of your words")
let hopeless = await attempt(bold, ["so good", "so good"])
check(hopeless.text.contains("Couldn't keep the formatting"), "two broken answers still fail safely")
let fineAlready = await attempt(simple, ["Nothing to change"])
check(fineAlready.text == "(unchanged)" && fineAlready.asks.count == 1, "nothing to change is accepted without an instruction")
let asked = await attempt(job("short", instruction: "make it longer")!, ["short", "a longer one"])
check(asked.text == "a longer one" && asked.asks.count == 2, "an ignored instruction is retried")

let told = try! Claude(apiKey: "k").request(system: "s", message: "m", instruction: "make it longer")
let toldBody = try! JSONSerialization.jsonObject(with: told.httpBody!) as! [String: Any]
let toldText = (toldBody["messages"] as! [[String: String]])[0]["content"]!
check(toldText.hasPrefix("Instruction for this edit: make it longer") && toldText.hasSuffix("<message>\nm\n</message>"), "instruction sits next to the text")
check((toldBody["output_config"] as? [String: String])?["effort"] == "medium" && toldBody["thinking"] == nil, "an instruction gets more effort")

// Shortcuts.
let taken = [(name: "Fix", shortcut: Shortcut.fix)]
check(Mode.fix.shortcut?.display == "⌃⌥F" && Mode.concise.shortcut == nil && Shortcut.panel.display == "⌃⌥E", "default shortcuts")
check(Shortcut.flow.problem(others: taken) == nil, "a free shortcut is fine")
check(Shortcut(keyCode: 3, modifiers: Shortcut.shift, key: "F").problem(others: []) != nil, "shift alone is not enough")
check(Shortcut(keyCode: 8, modifiers: Shortcut.command, key: "C").problem(others: []) != nil, "copy can't be taken")
check(Shortcut.fix.problem(others: taken) == "Already used by Fix", "duplicates are refused")
check(Shortcut(keyCode: 8, modifiers: Shortcut.command | Shortcut.shift, key: "C").problem(others: []) == nil, "⌘⇧C is allowed")

// Formatting in and out. Each case is what an app copies, what the AI answers, and what must be pasted back.

/// The HTML without styling, so only the structure and words are compared.
func shape(_ html: String) -> String {
    html.replacingOccurrences(of: "<meta[^>]*>", with: "", options: .regularExpression)
        .replacingOccurrences(of: " (style|class|dir)=\"[^\"]*\"", with: "", options: .regularExpression)
        .replacingOccurrences(of: "</?span>", with: "", options: .regularExpression)
}
func inOut(_ name: String, _ html: String, sees: String, answers: String? = nil, pastes: String, line: UInt = #line) {
    guard let text = RichText(html: html) else { return check(false, "\(name): can't read it") }
    check(text.marked == sees, "\(name), what the AI sees: \(text.marked.debugDescription)")
    let out = text.rebuild(answers ?? text.marked).map { shape($0.html) }
    check(out == pastes, "\(name), what gets pasted: \(out ?? "refused")")
}

let css = #" style="color: rgb(34, 34, 34); font-size: small;""#
let gmail = "<meta charset='utf-8'><span\(css)>Questions:</span><div\(css)><ul><li>DIN 21</li><li>DIN 38</li></ul><div></div></div><div\(css)><a href=\"https://x.io\">Sam</a></div><div\(css)><ol><li>engineer</li><li>manager</li></ol></div>"
let gmailSees = "<t1>Questions:</t1>\n- DIN 21\n- DIN 38\n<t2>Sam</t2>\n1. engineer\n2. manager"
let gmailSame = "Questions:<div><ul><li>DIN 21</li><li>DIN 38</li></ul><div></div></div><div><a href=\"https://x.io\">Sam</a></div><div><ol><li>engineer</li><li>manager</li></ol></div>"
inOut("email left alone", gmail, sees: gmailSees, pastes: gmailSame)
inOut("numbered list to bulleted", gmail, sees: gmailSees,
      answers: "<t1>Questions:</t1>\n- DIN 21\n- DIN 38\n<t2>Sam</t2>\n- engineer\n- manager",
      pastes: gmailSame.replacingOccurrences(of: "<ol>", with: "<ul>").replacingOccurrences(of: "</ol>", with: "</ul>"))
inOut("bulleted list to numbered", gmail, sees: gmailSees,
      answers: "<t1>Questions:</t1>\n1. DIN 21\n2. DIN 38\n<t2>Sam</t2>\n1. engineer\n2. manager",
      pastes: gmailSame.replacingOccurrences(of: "<ul>", with: "<ol>").replacingOccurrences(of: "</ul>", with: "</ol>"))
inOut("gaps and another bullet sign", gmail, sees: gmailSees,
      answers: "<t1>Questions:</t1>\n\n• DIN 21\n\n• DIN 38\n\n<t2>Sam</t2>\n1) engineer\n2) manager", pastes: gmailSame)
inOut("an item added and one removed", gmail, sees: gmailSees,
      answers: "<t1>Questions:</t1>\n- DIN 21\n- DIN 38\n- ABC 01\n<t2>Sam</t2>\n1. engineer",
      pastes: gmailSame.replacingOccurrences(of: "DIN 38</li>", with: "DIN 38</li><li>ABC 01</li>").replacingOccurrences(of: "<li>manager</li>", with: ""))

inOut("nested list", "<ul><li>one<ul><li>inner</li></ul></li><li>two</li></ul>", sees: "- one\n  - inner\n- two",
      pastes: "<ul><li>one<ul><li>inner</li></ul></li><li>two</li></ul>")
inOut("paragraphs inside items", "<ol><li><p>one</p></li><li><p>two</p></li></ol>", sees: "1. one\n2. two", pastes: "<ol><li><p>one</p></li><li><p>two</p></li></ol>")
inOut("bold inside an item", "<ul><li>a <b>big</b> one</li></ul>", sees: "- a <t1>big</t1> one", pastes: "<ul><li>a <b>big</b> one</li></ul>")
inOut("asked for a list", "<p>Bring <b>milk</b> and eggs</p>", sees: "Bring <t1>milk</t1> and eggs",
      answers: "Bring:\n- <t1>milk</t1>\n- eggs", pastes: "<p>Bring:<ul><li><b>milk</b></li><li>eggs</li></ul></p>")
inOut("hyphens you typed stay hyphens", "<div>- not a <b>list</b></div><div>- at all</div>", sees: "<t1>- not a <t2>list</t2></t1>\n<t3>- at all</t3>",
      pastes: "<div>- not a <b>list</b></div><div>- at all</div>")
inOut("paragraphs", "<p>One</p><p>Two <i>three</i></p>", sees: "<t1>One</t1>\n<t2>Two <t3>three</t3></t2>", pastes: "<p>One</p><p>Two <i>three</i></p>")
inOut("blank line between paragraphs", "<div>One</div><div><br></div><div>Two</div>", sees: "<t1>One</t1>\n<t2>Two</t2>", pastes: "<div>One</div><div><br></div><div>Two</div>")
inOut("line breaks", "a<br>b<br><br>c <b>d</b>", sees: "a\nb\n\nc <t1>d</t1>", pastes: "a<br>b<br><br>c <b>d</b>")
inOut("links, code and a picture", "see <a href=\"https://x.io\">this</a>, run <code>ls -l</code> <img src=\"a.png\">", sees: "see <t1>this</t1>, run <x2/> <x3/>",
      pastes: "see <a href=\"https://x.io\">this</a>, run <code>ls -l</code> <img src=\"a.png\">")

// The same for Slack.
func slackInOut(_ name: String, _ ops: String, sees: String, answers: String? = nil, pastes: String) {
    guard let message = SlackMessage(texty: #"{"ops":[\#(ops)]}"#) else { return check(false, "\(name): can't read it") }
    check(message.marked == sees, "\(name), what the AI sees: \(message.marked.debugDescription)")
    let out = message.rebuild(answers ?? message.marked)?.texty
    check(out != nil && canonical(out!) == canonical(#"{"ops":[\#(pastes)]}"#), "\(name), what gets pasted: \(out ?? "refused")")
}
func item(_ text: String, _ kind: String) -> String { #"{"insert":"\#(text)"},{"insert":"\n","attributes":{"list":"\#(kind)"}}"# }
let intro = #"{"insert":"todo\n"},"#
slackInOut("Slack list left alone", intro + item("a", "ordered") + "," + item("b", "ordered"), sees: "todo\n1. a\n2. b",
           pastes: intro + item("a", "ordered") + "," + item("b", "ordered"))
slackInOut("Slack numbered to bulleted", intro + item("a", "ordered") + "," + item("b", "ordered"), sees: "todo\n1. a\n2. b",
           answers: "todo\n\n- a\n\n- b", pastes: intro + item("a", "bullet") + "," + item("b", "bullet"))
slackInOut("Slack keeps a gap you had", #"{"insert":"todo\n\n"},"# + item("a", "bullet"), sees: "todo\n\n- a",
           pastes: #"{"insert":"todo\n\n"},"# + item("a", "bullet"))
slackInOut("Slack list from a sentence", #"{"insert":"get milk and eggs"}"#, sees: "get milk and eggs",
           answers: "get:\n- milk\n- eggs", pastes: #"{"insert":"get:\n"},"# + item("milk", "bullet") + "," + item("eggs", "bullet"))

check(Prompts.standard.system(for: .flow, protected: false).contains("not a proofread"), "Better flow is told to rewrite")
check(!Prompts.standard.system(for: .fix, protected: false).contains("not a proofread"), "Fix stays restrained")

check(Prompts.standard.system(for: .fix, protected: false).contains("mistakes, not style"), "Fix is told what is never style")
check(!Prompts.standard.system(for: .concise, protected: false).contains("mistakes, not style"), "other types are left alone")
var habitual = Prompts.standard
habitual.habits = [.noFinalPeriod]
let toned = try! Job(text: "hi there", requested: .flow, instruction: "Professional", prompts: habitual).system
check(toned.contains("habits still apply") && toned.components(separatedBy: "Do not add a period").count == 3, "habits survive an instruction")
check(!(try! Job(text: "hi there", requested: .flow, instruction: "Professional", prompts: .standard).system.contains("habits still apply")), "no habits, no reminder")

let strict = try! Job(text: "helo there", requested: .fix, prompts: .standard)
do { _ = try strict.finish("I changed helo to hello, because it was misspelled. Here is the message:\n\nhello there"); check(false, "Fix refuses added notes") }
catch { check(error as? Job.Failure == .addedText, "Fix refuses added notes") }
check((try? strict.finish("Hello there"))??.edited.plain == "Hello there", "a normal fix still passes")

// Optional: round-trip a real sample captured with ClipDump.  SLIF_SAMPLE=probe/slack.txt
if let path = ProcessInfo.processInfo.environment["SLIF_SAMPLE"],
   let dump = try? String(decoding: Data(contentsOf: URL(fileURLWithPath: path)), as: UTF8.self),
   let start = dump.range(of: #"{"ops""#), let end = dump.range(of: "]}", range: start.lowerBound..<dump.endIndex) {
    let real = String(dump[start.lowerBound..<end.upperBound])
    let message = SlackMessage(texty: real)
    let back = message.flatMap { $0.rebuild($0.marked) }
    check(back != nil && canonical(back!.texty) == canonical(real), "real sample round trip")
    print("real sample:", message?.marked.components(separatedBy: "<").count ?? 0, "marker pieces")
}

print("\(total - failures)/\(total) checks passed")
exit(failures == 0 ? 0 : 1)
