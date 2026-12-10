import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import GrizzyBotCore
import WebKit

/// This Mac computer input via Accessibility when possible; CGEvent fallback.
enum MacAccessibility {
    static func perform(_ input: ComputerInput, at cgPoint: CGPoint, to dragEnd: CGPoint = .zero) -> ComputerActionResult {
        // A bot never operates GrizzyBot itself: it could otherwise answer its own approval prompt.
        let ownPoint = input.kind.usesScreenshotPoint && (isOwnWindow(at: cgPoint) || (input.kind == .drag && isOwnWindow(at: dragEnd)))
        let ownKeys = (input.kind == .type || input.kind == .key)
            && NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        if ownPoint || ownKeys {
            return ComputerActionResult(ok: false, summary: "Refused: that would operate GrizzyBot itself. Click into another app first.")
        }
        switch input.kind {
        case .open:
            if let url = URL(string: input.text), ComputerURLPolicy.allows(url) {
                NSWorkspace.shared.open(url)
                return ComputerActionResult(summary: "Opened \(input.text)")
            }
            return ComputerActionResult(ok: false, summary: "Blocked or invalid URL")
        case .click:
            return click(at: cgPoint, button: .left, count: 1)
        case .rightClick:
            return click(at: cgPoint, button: .right, count: 1)
        case .doubleClick:
            return click(at: cgPoint, button: .left, count: 2)
        case .drag:
            return drag(from: cgPoint, to: dragEnd)
        case .scroll:
            return scroll(at: cgPoint, delta: Double(input.text) ?? 120)
        case .type:
            return typeText(input.text)
        case .key:
            return pressKey(input.text)
        }
    }

    static func permissionStatus() -> (accessibility: Bool, screenRecording: Bool) {
        (AXIsProcessTrusted(), CGPreflightScreenCaptureAccess())
    }

