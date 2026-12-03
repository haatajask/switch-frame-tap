// SPDX-License-Identifier: GPL-2.0-only
import Combine
import Foundation
import GameController
import Network

enum SFTButtonBits {
    static let a: UInt64 = 1 << 0
    static let b: UInt64 = 1 << 1
    static let x: UInt64 = 1 << 2
    static let y: UInt64 = 1 << 3
    static let l3: UInt64 = 1 << 4
    static let r3: UInt64 = 1 << 5
    static let l: UInt64 = 1 << 6
    static let r: UInt64 = 1 << 7
    static let zl: UInt64 = 1 << 8
    static let zr: UInt64 = 1 << 9
    static let plus: UInt64 = 1 << 10
    static let minus: UInt64 = 1 << 11
    static let left: UInt64 = 1 << 12
    static let up: UInt64 = 1 << 13
    static let right: UInt64 = 1 << 14
    static let down: UInt64 = 1 << 15
    static let home: UInt64 = 1 << 18
    static let capture: UInt64 = 1 << 19
}

enum SFTTouchLayout: String, CaseIterable, Identifiable, Hashable {
    case gamepad
    case keyboard

    var id: String { rawValue }
    var title: String { self == .gamepad ? "Gamepad" : "Keyboard" }
}

enum SFTKeyboardKey: String, Hashable {
    case q, w, e, o, u
    case a, s, d, f, h, j, k, l
    case z, x, c, v, i
    case enter, minus, home, end
    case arrowUp, arrowLeft, arrowDown, arrowRight
}

struct SFTStickState: Equatable {
    var x: Int32 = 0
    var y: Int32 = 0
}

enum SFTInputMessage {
    static func make(controller: Bool, buttons: UInt64 = 0,
                     lx: Int32 = 0, ly: Int32 = 0,
                     rx: Int32 = 0, ry: Int32 = 0) -> Data {
        var result = Data(repeating: 0, count: 32)
        result.replaceSubrange(0..<4, with: Data("SFTI".utf8))
        put32(controller ? 1 : 0, into: &result, at: 4)
        put32(UInt32(truncatingIfNeeded: buttons), into: &result, at: 8)
        put32(UInt32(truncatingIfNeeded: buttons >> 32), into: &result, at: 12)
        put32(UInt32(bitPattern: lx), into: &result, at: 16)
        put32(UInt32(bitPattern: ly), into: &result, at: 20)
        put32(UInt32(bitPattern: rx), into: &result, at: 24)
        put32(UInt32(bitPattern: ry), into: &result, at: 28)
        return result
    }

    private static func put32(_ value: UInt32, into data: inout Data, at offset: Int) {
        for i in 0..<4 { data[offset + i] = UInt8(truncatingIfNeeded: value >> (i * 8)) }
    }
}

