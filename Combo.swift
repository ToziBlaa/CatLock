// Détection « les deux Commande seules, maintenues » (logique pure, testée par test.swift)

/// Le « glisser » arrive sans origine (0), même venu du pad intégré : on le reconnaît au clic en cours.
struct Drag {
    private var padDown = false                // clic du pad intégré enfoncé
    private var otherDown = false              // clic d'une souris externe ou de RustDesk

    mutating func button(down: Bool, builtIn: Bool) {
        if builtIn { padDown = down } else { otherDown = down }
    }

    /// Un simple mouvement du pad prouve qu'il n'est plus cliqué (au cas où un relâché se perd).
    mutating func padMoved() { padDown = false }

    func blocks(sender: UInt64) -> Bool { sender == 0 && padDown && !otherDown }
}

struct Combo {
    static let leftCmd: UInt64 = 0x08          // NX_DEVICELCMDKEYMASK
    static let rightCmd: UInt64 = 0x10         // NX_DEVICERCMDKEYMASK
    // Majuscule, Contrôle, Option, Fn : leur présence annule (chat couché sur le clavier)
    static let others: UInt64 = 0x20000 | 0x40000 | 0x80000 | 0x800000

    enum Action { case start, cancel, none }

    private var pending = false
    private var armed = true                   // faux tant que les deux ⌘ n'ont pas été relâchées
    private var cmdHeld = false

    mutating func flags(_ f: UInt64) -> Action {
        let l = f & Combo.leftCmd != 0, r = f & Combo.rightCmd != 0
        cmdHeld = l || r
        if !cmdHeld { armed = true }
        if l && r && f & Combo.others == 0 {
            if armed && !pending { pending = true; return .start }
            return .none
        }
        if pending { pending = false; return .cancel }
        return .none
    }

    mutating func otherKey() -> Action {
        // Taper du texte sans ⌘ ne désarme pas ; un raccourci ⌘+touche, si
        if cmdHeld { armed = false }
        if pending { pending = false; return .cancel }
        return .none
    }

    /// Le délai est écoulé : vrai s'il faut basculer.
    mutating func fire() -> Bool {
        guard pending else { return false }
        pending = false
        armed = false
        return true
    }
}
