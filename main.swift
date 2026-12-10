// CatLock : bloque le clavier et le pad intégrés. Les deux ⌘ maintenues 1 s verrouillent / déverrouillent.
import Cocoa
import ServiceManagement
import os

let holdDelay = 1.0
let log = Logger(subsystem: "fr.tozibla.catlock", category: "events")

final class HUD {
    private let panel: NSPanel
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let bar = NSView()
    private let track = NSView()
    private var hideWork: DispatchWorkItem?
    private var progressTimer: Timer?
    private let width: CGFloat = 300, height: CGFloat = 128

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let box = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        box.material = .hudWindow
        box.state = .active
        box.appearance = NSAppearance(named: .darkAqua)
        box.wantsLayer = true
        box.layer?.cornerRadius = 18
        box.layer?.masksToBounds = true

        icon.frame = NSRect(x: 0, y: 60, width: width, height: 48)
        icon.contentTintColor = .white
        label.frame = NSRect(x: 12, y: 28, width: width - 24, height: 20)
        label.alignment = .center
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        for (v, color) in [(track, NSColor.white.withAlphaComponent(0.18)), (bar, NSColor.controlAccentColor)] {
            v.frame = NSRect(x: 40, y: 14, width: width - 80, height: 4)
            v.wantsLayer = true
            v.layer?.backgroundColor = color.cgColor
            v.layer?.cornerRadius = 2
        }
        [icon, label, track, bar].forEach { box.addSubview($0) }
        panel.contentView = box
    }

    private func present(_ symbol: String, _ text: String, progress: Bool) {
        hideWork?.cancel()
        progressTimer?.invalidate()
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)?
            .withSymbolConfiguration(.init(pointSize: 36, weight: .regular))
        label.stringValue = text
        track.isHidden = !progress
        bar.isHidden = !progress
        let screen = NSScreen.main?.frame ?? .zero
        panel.setFrameOrigin(NSPoint(x: screen.midX - width / 2, y: screen.midY - height / 2))
        panel.orderFrontRegardless()
    }

    func holding(locked: Bool) {
        present(locked ? "lock.fill" : "lock.open.fill",
                locked ? "Maintiens pour déverrouiller" : "Maintiens pour verrouiller", progress: true)
        // Largeur recalculée à chaque image : l'animation AppKit sautait à 100 % dans l'appli
        bar.frame.size.width = 0
        let start = Date()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let self else { return t.invalidate() }
            let done = min(Date().timeIntervalSince(start) / holdDelay, 1)
            self.bar.frame.size.width = (self.width - 80) * CGFloat(done)
            if done >= 1 { t.invalidate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
    }

    func flash(_ symbol: String, _ text: String, for seconds: Double = 1.6) {
        present(symbol, text, progress: false)
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func hide() {
        progressTimer?.invalidate()
        panel.orderOut(nil)
    }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var status: NSStatusItem!
    private lazy var hud = HUD()
    private var tap: CFMachPort?
    private var combo = Combo()
    private var timer: DispatchWorkItem?
    private(set) var locked = false
    private var frozenCursor = CGPoint.zero
    private var builtIn = BuiltIn()
    private var blockedKeys = Set<Int64>()     // pour bloquer aussi leur répétition
    private var drag = Drag()
    private var seen = Set<String>()

    func applicationDidFinishLaunching(_ n: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        updateIcon()

        // Filet de sécurité : verrouiller l'écran (Touch ID) ou mettre en veille déverrouille CatLock
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(forceUnlock), name: .init("com.apple.screenIsLocked"), object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(forceUnlock), name: NSWorkspace.willSleepNotification, object: nil)

        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)
        startTapWhenTrusted()
    }

    private func startTapWhenTrusted() {
        if AXIsProcessTrusted(), startTap() { updateIcon(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.startTapWhenTrusted() }
    }

    private func startTap() -> Bool {
        let callback: CGEventTapCallBack = { _, type, event, info in
            let app = Unmanaged<App>.fromOpaque(info!).takeUnretainedValue()
            return app.handle(type, event) ? Unmanaged.passUnretained(event) : nil
        }
        guard let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: ~CGEventMask(0), callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    /// Renvoie faux pour avaler l'événement.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return true
        }
        if type == .flagsChanged { apply(combo.flags(event.flags.rawValue)) }
        if type == .keyDown { apply(combo.otherKey()) }
        guard locked else { return true }

        let sender = builtIn.sender(of: event)
        var block = builtIn.services[sender] != nil
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: drag.button(down: true, builtIn: block)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: drag.button(down: false, builtIn: block)
        case .mouseMoved: if block { drag.padMoved() }
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: block = block || drag.blocks(sender: sender)
        default: break
        }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        // Journal : une ligne par couple type / origine, jamais le contenu des touches
        if seen.insert("\(type.rawValue)/\(sender)").inserted {
            log.notice("type \(type.rawValue, privacy: .public) origine \(String(sender, radix: 16), privacy: .public) bloqué \(block, privacy: .public)")
        }

        switch type {
        case .flagsChanged:
            // Les ⌘ passent toujours, sinon macOS les croit restées enfoncées
            if key == 54 || key == 55 { return true }
        case .keyDown:
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                block = block || blockedKeys.contains(key)
            } else if block {
                blockedKeys.insert(key)
                remind()
            }
        case .keyUp:
            blockedKeys.remove(key)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            if block { remind() }
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            // La souris externe déplace le point où le curseur est retenu
            if block { CGWarpMouseCursorPosition(frozenCursor) } else { frozenCursor = event.location }
        default:
            break
        }
        return !block
    }

    private func remind() {
        guard timer == nil else { return }
        DispatchQueue.main.async { self.hud.flash("lock.fill", "Verrouillé : maintiens ⌘ ⌘ 1 s") }
    }

    private func apply(_ action: Combo.Action) {
        switch action {
        case .start:
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.combo.fire() else { return }
                self.timer = nil
                self.setLocked(!self.locked)
            }
            timer = work
            hud.holding(locked: locked)
            DispatchQueue.main.asyncAfter(deadline: .now() + holdDelay, execute: work)
        case .cancel:
            timer?.cancel()
            timer = nil
            hud.hide()
        case .none:
            break
        }
    }

    private func setLocked(_ value: Bool) {
        guard tap != nil else { return }
        if value {
            builtIn.refresh()
            guard builtIn.usable else {
                hud.flash("exclamationmark.triangle", "Clavier et pad du Mac introuvables", for: 3)
                return
            }
            frozenCursor = CGEvent(source: nil)?.location ?? .zero
            blockedKeys = []
            drag = Drag()
            seen = []
        }
        locked = value
        updateIcon()
        hud.flash(locked ? "lock.fill" : "lock.open.fill",
                  locked ? "Clavier et pad du Mac verrouillés" : "Déverrouillé")
    }

    @objc private func forceUnlock() {
        guard locked else { return }
        setLocked(false)
        hud.hide()
    }

    private func updateIcon() {
        let name = locked ? "lock.fill" : "cat"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "CatLock")
        image?.isTemplate = true
        status.button?.image = image
        status.button?.appearsDisabled = tap == nil
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if tap == nil {
            menu.addItem(item("Autoriser dans Accessibilité…", #selector(openAccessibility)))
        } else if locked {
            menu.addItem(item("Déverrouiller (⌘ ⌘ 1 s)", #selector(forceUnlock)))
        } else {
            menu.addItem(item("Verrouiller (⌘ ⌘ 1 s)", #selector(lockNow)))
        }
        let login = item("Ouvrir au démarrage", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item("Quitter", #selector(quit)))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    @objc private func lockNow() {
        // Laisse le menu se fermer avant de bloquer
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.setLocked(true) }
    }
    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSLog("CatLock, démarrage auto : \(error)") }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

// Diagnostic sans autorisation : CatLock --check
if CommandLine.arguments.contains("--check") {
    var b = BuiltIn()
    b.refresh()
    for (id, name) in b.services { print("intégré : \(String(id, radix: 16)) \(name)") }
    let fake = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
    print("utilisable : \(b.usable), événement logiciel bloqué : \(b.services[b.sender(of: fake)] != nil)")
    exit(b.usable ? 0 : 1)
}

let app = NSApplication.shared
// Aperçu du panneau « Maintiens… » sans rien verrouiller : CatLock --demo-hud
if CommandLine.arguments.contains("--demo-hud") {
    app.setActivationPolicy(.accessory)
    let hud = HUD()
    DispatchQueue.main.async { hud.holding(locked: false) }
    DispatchQueue.main.asyncAfter(deadline: .now() + holdDelay + 0.5) { exit(0) }
    app.run()
}
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
