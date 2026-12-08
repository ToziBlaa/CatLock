// Origine d'un événement : vient-il du clavier ou du pad intégrés au Mac ?
// Tout le reste (périphérique externe, RustDesk, événement logiciel) répond « non » et passe.
import Cocoa
import IOKit.hidsystem

struct BuiltIn {
    // Fonctions non publiques de macOS : si elles disparaissent, rien n'est bloqué
    private typealias CopyHIDEvent = @convention(c) (CGEvent) -> Unmanaged<AnyObject>?
    private typealias GetSenderID = @convention(c) (AnyObject) -> UInt64
    private static let anywhere = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
    private let copyHIDEvent = dlsym(anywhere, "CGEventCopyIOHIDEvent").map { unsafeBitCast($0, to: CopyHIDEvent.self) }
    private let getSenderID = dlsym(anywhere, "IOHIDEventGetSenderID").map { unsafeBitCast($0, to: GetSenderID.self) }

    private(set) var services: [UInt64: String] = [:]

    var usable: Bool { copyHIDEvent != nil && getSenderID != nil && !services.isEmpty }

    /// À rappeler avant chaque verrouillage : les identifiants peuvent changer.
    mutating func refresh() {
        services = [:]
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        for s in IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? [] {
            func property(_ key: String) -> Any? { IOHIDServiceClientCopyProperty(s, key as CFString) }
            let name = property("Product") as? String ?? ""
            guard property("Built-In") as? Bool == true,
                  name.contains("Internal Keyboard") || name.contains("Trackpad"),
                  let id = IOHIDServiceClientGetRegistryID(s) as? NSNumber else { continue }
            services[id.uint64Value] = name
        }
    }

    /// 0 = aucune origine matérielle (événement logiciel).
    func sender(of event: CGEvent) -> UInt64 {
        guard let copyHIDEvent, let getSenderID, let hid = copyHIDEvent(event) else { return 0 }
        return getSenderID(hid.takeRetainedValue())
    }
}