    static func promptAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": kCFBooleanTrue!] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openSettings("Privacy_Accessibility")
    }

    static func promptScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        openSettings("Privacy_ScreenCapture")
    }

    static func openSettings(_ pane: String) {
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?\(pane)",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(pane)",
        ]
        for raw in urls {
            if let url = URL(string: raw) {
                NSWorkspace.shared.open(url)
                return
            }
        }
    }

    private static func click(at point: CGPoint, button: CGMouseButton, count: Int) -> ComputerActionResult {
        if button == .left, count == 1, let hit = AXClick(at: point) {
            return ComputerActionResult(summary: "Clicked (\(Int(point.x)), \(Int(point.y)))", hit: hit)
        }
        let downType: CGEventType = button == .right ? .rightMouseDown : .leftMouseDown
        let upType: CGEventType = button == .right ? .rightMouseUp : .leftMouseUp
        func post(_ type: CGEventType, clickCount: Int) {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
            event?.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
            event?.post(tap: .cghidEventTap)
        }
        if count >= 2 {
            post(downType, clickCount: 1)
            post(upType, clickCount: 1)
            post(downType, clickCount: 2)
            post(upType, clickCount: 2)
        } else {
            post(downType, clickCount: 1)
            post(upType, clickCount: 1)
        }
        let label = button == .right ? "Right-clicked" : (count >= 2 ? "Double-clicked" : "Clicked")
        return ComputerActionResult(
            summary: "\(label) (\(Int(point.x)), \(Int(point.y))) via mouse event",
            hit: ComputerHit(role: "cg-event")
        )
    }

    /// Whether the topmost window at a screen point is one of ours. Layers above 199 are the cursor and system overlays.
    private static func isOwnWindow(at point: CGPoint) -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windows {
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            guard layer >= 0, layer < 200, (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.contains(point)
            else { continue }
            // The Dock owns a screen-sized transparent window.
            if window[kCGWindowOwnerName as String] as? String == "Dock", rect.width >= 800, rect.height >= 600 { continue }
            return window[kCGWindowOwnerPID as String] as? Int32 == ProcessInfo.processInfo.processIdentifier
        }
        return false
    }

    private static func drag(from start: CGPoint, to end: CGPoint) -> ComputerActionResult {
        func post(_ type: CGEventType, _ point: CGPoint) {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
            usleep(15_000)
        }
        post(.mouseMoved, start)
        post(.leftMouseDown, start)
        usleep(150_000)
        for step in 1...20 {
            let part = CGFloat(step) / 20
            post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part))
        }
        usleep(150_000)
        post(.leftMouseUp, end)
        return ComputerActionResult(
            summary: "Dragged (\(Int(start.x)), \(Int(start.y))) to (\(Int(end.x)), \(Int(end.y)))",
            hit: ComputerHit(role: "cg-event")
        )
    }

    private static func scroll(at point: CGPoint, delta: Double) -> ComputerActionResult {
        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: Int32(-delta),
            wheel2: 0,
            wheel3: 0
        )
        event?.location = point
        event?.post(tap: .cghidEventTap)
        return ComputerActionResult(summary: "Scrolled \(Int(delta)) at (\(Int(point.x)), \(Int(point.y)))")
    }

    private static func typeText(_ text: String) -> ComputerActionResult {
        guard !text.isEmpty else {
            return ComputerActionResult(ok: false, summary: "Nothing to type")
        }
        if let hit = AXInsert(text) {
            return ComputerActionResult(summary: "Typed \(text.count) characters", hit: hit)
        }
        for piece in ComputerTyping.pieces(text) {
            switch piece {
            case .text(let run): postKey(0, flags: [], text: run)
            case .key(let code): postKey(code, flags: [], text: nil)
            }
            usleep(12_000)
        }
        return ComputerActionResult(summary: "Typed \(text.count) characters via key events")
    }

    private static func postKey(_ code: UInt16, flags: CGEventFlags, text: String?) {
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown)
            event?.flags = flags
            if let text {
                let units = Array(text.utf16)
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            }
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func pressKey(_ name: String) -> ComputerActionResult {
        let chord = ComputerKeyMap.parse(name)
        if let reason = ComputerKeyMap.refusal(chord) {
            return ComputerActionResult(ok: false, summary: reason)
        }
        if ComputerKeyMap.isKnown(chord.key) {
            postKey(chord.virtualKey, flags: chord.flags, text: nil)
        } else if chord.key.count == 1 {
            postKey(0, flags: chord.flags, text: chord.key)
        } else {
            return ComputerActionResult(ok: false, summary: "Unknown key \"\(name)\"")
        }
        return ComputerActionResult(summary: "Pressed \(name)")
    }

    private static func AXClick(at point: CGPoint) -> ComputerHit? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        var element: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element)
        guard err == .success, let element else { return nil }
        let action = kAXPressAction as CFString
        guard AXUIElementPerformAction(element, action) == .success else { return nil }
        return describe(element)
    }

    private static func AXInsert(_ text: String) -> ComputerHit? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let ref = focused
        else { return nil }
        let element = unsafeDowncast(ref as AnyObject, to: AXUIElement.self)

        var current: CFTypeRef?
        let existing: String
        if AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &current) == .success {
            existing = (current as? String) ?? ""
        } else {
            existing = ""
        }

        var insertAt = existing.utf16.count
        var selected = 0
        var rangeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
           let axValue = rangeRef {
            var cfRange = CFRange()
            if let value = Self.axValue(axValue), AXValueGetValue(value, .cfRange, &cfRange) {
                insertAt = max(0, min(existing.utf16.count, cfRange.location))
                selected = max(0, cfRange.length)
            }
        }
        let ns = existing as NSString
        let loc = min(max(0, insertAt), ns.length)
        let prefix = ns.substring(to: loc)
        let suffix = ns.substring(from: min(ns.length, loc + selected))
        let next = prefix + text + suffix
        let value = next as CFString
        guard AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, value) == .success else {
            return nil
        }
        var newRange = CFRange(location: loc + (text as NSString).length, length: 0)
        if let axRange = AXValueCreate(.cfRange, &newRange) {
            AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, axRange)
        }
        return describe(element)
    }

    /// Visible AX targets in screenshot-pixel space for the captured display.
    /// Never descends into this process — querying our own `NSHostingView` off the main
    /// actor re-enters SwiftUI (`ChatView`) and traps on MainActor isolation.
    static func outline(
        cocoaFrame: CGRect,
        frame: ComputerScreenFrame,
        primaryMaxY: CGFloat
    ) -> String {
        guard AXIsProcessTrusted() else {
            return "Accessibility off. Enable it in Settings → Computer before clicking This Mac."
        }
        var lines: [String] = []
        var visited = 0
        let selfPid = ProcessInfo.processInfo.processIdentifier
        let system = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &focusedRef) == .success,
           let focusedRef
        {
            let focused = unsafeDowncast(focusedRef as AnyObject, to: AXUIElement.self)
            if !belongsToProcess(focused, pid: selfPid) {
                collect(
                    from: focused,
                    cocoaFrame: cocoaFrame,
                    frame: frame,
                    primaryMaxY: primaryMaxY,
                    depth: 0,
                    lines: &lines,
                    visited: &visited,
                    skipPid: selfPid
                )
            }
        }
        if lines.count < 12 {
            collect(
                from: system,
                cocoaFrame: cocoaFrame,
                frame: frame,
                primaryMaxY: primaryMaxY,
                depth: 0,
                lines: &lines,
                visited: &visited,
                skipPid: selfPid
            )
        }
        if lines.isEmpty {
            return "No AX targets on this display. Click (x,y) is screenshot pixels, origin top-left."
        }
        return ComputerOutline.format(lines: lines)
    }

    private static let interactiveRoles: Set<String> = [
        "AXButton", "AXLink", "AXTextField", "AXTextArea", "AXCheckBox",
        "AXRadioButton", "AXPopUpButton", "AXMenuItem", "AXComboBox",
        "AXTab", "AXSlider", "AXIncrementor", "AXDisclosureTriangle",
        "AXMenuButton", "AXSearchField",
    ]

    private static func belongsToProcess(_ element: AXUIElement, pid: pid_t) -> Bool {
        var elementPid: pid_t = 0
        guard AXUIElementGetPid(element, &elementPid) == .success else { return false }
        return elementPid == pid
    }

    private static func collect(
        from element: AXUIElement,
        cocoaFrame: CGRect,
        frame: ComputerScreenFrame,
        primaryMaxY: CGFloat,
        depth: Int,
        lines: inout [String],
        visited: inout Int,
        skipPid: pid_t
    ) {
        guard depth < 10, lines.count < ComputerOutline.maxLines, visited < 400 else { return }
        // Skip before any attribute walk — children of our own windows rebuild SwiftUI AX.
        if belongsToProcess(element, pid: skipPid) { return }
        visited += 1
        let role = axString(element, kAXRoleAttribute as String)
        if interactiveRoles.contains(role) || role == "AXWindow" {
            if let line = outlineLine(
                element,
                role: role,
                cocoaFrame: cocoaFrame,
                frame: frame,
                primaryMaxY: primaryMaxY
            ) {
                lines.append(line)
            }
        }
        guard depth < 9 else { return }
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let childrenRef
        else { return }
        guard CFGetTypeID(childrenRef) == CFArrayGetTypeID() else { return }
        let cfArray = unsafeBitCast(childrenRef, to: CFArray.self)
        let count = CFArrayGetCount(cfArray)
        for i in 0..<count {
            guard lines.count < ComputerOutline.maxLines, visited < 400 else { return }
            let child = unsafeBitCast(CFArrayGetValueAtIndex(cfArray, i), to: AXUIElement.self)
            collect(
                from: child,
                cocoaFrame: cocoaFrame,
                frame: frame,
                primaryMaxY: primaryMaxY,
                depth: depth + 1,
                lines: &lines,
                visited: &visited,
                skipPid: skipPid
            )
        }
    }

    private static func outlineLine(
        _ element: AXUIElement,
        role: String,
        cocoaFrame: CGRect,
        frame: ComputerScreenFrame,
        primaryMaxY: CGFloat
    ) -> String? {
        guard let origin = axPoint(element, kAXPositionAttribute as String),
              let size = axSize(element, kAXSizeAttribute as String),
              size.width >= 2, size.height >= 2
        else { return nil }
        let displayCG = CGRect(
            x: cocoaFrame.minX,
            y: primaryMaxY - cocoaFrame.maxY,
            width: cocoaFrame.width,
            height: cocoaFrame.height
        )
        let elementCG = CGRect(origin: origin, size: size)
        guard displayCG.intersects(elementCG) else { return nil }
        let shot = ComputerCoordinates.screenshotPoint(
            cgEventX: origin.x,
            cgEventY: origin.y,
            frame: frame,
            cocoaFrameOriginX: cocoaFrame.origin.x,
            cocoaFrameOriginY: cocoaFrame.origin.y,
            cocoaFrameHeight: cocoaFrame.height,
            primaryMaxY: primaryMaxY
        )
        let scaleX = frame.pointWidth > 0 ? Double(frame.pixelWidth) / frame.pointWidth : 1
        let scaleY = frame.pointHeight > 0 ? Double(frame.pixelHeight) / frame.pointHeight : 1
        let title = axString(element, kAXTitleAttribute as String)
        let fallback = axString(element, kAXDescriptionAttribute as String)
        let value = axString(element, kAXValueAttribute as String)
        let label = [title, fallback, value].first { !$0.isEmpty } ?? role
        return ComputerOutline.line(
            tag: role.replacingOccurrences(of: "AX", with: "").lowercased(),
            title: label,
            x: Int(shot.x.rounded()),
            y: Int(shot.y.rounded()),
            width: Int((size.width * scaleX).rounded()),
            height: Int((size.height * scaleY).rounded())
        )
    }

    private static func axString(_ element: AXUIElement, _ attr: String) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &value) == .success else { return "" }
        return (value as? String) ?? ""
    }

    /// The attribute as an `AXValue`, or nil if the target app returned some other CF type.
    private static func axValue(_ ref: CFTypeRef) -> AXValue? {
        guard CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        return unsafeBitCast(ref, to: AXValue.self)
    }

    private static func axPoint(_ element: AXUIElement, _ attr: String) -> CGPoint? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success, let ref else { return nil }
        var point = CGPoint.zero
        guard let value = axValue(ref), AXValueGetValue(value, .cgPoint, &point) else { return nil }
        return point
    }

    private static func axSize(_ element: AXUIElement, _ attr: String) -> CGSize? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success, let ref else { return nil }
        var size = CGSize.zero
        guard let value = axValue(ref), AXValueGetValue(value, .cgSize, &size) else { return nil }
        return size
    }

    private static func describe(_ element: AXUIElement) -> ComputerHit {
        func str(_ attr: String) -> String {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, attr as CFString, &value) == .success else { return "" }
            return (value as? String) ?? ""
        }
        return ComputerHit(
            role: str(kAXRoleAttribute as String),
            title: str(kAXTitleAttribute as String).isEmpty
                ? (str(kAXDescriptionAttribute as String).isEmpty
                    ? str(kAXValueAttribute as String)
                    : str(kAXDescriptionAttribute as String))
                : str(kAXTitleAttribute as String),
            href: str("AXURL"),
            tag: str(kAXSubroleAttribute as String)
        )
    }
}

