//
//  TouchPadOverlay.swift
//  PS4Emu
//

import SwiftUI

/// An on-screen DualShock 4 layout: face buttons, d-pad, shoulders, triggers,
/// Options and the touchpad click, plus two analogue sticks.
///
/// It writes into `ControllerManager`'s pad sample, the same place a physical
/// controller writes, so a core sees one input path regardless of source.
struct TouchPadOverlay: View {
    @Bindable var controllers: ControllerManager

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let buttonSize = min(size.width, size.height) * 0.095

            ZStack {
                Color.black.opacity(0.18).ignoresSafeArea()

                // Shoulders and triggers along the top edge.
                VStack {
                    HStack(spacing: 12) {
                        triggerGroup(.l2, shoulder: .l1, label: "L2", shoulderLabel: "L1", width: buttonSize * 1.9)
                        Spacer()
                        triggerGroup(.r2, shoulder: .r1, label: "R2", shoulderLabel: "R1", width: buttonSize * 1.9)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    Spacer()
                }

                // Face buttons, right.
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        faceCluster(size: buttonSize)
                            .padding(.trailing, 22)
                    }
                    .padding(.bottom, 26)
                }

                // D-pad, left.
                VStack {
                    Spacer()
                    HStack {
                        dPad(size: buttonSize)
                            .padding(.leading, 22)
                        Spacer()
                    }
                    .padding(.bottom, 26)
                }

                // Sticks and the centre buttons.
                VStack {
                    Spacer()
                    HStack(spacing: 26) {
                        stick(.left, diameter: buttonSize * 1.5)
                        VStack(spacing: 10) {
                            padButton(.touchpad, systemName: "rectangle.inset.filled", caption: "Pad")
                            padButton(.options, systemName: "line.3.horizontal", caption: "Options")
                        }
                        stick(.right, diameter: buttonSize * 1.5)
                    }
                    .padding(.bottom, 108)
                    Spacer()
                }
            }
        }
    }

    // MARK: - Clusters

    private func faceCluster(size: CGFloat) -> some View {
        VStack(spacing: 6) {
            faceButton(.triangle, systemName: "triangle.fill", tint: .green, size: size)
            HStack(spacing: 6) {
                faceButton(.square, systemName: "square.fill", tint: .pink, size: size)
                faceButton(.circle, systemName: "circle.fill", tint: .red, size: size)
            }
            faceButton(.cross, systemName: "xmark", tint: .blue, size: size)
        }
    }

    private func dPad(size: CGFloat) -> some View {
        VStack(spacing: 4) {
            padButton(.up, systemName: "chevron.up", caption: nil, width: size, height: size * 0.8)
            HStack(spacing: 4) {
                padButton(.left, systemName: "chevron.left", caption: nil, width: size, height: size * 0.8)
                padButton(.right, systemName: "chevron.right", caption: nil, width: size, height: size * 0.8)
            }
            padButton(.down, systemName: "chevron.down", caption: nil, width: size, height: size * 0.8)
        }
    }

    private func triggerGroup(
        _ trigger: PadButtons,
        shoulder: PadButtons,
        label: String,
        shoulderLabel: String,
        width: CGFloat
    ) -> some View {
        VStack(spacing: 6) {
            padButton(trigger, systemName: nil, caption: label, width: width, height: 34)
            padButton(shoulder, systemName: nil, caption: shoulderLabel, width: width, height: 34)
        }
    }

    private func stick(_ stick: ControllerManager.Stick, diameter: CGFloat) -> some View {
        AnalogStick(diameter: diameter) { point in
            controllers.setTouchStick(stick, point: point)
        }
    }

    // MARK: - Buttons

    private func faceButton(_ button: PadButtons, systemName: String, tint: Color, size: CGFloat) -> some View {
        HoldButton { pressed in
            controllers.setTouchButton(button, pressed: pressed)
        } label: {
            Image(systemName: systemName)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(.white.opacity(0.14), in: Circle())
                .overlay { Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.5) }
        }
    }

    private func padButton(
        _ button: PadButtons,
        systemName: String?,
        caption: String?,
        width: CGFloat? = nil,
        height: CGFloat? = nil
    ) -> some View {
        HoldButton { pressed in
            controllers.setTouchButton(button, pressed: pressed)
        } label: {
            Group {
                if let systemName {
                    Image(systemName: systemName).font(.footnote.weight(.semibold))
                } else if let caption {
                    Text(caption).font(.caption2.weight(.semibold))
                }
            }
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: width, height: height)
            .padding(.horizontal, width == nil ? 12 : 0)
            .padding(.vertical, height == nil ? 8 : 0)
            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(.white.opacity(0.2), lineWidth: 0.5)
            }
        }
    }
}

// MARK: - HoldButton

/// A button that reports press and release, so a core sees a held button rather
/// than a tap.
struct HoldButton<Label: View>: View {
    let onChange: (Bool) -> Void
    @ViewBuilder let label: Label

    @State private var isPressed = false

    var body: some View {
        label
            .scaleEffect(isPressed ? 0.92 : 1)
            .opacity(isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.08), value: isPressed)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isPressed else { return }
                        isPressed = true
                        onChange(true)
                    }
                    .onEnded { _ in
                        isPressed = false
                        onChange(false)
                    }
            )
    }
}

// MARK: - AnalogStick

/// A draggable stick that reports a normalised position and springs back to centre.
struct AnalogStick: View {
    let diameter: CGFloat
    let onChange: (CGPoint) -> Void

    @State private var offset: CGSize = .zero

    private var knobDiameter: CGFloat { diameter * 0.62 }
    private var travel: CGFloat { (diameter - knobDiameter) / 2 }

    var body: some View {
        ZStack {
            Circle()
                .fill(.white.opacity(0.08))
                .overlay { Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }

            Circle()
                .fill(.white.opacity(0.28))
                .frame(width: knobDiameter, height: knobDiameter)
                .offset(offset)
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let limit = travel
                    let dx = max(-limit, min(limit, value.translation.width))
                    let dy = max(-limit, min(limit, value.translation.height))
                    offset = CGSize(width: dx, height: dy)
                    onChange(
                        CGPoint(
                            x: limit > 0 ? dx / limit : 0,
                            // Screen y grows downward; the pad convention is y-up.
                            y: limit > 0 ? -dy / limit : 0
                        )
                    )
                }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.7)) {
                        offset = .zero
                    }
                    onChange(.zero)
                }
        )
    }
}

#Preview {
    ZStack {
        Color.black
        TouchPadOverlay(controllers: ControllerManager())
    }
    .ignoresSafeArea()
}
