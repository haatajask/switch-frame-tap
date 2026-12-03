// SPDX-License-Identifier: GPL-2.0-only
import SwiftUI

struct TouchControlsOverlay: View {
    @ObservedObject var input: SFTControllerInput

    var body: some View {
        VStack {
            Spacer()
            if input.touchLayout == .gamepad {
                gamepadLayout
            } else {
                keyboardLayout
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .onDisappear { input.clearTouchInputs() }
    }

    private var gamepadLayout: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                TouchPadButton(title: "L", bit: SFTButtonBits.l, input: input)
                TouchPadButton(title: "ZL", bit: SFTButtonBits.zl, input: input)
                Spacer(minLength: 18)
                TouchPadButton(title: "ZR", bit: SFTButtonBits.zr, input: input)
                TouchPadButton(title: "R", bit: SFTButtonBits.r, input: input)
            }

            HStack(alignment: .bottom, spacing: 10) {
                HStack(alignment: .bottom, spacing: 8) {
                    TouchStickPad(title: "L", left: true, input: input)
                    TouchDPad(input: input)
                }
                Spacer(minLength: 8)
                VStack(spacing: 8) {
                    TouchFaceButtons(input: input)
                    HStack(spacing: 5) {
                        TouchPadButton(title: "−", bit: SFTButtonBits.minus, input: input, size: 36)
                        TouchPadButton(title: "Home", bit: SFTButtonBits.home, input: input, size: 42)
                        TouchPadButton(title: "Capture", bit: SFTButtonBits.capture, input: input, size: 42)
                        TouchPadButton(title: "+", bit: SFTButtonBits.plus, input: input, size: 36)
                    }
                    HStack(spacing: 12) {
                        TouchPadButton(title: "L3", bit: SFTButtonBits.l3, input: input, size: 36)
                        TouchStickPad(title: "R", left: false, input: input, size: 82)
                        TouchPadButton(title: "R3", bit: SFTButtonBits.r3, input: input, size: 36)
                    }
                }
            }
        }
        .padding(10)
        .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 18))
    }

    private var keyboardLayout: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                key("Q", .q); key("E", .e); key("U", .u); key("O", .o)
            }
            HStack(spacing: 8) {
                HStack(spacing: 3) { key("W", .w); key("A", .a); key("S", .s); key("D", .d) }
                Spacer(minLength: 2)
                HStack(spacing: 3) { key("I", .i); key("J", .j); key("K", .k); key("L", .l) }
            }
            HStack(spacing: 5) {
                key("Z", .z); key("X", .x); key("C", .c); key("V", .v)
                key("F", .f); key("H", .h)
                TouchPadButton(title: "−", bit: SFTButtonBits.minus, input: input, size: 32)
                TouchPadButton(title: "+", bit: SFTButtonBits.plus, input: input, size: 32)
            }
            HStack(spacing: 5) {
                key("Enter", .enter, width: 54)
                key("Home", .home, width: 48)
                key("End", .end, width: 42)
            }
            HStack(spacing: 3) {
                key("←", .arrowLeft); key("↑", .arrowUp); key("↓", .arrowDown); key("→", .arrowRight)
            }
            Text("Keyboard layout · WASD / IJKL sticks · Ryujinx button keys")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
        }
        .padding(8)
        .frame(maxWidth: 350)
        .background(.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 16))
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func key(_ title: String, _ key: SFTKeyboardKey, width: CGFloat = 32) -> some View {
        TouchKeyboardKey(title: title, key: key, input: input, width: width)
    }
}

private struct TouchFaceButtons: View {
    @ObservedObject var input: SFTControllerInput

    var body: some View {
        VStack(spacing: 3) {
            TouchPadButton(title: "X", bit: SFTButtonBits.x, input: input)
            HStack(spacing: 3) {
                TouchPadButton(title: "Y", bit: SFTButtonBits.y, input: input)
                TouchPadButton(title: "A", bit: SFTButtonBits.a, input: input)
            }
            TouchPadButton(title: "B", bit: SFTButtonBits.b, input: input)
        }
    }
}

