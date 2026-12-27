import CoreGraphics
import Foundation

/// Watches the keyboard for taps of right ⌘ or fn and, while the pill is open, captures Esc.
@MainActor
final class HotkeyMonitor {
    /// Receives the number of taps in a row; returns true when it acted on them, which starts the count again.
    var onTap: (Int) -> Bool = { _ in false }
    var onEscape: () -> Void = {}

    private enum KeyCode {
        static let rightCommand: Int64 = 54
        static let function: Int64 = 63
        static let escape: Int64 = 53
    }

    /// NX_DEVICERCMDKEYMASK: tells the right ⌘ from the left one, which `.maskCommand` can't.
    private static let rightCommandFlag: UInt64 = 0x10
    private static let modifiers: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate, .maskSecondaryFn]

    private var detector = TapDetector()
    private var listener: EventTap?
    private var escapeTap: EventTap?
    private var isEscapeHeld = false
    private var capturesEscape = false

    var isListening: Bool { listener != nil }

    /// Needs Input Monitoring; returns false until the user grants it.
    @discardableResult
    func start() -> Bool {
        guard listener == nil else { return true }
        guard CGPreflightListenEventAccess() else { return false }
        listener = EventTap(
            events: [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown],
            options: .listenOnly
        ) { [weak self] type, event in
            self?.observe(type, event)
            return true
        }
        return listener != nil
    }

    /// The tap that can swallow keys exists only while the pill is open, so it can never slow down normal typing.
    /// Closing it destroys the keys still inside it: post none, such as ⌘V, right before.
    /// Needs Accessibility; without it, only the pill's ✕ cancels.
    func setCapturesEscape(_ captures: Bool) {
        capturesEscape = captures
        if captures, escapeTap == nil {
            isEscapeHeld = false
            escapeTap = EventTap(events: [.keyDown, .keyUp], options: .defaultTap) { [weak self] type, event in
                self?.filterEscape(type, event) ?? true
            }
        } else if !captures, !isEscapeHeld {
            escapeTap = nil
        }
    }

    private func observe(_ type: CGEventType, _ event: CGEvent) {
        let time = TimeInterval(event.timestamp) / 1_000_000_000
        guard let count = detector.handle(tapEvent(type, event), at: time) else { return }
        if onTap(count) { detector.reset() }
    }

    private func tapEvent(_ type: CGEventType, _ event: CGEvent) -> TapDetector.Event {
        guard type == .flagsChanged else { return .otherInput }
        let flags = event.flags
        switch event.getIntegerValueField(.keyboardEventKeycode) {
        case KeyCode.rightCommand:
            guard flags.rawValue & Self.rightCommandFlag != 0 else { return .released(.rightCommand) }
            return flags.intersection(Self.modifiers) == .maskCommand ? .pressed(.rightCommand) : .otherInput
        case KeyCode.function:
            guard flags.contains(.maskSecondaryFn) else { return .released(.function) }
            return flags.intersection(Self.modifiers) == .maskSecondaryFn ? .pressed(.function) : .otherInput
        default:
            return .otherInput
        }
    }

    /// Returns false for the events that must not reach the app below.
    private func filterEscape(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard event.getIntegerValueField(.keyboardEventKeycode) == KeyCode.escape else { return true }
        if type == .keyUp {
            guard isEscapeHeld else { return true }
            isEscapeHeld = false
            // Not inside the callback: releasing the tap here would free the closure that is running.
            if !capturesEscape { Task { setCapturesEscape(capturesEscape) } }
            return false
        }
        // While Esc stays down its repeats are swallowed too, or they would reach the app after the pill closes.
        if isEscapeHeld { return false }
        guard capturesEscape, event.flags.intersection(Self.modifiers).isEmpty else { return true }
        isEscapeHeld = true
        Task { onEscape() }
        return false
    }
}

/// A CGEventTap on the main run loop, removed when released.
@MainActor
private final class EventTap {
    /// Returns whether the event goes on to the other apps (ignored by listen-only taps).
    private let handler: (CGEventType, CGEvent) -> Bool
    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    init?(events: [CGEventType], options: CGEventTapOptions, handler: @escaping (CGEventType, CGEvent) -> Bool) {
        self.handler = handler
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: options,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                let tap = Unmanaged<EventTap>.fromOpaque(context!).takeUnretainedValue()
                nonisolated(unsafe) let event = event
                // The source is on the main run loop, so this always runs on the main thread.
                let passes = MainActor.assumeIsolated { tap.receive(type, event) }
                return passes ? Unmanaged.passUnretained(event) : nil
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        guard let port else { return nil }
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    isolated deinit {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port { CFMachPortInvalidate(port) }
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return true
        }
        return handler(type, event)
    }
}