enum ComputerURLPolicy {
    static func allows(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        switch scheme {
        case "http", "https", "about": return true
        default: return false
        }
    }

    static func allowsNavigation(to url: URL) -> Bool {
        allows(url)
    }
}

enum BotDesktopHTML {
    static func page(homeURL: URL) -> String {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: homeURL.path)) ?? []
        let items = files.filter { !$0.hasPrefix(".") }.map { name in
            "<li><code>\(escapeHTML(name))</code></li>"
        }.joined()
        let title = escapeHTML(homeURL.lastPathComponent)
        return """
        <html><head><meta charset="utf-8">
        <style>
        body { margin:0; font: 14px -apple-system, sans-serif; background:#111318; color:#e8eaed; }
        header { padding:14px 18px; background:#1b1e24; border-bottom:1px solid #2a2e36; }
        main { display:flex; height: calc(100vh - 48px); }
        nav { width: 240px; padding: 16px; border-right: 1px solid #2a2e36; overflow:auto; }
        section.workspace { flex:1; padding:24px; background:#161a22; }
        .badge { display:inline-block; margin-top:12px; padding:8px 12px; background:#2a9d8f; color:#04120f; border-radius:8px; font-weight:600; }
        </style></head>
        <body>
        <header>GrizzyBot computer — \(title)</header>
        <main>
          <nav><p>Home files</p><ul>\(items.isEmpty ? "<li><em>empty</em></li>" : items)</ul></nav>
          <section class="workspace">
            <h1>Desktop</h1>
            <p>In-app browser surface for this bot. Use computer_open to load a URL.</p>
            <div class="badge">Ready</div>
          </section>
        </main>
        </body></html>
        """
    }

    static func escapeHTML(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    /// Escape for single-quoted JavaScript string literals in WKWebView evaluateJavaScript.
    static func jsStringLiteral(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}

@MainActor
final class ComputerNavigationDelegate: NSObject, WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(ComputerURLPolicy.allowsNavigation(to: url) ? .allow : .cancel)
    }
}