/// Controller adapter for the SFTR viewer-input extension. GameController
/// hardware and both virtual touch layouts share the same SFTI output state.
final class SFTControllerInput: ObservableObject {
    @Published var touchControlsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(touchControlsEnabled, forKey: "sft_touch_controls")
            if !touchControlsEnabled { clearTouchInputs() }
        }
    }
    @Published var physicalControlsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(physicalControlsEnabled, forKey: "sft_physical_controls")
            readPhysicalState()
        }
    }
    @Published var matchButtonLabels: Bool {
        didSet {
            UserDefaults.standard.set(matchButtonLabels, forKey: "sft_match_button_labels")
            readPhysicalState()
        }
    }
    @Published var touchLayout: SFTTouchLayout {
        didSet {
            UserDefaults.standard.set(touchLayout.rawValue, forKey: "sft_touch_layout")
            touchButtons = 0
            keyboardKeys.removeAll()
            touchLeftActive = false
            touchRightActive = false
        }
    }
    @Published private(set) var controllerName = "No game controller connected"
    @Published private(set) var consoleTakesInput = false

    var statusText: String {
        guard consoleTakesInput else {
            return "On the Switch, open Switch Frame Tap → Beta and enable Controls from the viewer."
        }
        if physicalControlsEnabled, controller != nil {
            return "\(controllerName) connected."
        }
        if touchControlsEnabled {
            return "Touch controls are ready."
        }
        return "Connect a controller or turn on Touch controls."
    }

    private struct PhysicalState {
        var buttons: UInt64 = 0
        var left = SFTStickState()
        var right = SFTStickState()
    }

    private var controller: GCController?
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var connection: NWConnection?
    private var consoleAllowsInput = false
    private var appIsActive = true
    private var screenIsPlaying = true
    private var attached = false
    private var physical = PhysicalState()
    private var touchButtons: UInt64 = 0
    private var keyboardKeys: Set<SFTKeyboardKey> = []
    private var touchLeft = SFTStickState()
    private var touchRight = SFTStickState()
    private var touchLeftActive = false
    private var touchRightActive = false

    init() {
        let defaults = UserDefaults.standard
        touchControlsEnabled = defaults.object(forKey: "sft_touch_controls") as? Bool ?? true
        physicalControlsEnabled = defaults.object(forKey: "sft_physical_controls") as? Bool ?? true
        matchButtonLabels = defaults.bool(forKey: "sft_match_button_labels")
        touchLayout = SFTTouchLayout(rawValue: defaults.string(forKey: "sft_touch_layout") ?? "gamepad") ?? .gamepad

        observers.append(NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshController() })
        observers.append(NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshController() })

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshController()
            GCController.startWirelessControllerDiscovery { }
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
                self?.sendCurrentState()
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func setConnection(_ connection: NWConnection?) {
        onMain { [weak self] in
            guard let self else { return }
            self.connection = connection
            self.attached = false
            if connection == nil { self.consoleAllowsInput = false }
        }
    }

    func setConsoleTakesInput(_ value: Bool) {
        onMain { [weak self] in self?.consoleTakesInput = value }
    }

    func setAppActive(_ value: Bool) {
        onMain { [weak self] in self?.appIsActive = value }
    }

    func setScreenPlaying(_ value: Bool) {
        onMain { [weak self] in self?.screenIsPlaying = value }
    }

    func pressTouchButton(_ bit: UInt64, down: Bool) {
        if down { touchButtons |= bit } else { touchButtons &= ~bit }
    }

    func pressKeyboardKey(_ key: SFTKeyboardKey, down: Bool) {
        if down { keyboardKeys.insert(key) } else { keyboardKeys.remove(key) }
    }

    func moveTouchStick(left: Bool, x: Double, y: Double, active: Bool) {
        let value = Self.normalizedStick(x: x, y: y)
        if left {
            touchLeft = value
            touchLeftActive = active
        } else {
            touchRight = value
            touchRightActive = active
        }
    }

    func clearTouchInputs() {
        touchButtons = 0
        keyboardKeys.removeAll()
        touchLeft = SFTStickState()
        touchRight = SFTStickState()
        touchLeftActive = false
        touchRightActive = false
    }

    private func refreshController() {
        let next = GCController.controllers().first(where: { $0.extendedGamepad != nil || $0.microGamepad != nil })
        guard next !== controller else {
            readPhysicalState()
            return
        }
        controller?.extendedGamepad?.valueChangedHandler = nil
        controller?.microGamepad?.valueChangedHandler = nil
        controller = next
        physical = PhysicalState()
        controllerName = next?.vendorName ?? "No game controller connected"
        if let gamepad = next?.extendedGamepad {
            gamepad.valueChangedHandler = { [weak self] _, _ in
                DispatchQueue.main.async { [weak self] in self?.readPhysicalState() }
            }
        } else if let gamepad = next?.microGamepad {
            gamepad.valueChangedHandler = { [weak self] _, _ in
                DispatchQueue.main.async { [weak self] in self?.readPhysicalState() }
            }
        }
        readPhysicalState()
    }

    private func readPhysicalState() {
        guard physicalControlsEnabled, let controller else {
            physical = PhysicalState()
            return
        }
        if let gamepad = controller.extendedGamepad {
            var buttons: UInt64 = 0
            if matchButtonLabels {
                if gamepad.buttonA.isPressed { buttons |= SFTButtonBits.a }
                if gamepad.buttonB.isPressed { buttons |= SFTButtonBits.b }
                if gamepad.buttonX.isPressed { buttons |= SFTButtonBits.x }
                if gamepad.buttonY.isPressed { buttons |= SFTButtonBits.y }
            } else {
                // GameController's A/B/X/Y are by physical face-button position.
                if gamepad.buttonA.isPressed { buttons |= SFTButtonBits.b }
                if gamepad.buttonB.isPressed { buttons |= SFTButtonBits.a }
                if gamepad.buttonX.isPressed { buttons |= SFTButtonBits.y }
                if gamepad.buttonY.isPressed { buttons |= SFTButtonBits.x }
            }
            if gamepad.leftThumbstickButton?.isPressed == true { buttons |= SFTButtonBits.l3 }
            if gamepad.rightThumbstickButton?.isPressed == true { buttons |= SFTButtonBits.r3 }
            if gamepad.leftShoulder.isPressed { buttons |= SFTButtonBits.l }
            if gamepad.rightShoulder.isPressed { buttons |= SFTButtonBits.r }
            if gamepad.leftTrigger.value > 0.30 { buttons |= SFTButtonBits.zl }
            if gamepad.rightTrigger.value > 0.30 { buttons |= SFTButtonBits.zr }
            if gamepad.buttonMenu.isPressed { buttons |= SFTButtonBits.plus }
            if gamepad.buttonOptions?.isPressed == true { buttons |= SFTButtonBits.minus }
            if gamepad.buttonHome?.isPressed == true { buttons |= SFTButtonBits.home }
            if gamepad.dpad.left.isPressed { buttons |= SFTButtonBits.left }
            if gamepad.dpad.up.isPressed { buttons |= SFTButtonBits.up }
            if gamepad.dpad.right.isPressed { buttons |= SFTButtonBits.right }
            if gamepad.dpad.down.isPressed { buttons |= SFTButtonBits.down }
            physical = PhysicalState(
                buttons: buttons,
                left: Self.normalizedStick(x: Double(gamepad.leftThumbstick.xAxis.value),
                                           y: Double(gamepad.leftThumbstick.yAxis.value)),
                right: Self.normalizedStick(x: Double(gamepad.rightThumbstick.xAxis.value),
                                            y: Double(gamepad.rightThumbstick.yAxis.value)))
        } else if let gamepad = controller.microGamepad {
            var buttons: UInt64 = 0
            if gamepad.buttonA.isPressed { buttons |= matchButtonLabels ? SFTButtonBits.a : SFTButtonBits.b }
            if gamepad.buttonX.isPressed { buttons |= matchButtonLabels ? SFTButtonBits.x : SFTButtonBits.y }
            if gamepad.buttonMenu.isPressed { buttons |= SFTButtonBits.plus }
            if gamepad.dpad.left.isPressed { buttons |= SFTButtonBits.left }
            if gamepad.dpad.up.isPressed { buttons |= SFTButtonBits.up }
            if gamepad.dpad.right.isPressed { buttons |= SFTButtonBits.right }
            if gamepad.dpad.down.isPressed { buttons |= SFTButtonBits.down }
            physical = PhysicalState(buttons: buttons)
        }
    }

    private func sendCurrentState() {
        guard let connection else {
            attached = false
            return
        }
        guard consoleAllowsInput else {
            if attached {
                connection.send(content: SFTInputMessage.make(controller: false), completion: .contentProcessed { _ in })
            }
            attached = false
            return
        }

        let hasController = touchControlsEnabled || (physicalControlsEnabled && controller != nil)
        guard hasController else {
            if attached {
                connection.send(content: SFTInputMessage.make(controller: false), completion: .contentProcessed { _ in })
            }
            attached = false
            return
        }

        let playing = appIsActive && screenIsPlaying
        let physicalState = physicalControlsEnabled ? physical : PhysicalState()
        let touchButtonMask = touchControlsEnabled
            ? (touchLayout == .gamepad ? touchButtons : (keyboardButtonMask() | touchButtons)) : 0
        let buttons = playing ? (touchButtonMask | physicalState.buttons) : 0
        let left: SFTStickState
        let right: SFTStickState
        if !playing {
            left = SFTStickState(); right = SFTStickState()
        } else if touchControlsEnabled && touchLayout == .gamepad && touchLeftActive {
            left = touchLeft
            right = touchRightActive ? touchRight : physicalState.right
        } else if touchControlsEnabled && touchLayout == .gamepad && touchRightActive {
            left = physicalState.left
            right = touchRight
        } else if touchControlsEnabled && touchLayout == .keyboard {
            let keyboard = keyboardStickState()
            left = keyboard.leftIsNeutral ? physicalState.left : keyboard.left
            right = keyboard.rightIsNeutral ? physicalState.right : keyboard.right
        } else {
            left = physicalState.left
            right = physicalState.right
        }
        let message = SFTInputMessage.make(controller: true, buttons: buttons,
                                           lx: left.x, ly: left.y, rx: right.x, ry: right.y)
        connection.send(content: message, completion: .contentProcessed { _ in })
        attached = true
    }

    private func keyboardButtonMask() -> UInt64 {
        var buttons: UInt64 = 0
        let mapping: [(SFTKeyboardKey, UInt64)] = [
            (.z, SFTButtonBits.a), (.x, SFTButtonBits.b), (.c, SFTButtonBits.x), (.v, SFTButtonBits.y),
            (.f, SFTButtonBits.l3), (.h, SFTButtonBits.r3), (.e, SFTButtonBits.l), (.u, SFTButtonBits.r),
            (.q, SFTButtonBits.zl), (.o, SFTButtonBits.zr), (.enter, SFTButtonBits.plus),
            (.minus, SFTButtonBits.minus), (.home, SFTButtonBits.home), (.end, SFTButtonBits.capture),
            (.arrowLeft, SFTButtonBits.left), (.arrowUp, SFTButtonBits.up),
            (.arrowRight, SFTButtonBits.right), (.arrowDown, SFTButtonBits.down)
        ]
        for (key, bit) in mapping where keyboardKeys.contains(key) { buttons |= bit }
        return buttons
    }

    private func keyboardStickState() -> (left: SFTStickState, right: SFTStickState,
                                         leftIsNeutral: Bool, rightIsNeutral: Bool) {
        let lx = (keyboardKeys.contains(.d) ? 1.0 : 0.0) - (keyboardKeys.contains(.a) ? 1.0 : 0.0)
        let ly = (keyboardKeys.contains(.w) ? 1.0 : 0.0) - (keyboardKeys.contains(.s) ? 1.0 : 0.0)
        let rx = (keyboardKeys.contains(.l) ? 1.0 : 0.0) - (keyboardKeys.contains(.j) ? 1.0 : 0.0)
        let ry = (keyboardKeys.contains(.i) ? 1.0 : 0.0) - (keyboardKeys.contains(.k) ? 1.0 : 0.0)
        return (Self.normalizedStick(x: lx, y: ly), Self.normalizedStick(x: rx, y: ry),
                lx == 0 && ly == 0, rx == 0 && ry == 0)
    }

    private static func normalizedStick(x: Double, y: Double) -> SFTStickState {
        let full = 32_767.0
        let sx = min(1.0, max(-1.0, x)) * full
        let sy = min(1.0, max(-1.0, y)) * full
        let magnitude = sqrt(sx * sx + sy * sy)
        let dead = full * 0.08
        guard magnitude > dead else { return SFTStickState() }
        let scale = min((magnitude - dead) / (full - dead) / magnitude * full, full / magnitude)
        return SFTStickState(x: Int32(sx * scale), y: Int32(sy * scale))
    }

    private func onMain(_ action: @escaping () -> Void) {
        if Thread.isMainThread { action() } else { DispatchQueue.main.async(execute: action) }
    }

    deinit {
        timer?.invalidate()
        observers.forEach(NotificationCenter.default.removeObserver)
        controller?.extendedGamepad?.valueChangedHandler = nil
        controller?.microGamepad?.valueChangedHandler = nil
        GCController.stopWirelessControllerDiscovery()
    }
}