private struct TouchDPad: View {
    @ObservedObject var input: SFTControllerInput

    var body: some View {
        VStack(spacing: 3) {
            TouchPadButton(title: "↑", bit: SFTButtonBits.up, input: input, size: 38)
            HStack(spacing: 3) {
                TouchPadButton(title: "←", bit: SFTButtonBits.left, input: input, size: 38)
                TouchPadButton(title: "↓", bit: SFTButtonBits.down, input: input, size: 38)
                TouchPadButton(title: "→", bit: SFTButtonBits.right, input: input, size: 38)
            }
        }
    }
}

private struct TouchPadButton: View {
    let title: String
    let bit: UInt64
    @ObservedObject var input: SFTControllerInput
    var size: CGFloat = 44
    @State private var pressed = false

    var body: some View {
        Text(title)
            .font(.system(size: title.count > 3 ? 9 : 13, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: size, height: size)
            .background(pressed ? .white.opacity(0.48) : .white.opacity(0.20), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.38), lineWidth: 1))
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in setPressed(true) }
                .onEnded { _ in setPressed(false) })
            .onDisappear { setPressed(false) }
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
    }

    private func setPressed(_ value: Bool) {
        guard pressed != value else { return }
        pressed = value
        input.pressTouchButton(bit, down: value)
    }
}

private struct TouchKeyboardKey: View {
    let title: String
    let key: SFTKeyboardKey
    @ObservedObject var input: SFTControllerInput
    var width: CGFloat = 32
    @State private var pressed = false

    var body: some View {
        Text(title)
            .font(.system(size: title.count > 2 ? 9 : 12, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: width, height: 32)
            .background(pressed ? .white.opacity(0.5) : .white.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.35), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 6))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in setPressed(true) }
                .onEnded { _ in setPressed(false) })
            .onDisappear { setPressed(false) }
            .accessibilityLabel("Key \(title)")
            .accessibilityAddTraits(.isButton)
    }

    private func setPressed(_ value: Bool) {
        guard pressed != value else { return }
        pressed = value
        input.pressKeyboardKey(key, down: value)
    }
}

private struct TouchStickPad: View {
    let title: String
    let left: Bool
    @ObservedObject var input: SFTControllerInput
    var size: CGFloat = 84
    @State private var knob = CGPoint.zero
    @State private var active = false

    var body: some View {
        GeometryReader { geometry in
            let diameter = min(geometry.size.width, geometry.size.height)
            let radius = diameter * 0.34
            ZStack {
                Circle().fill(.white.opacity(0.14))
                Circle().stroke(.white.opacity(0.35), lineWidth: 1)
                    .padding(diameter * 0.18)
                Circle().fill(active ? .white.opacity(0.58) : .white.opacity(0.30))
                    .frame(width: diameter * 0.38, height: diameter * 0.38)
                    .overlay(Circle().stroke(.white.opacity(0.55), lineWidth: 1))
                    .offset(x: knob.x, y: knob.y)
                Text(title)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
                    .offset(y: diameter * 0.39)
            }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
                    var dx = value.location.x - center.x
                    var dy = value.location.y - center.y
                    let magnitude = sqrt(dx * dx + dy * dy)
                    if magnitude > radius {
                        dx *= radius / magnitude
                        dy *= radius / magnitude
                    }
                    knob = CGPoint(x: dx, y: dy)
                    active = true
                    input.moveTouchStick(left: left, x: dx / radius, y: -dy / radius, active: true)
                }
                .onEnded { _ in
                    knob = .zero
                    active = false
                    input.moveTouchStick(left: left, x: 0, y: 0, active: false)
                })
            .accessibilityLabel(left ? "Left analog stick" : "Right analog stick")
        }
        .frame(width: size, height: size)
    }
}
