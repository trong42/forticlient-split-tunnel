import AppKit
import Carbon
import SwiftUI

@MainActor
final class GlobalHotKeyManager {
    static let shared = GlobalHotKeyManager()

    private var handlerRef: EventHandlerRef?
    private var splitRef: EventHotKeyRef?
    private var popoverRef: EventHotKeyRef?

    var onToggleSplit: (() -> Void)?
    var onTogglePopover: (() -> Void)?

    private init() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                let id = hotKeyID.id
                Task { @MainActor in
                    if id == 1 {
                        manager.onToggleSplit?()
                    } else if id == 2 {
                        manager.onTogglePopover?()
                    }
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &handlerRef
        )
    }

    func apply(toggleSplit: HotKeyBinding, togglePopover: HotKeyBinding) {
        if let splitRef {
            UnregisterEventHotKey(splitRef)
            self.splitRef = nil
        }
        if let popoverRef {
            UnregisterEventHotKey(popoverRef)
            self.popoverRef = nil
        }

        let signature: OSType = 0x4653544B // 'FSTK'
        if toggleSplit.enabled {
            let hkID = EventHotKeyID(signature: signature, id: 1)
            RegisterEventHotKey(toggleSplit.keyCode, toggleSplit.modifiers, hkID, GetApplicationEventTarget(), 0, &splitRef)
        }
        if togglePopover.enabled {
            let hkID = EventHotKeyID(signature: signature, id: 2)
            RegisterEventHotKey(togglePopover.keyCode, togglePopover.modifiers, hkID, GetApplicationEventTarget(), 0, &popoverRef)
        }
    }

    static func displayString(for binding: HotKeyBinding) -> String {
        var s = ""
        if (binding.modifiers & UInt32(controlKey)) != 0 { s += "⌃" }
        if (binding.modifiers & UInt32(optionKey)) != 0 { s += "⌥" }
        if (binding.modifiers & UInt32(shiftKey)) != 0 { s += "⇧" }
        if (binding.modifiers & UInt32(cmdKey)) != 0 { s += "⌘" }
        s += keyName(for: binding.keyCode)
        return s
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mod: UInt32 = 0
        if flags.contains(.command) { mod |= UInt32(cmdKey) }
        if flags.contains(.option) { mod |= UInt32(optionKey) }
        if flags.contains(.control) { mod |= UInt32(controlKey) }
        if flags.contains(.shift) { mod |= UInt32(shiftKey) }
        return mod
    }

    static func keyName(for code: UInt32) -> String {
        let map: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
            18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
            27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
            37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N",
            46: "M", 47: ".", 49: "Space", 50: "`",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        return map[code] ?? "Key(\(code))"
    }
}

struct HotKeyRecorderButton: NSViewRepresentable {
    @Binding var binding: HotKeyBinding

    func makeCoordinator() -> Coordinator {
        Coordinator(binding: $binding)
    }

    func makeNSView(context: Context) -> RecorderView {
        let view = RecorderView()
        view.label = GlobalHotKeyManager.displayString(for: binding)
        view.onCapture = { code, mods in
            context.coordinator.update(keyCode: code, modifiers: mods)
        }
        return view
    }

    func updateNSView(_ view: RecorderView, context: Context) {
        context.coordinator.binding = $binding
        if !view.isRecording {
            view.label = GlobalHotKeyManager.displayString(for: binding)
            view.needsDisplay = true
        }
    }

    final class Coordinator {
        var binding: Binding<HotKeyBinding>
        init(binding: Binding<HotKeyBinding>) { self.binding = binding }
        func update(keyCode: UInt32, modifiers: UInt32) {
            var next = binding.wrappedValue
            next.keyCode = keyCode
            next.modifiers = modifiers
            binding.wrappedValue = next
        }
    }
}

final class RecorderView: NSView {
    var label = ""
    var isRecording = false
    var onCapture: (UInt32, UInt32) -> Void = { _, _ in }

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 112, height: 26) }

    override func mouseDown(with event: NSEvent) {
        isRecording = true
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        needsDisplay = true
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 53 { // Esc cancels
            isRecording = false
            window?.makeFirstResponder(nil)
            needsDisplay = true
            return
        }
        let mods = GlobalHotKeyManager.carbonModifiers(from: event.modifierFlags)
        // Require at least one of Command, Option, Control so plain typing isn't hijacked.
        let required = UInt32(cmdKey | optionKey | controlKey)
        guard (mods & required) != 0 else { return }
        isRecording = false
        onCapture(UInt32(event.keyCode), mods)
        window?.makeFirstResponder(nil)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let bg: NSColor = isRecording
            ? NSColor.controlAccentColor.withAlphaComponent(0.25)
            : NSColor.white.withAlphaComponent(0.1)
        let border: NSColor = isRecording ? NSColor.controlAccentColor : NSColor.white.withAlphaComponent(0.2)
        bg.setFill()
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        path.fill()
        border.setStroke()
        path.lineWidth = 1
        path.stroke()

        let text = isRecording ? "請按快捷鍵…" : label
        let attr = NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.labelColor,
            ]
        )
        let size = attr.size()
        attr.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}
