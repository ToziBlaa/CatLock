// swiftc Combo.swift test.swift -o /tmp/t && /tmp/t
@main struct Tests {
    static func main() {
        let L = Combo.leftCmd, R = Combo.rightCmd, shift: UInt64 = 0x20000
        var c = Combo()
        precondition(c.flags(L) == .none)
        precondition(c.flags(L | R) == .start)
        precondition(c.fire(), "les deux tenues : bascule")
        precondition(c.flags(L | R) == .none, "pas de rebascule sans relâcher")
        precondition(c.flags(L) == .none)
        precondition(c.flags(L | R) == .none, "il faut relâcher les DEUX")
        precondition(c.flags(0) == .none)
        precondition(c.flags(L | R) == .start)
        precondition(c.flags(R) == .cancel, "relâché trop tôt")
        precondition(!c.fire())
        _ = c.flags(0)
        precondition(c.flags(L | R | shift) == .none, "autre modificateur : rien")
        _ = c.flags(0)
        _ = c.flags(L | R)
        precondition(c.otherKey() == .cancel, "une autre touche annule")
        precondition(!c.fire())
        precondition(c.flags(L | R) == .none)
        _ = c.flags(0)
        precondition(c.flags(L | R) == .start)
        // Après avoir tapé du texte (sans ⌘), le premier essai doit marcher
        var d = Combo()
        _ = d.otherKey()
        precondition(d.flags(L) == .none)
        precondition(d.flags(L | R) == .start, "premier essai après avoir tapé")
        print("OK")
    }
}
