import Foundation

// Where the card about a hidden Touch ID prompt is needed.
func noticeTests() throws {
    let one = CGRect(x: 0, y: 0, width: 1500, height: 1000), two = CGRect(x: 1500, y: 0, width: 3840, height: 2160)
    let prompt = Notice.Window(owner: "coreautha", frame: CGRect(x: 620, y: 200, width: 260, height: 270), level: 1000)
    let game = Notice.Window(owner: "Game", frame: one, level: 2_000_000)
    func need(_ w: [Notice.Window], _ s: [CGRect] = [one]) -> [Int] { Notice.screens(s, windows: w) }
    check(need([prompt, game]) == [], "no card when the prompt is in front of a full-screen app")
    check(need([game, prompt]) == [0], "a card when a full-screen app is in front of the prompt")
    check(need([game]) == [0], "a card when the prompt isn't on this screen or Space at all")
    check(need([prompt, game], [one, two]) == [1], "a card only on the other screen when the prompt is in plain sight")
    check(need([game, prompt], [one, two]) == [0, 1], "a card on both when it's covered")
    check(need([.init(owner: "Menu", frame: CGRect(x: 0, y: 0, width: 1500, height: 30), level: 2000), prompt]) == [], "a menu bar elsewhere doesn't cover it")
    check(need([.init(owner: "Glass", frame: one, level: 2000, alpha: 0), prompt]) == [], "an invisible window doesn't cover it")
    // macOS lists its clear menu bar layer first, although it's lower than the prompt.
    check(need([.init(owner: "MenuBarAgent", frame: one, level: 26), prompt]) == [], "a lower window doesn't cover it, whatever the order")
    check(need([.init(owner: "keydeck", frame: one, level: 3_000_000, mine: true), prompt]) == [], "the card itself doesn't count as covering it")
}
