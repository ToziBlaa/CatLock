// CatLock : bloque clavier et pad. Les deux ⌘ maintenues 3 s verrouillent / déverrouillent.
import Cocoa
import ServiceManagement

let holdDelay = 3.0

final class HUD {
    private let panel: NSPanel
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let bar = NSView()
    private let track = NSView()
    private var hideWork: DispatchWorkItem?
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
        bar.layer?.removeAllAnimations()
        bar.frame.size.width = 0
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = holdDelay
            ctx.timingFunction = CAMediaTimingFunction(name: .linear)
            bar.animator().frame.size.width = width - 80
        }
    }

    func flash(_ symbol: String, _ text: String, for seconds: Double = 1.6) {
        present(symbol, text, progress: false)
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func hide() { panel.orderOut(nil) }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var status: NSStatusItem!
    private lazy var hud = HUD()
    private var tap: CFMachPort?
    private var combo = Combo()
    private var timer: DispatchWorkItem?
    private(set) var locked = false
    private var frozenCursor = CGPoint.zero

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
        switch type {
        case .flagsChanged:
            apply(combo.flags(event.flags.rawValue))
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            // Les ⌘ passent toujours, sinon macOS les croit restées enfoncées
            return !locked || key == 54 || key == 55
        case .keyDown:
            apply(combo.otherKey())
            if locked && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { remind() }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            if locked { remind() }
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            if locked { CGWarpMouseCursorPosition(frozenCursor) }
        default:
            break
        }
        return !locked
    }

    private func remind() {
        guard timer == nil else { return }
        DispatchQueue.main.async { self.hud.flash("lock.fill", "Verrouillé : maintiens ⌘ ⌘ 3 s") }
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
        locked = value
        if locked { frozenCursor = CGEvent(source: nil)?.location ?? .zero }
        updateIcon()
        hud.flash(locked ? "lock.fill" : "lock.open.fill",
                  locked ? "Clavier et pad verrouillés" : "Déverrouillé")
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
        } else {
            menu.addItem(item("Verrouiller (⌘ ⌘ 3 s)", #selector(lockNow)))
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

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
