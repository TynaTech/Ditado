import AppKit
import ApplicationServices

extension NSScreen {
    /// The screen of the window the user types in, or the one with the pointer when macOS doesn't say.
    @MainActor
    static var focused: NSScreen? {
        focusedWindowCenter.flatMap { center in screens.first { $0.frame.contains(center) } }
            ?? screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? main
    }

    @MainActor
    private static var focusedWindowCenter: CGPoint? {
        guard let app = NSWorkspace.shared.frontmostApplication, let primary = screens.first else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // An app that hangs must not hold the pill back.
        AXUIElementSetMessagingTimeout(element, 0.2)

        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        let focused = window as! AXUIElement

        var position = CGPoint.zero
        var size = CGSize.zero
        guard read(kAXPositionAttribute, of: focused, as: .cgPoint, into: &position),
              read(kAXSizeAttribute, of: focused, as: .cgSize, into: &size) else { return nil }
        // Accessibility counts from the top of the primary screen, AppKit from its bottom.
        return CGPoint(x: position.x + size.width / 2, y: primary.frame.maxY - position.y - size.height / 2)
    }

    private static func read<T: BitwiseCopyable>(_ attribute: String, of element: AXUIElement, as type: AXValueType, into value: inout T) -> Bool {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success,
              let result, CFGetTypeID(result) == AXValueGetTypeID() else { return false }
        return AXValueGetValue(result as! AXValue, type, &value)
    }
}
