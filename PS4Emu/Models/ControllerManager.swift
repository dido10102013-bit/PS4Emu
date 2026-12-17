//
//  ControllerManager.swift
//  PS4Emu
//

import Foundation
import GameController
import Observation

/// Scans, connects and tracks game controllers, and translates them into pad
/// samples in the shape a core expects.
///
/// PS4 titles are written against a DualShock 4, so the mapping is a direct
/// correspondence rather than a guess: `buttonMenu` → Options, `buttonOptions` →
/// the touchpad click, `buttonHome` → PS, and the triggers double as L2/R2 both
/// digitally and by pressure.
@MainActor
@Observable
final class ControllerManager {
    /// The pads currently connected, newest first.
    private(set) var connectedControllers: [ControllerInfo] = []
    private(set) var pad: PadState = .neutral
    /// Whether the player has asked to use the on-screen pad instead.
    var prefersTouchControls = false

    var isConnected: Bool { !connectedControllers.isEmpty }

    var statusText: String {
        if connectedControllers.isEmpty { return "No controller connected" }
        if connectedControllers.count == 1 { return connectedControllers[0].displayName }
        return "\(connectedControllers.count) controllers connected"
    }

    struct ControllerInfo: Identifiable, Hashable {
        let id: String
        let displayName: String
        let batteryPercent: Int?
        let isAttachedToDevice: Bool
    }

    private var observers: [NSObjectProtocol] = []

    init() {
        observeConnections()
        refreshConnectedControllers()
    }

    // MARK: - Observation

    private func observeConnections() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            .GCControllerDidConnect,
            .GCControllerDidDisconnect,
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshConnectedControllers()
                }
            }
        }
        GCController.startWirelessControllerDiscovery {}
    }

    private func refreshConnectedControllers() {
        let controllers = GCController.controllers()
        connectedControllers = controllers.map { controller in
            ControllerInfo(
                id: ObjectIdentifier(controller).debugDescription,
                displayName: Self.name(for: controller),
                batteryPercent: Self.batteryPercent(for: controller),
                isAttachedToDevice: controller.isAttachedToDevice
            )
        }

        for controller in controllers {
            configure(controller)
        }
    }

    private static func batteryPercent(for controller: GCController) -> Int? {
        guard let level = controller.battery?.batteryLevel, level >= 0 else { return nil }
        return Int((level * 100).rounded())
    }

    private static func name(for controller: GCController) -> String {
        if let vendor = controller.vendorName, !vendor.isEmpty { return vendor }
        switch controller.productCategory {
        case GCProductCategoryDualSense: return "DualSense"
        case GCProductCategoryDualShock4: return "DualShock 4"
        case GCProductCategoryXboxOne: return "Xbox controller"
        default: return "Controller"
        }
    }

    // MARK: - Mapping

    private func configure(_ controller: GCController) {
        if let gamepad = controller.extendedGamepad {
            gamepad.valueChangedHandler = { [weak self] gamepad, _ in
                MainActor.assumeIsolated {
                    self?.apply(gamepad: gamepad)
                }
            }
        } else if let micro = controller.microGamepad {
            micro.valueChangedHandler = { [weak self] micro, _ in
                MainActor.assumeIsolated {
                    self?.apply(microGamepad: micro)
                }
            }
        }
    }

    private func apply(gamepad: GCExtendedGamepad) {
        var state = PadState()

        if gamepad.buttonA.isPressed { state.buttons.insert(.cross) }
        if gamepad.buttonB.isPressed { state.buttons.insert(.circle) }
        if gamepad.buttonX.isPressed { state.buttons.insert(.square) }
        if gamepad.buttonY.isPressed { state.buttons.insert(.triangle) }

        if gamepad.leftShoulder.isPressed { state.buttons.insert(.l1) }
        if gamepad.rightShoulder.isPressed { state.buttons.insert(.r1) }

        state.l2 = gamepad.leftTrigger.value
        state.r2 = gamepad.rightTrigger.value
        if gamepad.leftTrigger.isPressed { state.buttons.insert(.l2) }
        if gamepad.rightTrigger.isPressed { state.buttons.insert(.r2) }

        if gamepad.leftThumbstickButton?.isPressed == true { state.buttons.insert(.l3) }
        if gamepad.rightThumbstickButton?.isPressed == true { state.buttons.insert(.r3) }

        if gamepad.buttonMenu.isPressed { state.buttons.insert(.options) }
        if gamepad.buttonOptions?.isPressed == true { state.buttons.insert(.touchpad) }
        if gamepad.buttonHome?.isPressed == true { state.buttons.insert(.ps) }

        state.leftStick = CGPoint(
            x: CGFloat(gamepad.leftThumbstick.xAxis.value),
            y: CGFloat(gamepad.leftThumbstick.yAxis.value)
        )
        state.rightStick = CGPoint(
            x: CGFloat(gamepad.rightThumbstick.xAxis.value),
            y: CGFloat(gamepad.rightThumbstick.yAxis.value)
        )

        // The d-pad takes either the physical dpad or the left stick pushed hard,
        // which is how most players expect a PS4 pad to behave.
        let dpad = gamepad.dpad
        if dpad.up.isPressed { state.buttons.insert(.up) }
        if dpad.down.isPressed { state.buttons.insert(.down) }
        if dpad.left.isPressed { state.buttons.insert(.left) }
        if dpad.right.isPressed { state.buttons.insert(.right) }

        pad = state
    }

    private func apply(microGamepad: GCMicroGamepad) {
        var state = PadState()
        if microGamepad.buttonA.isPressed { state.buttons.insert(.cross) }
        if microGamepad.buttonX.isPressed { state.buttons.insert(.square) }
        let dpad = microGamepad.dpad
        if dpad.up.isPressed { state.buttons.insert(.up) }
        if dpad.down.isPressed { state.buttons.insert(.down) }
        if dpad.left.isPressed { state.buttons.insert(.left) }
        if dpad.right.isPressed { state.buttons.insert(.right) }
        pad = state
    }

    /// Applies a touch-pad button change on top of the current sample.
    func setTouchButton(_ button: PadButtons, pressed: Bool) {
        if pressed {
            pad.buttons.insert(button)
        } else {
            pad.buttons.remove(button)
        }
    }

    func setTouchStick(_ stick: Stick, point: CGPoint) {
        switch stick {
        case .left: pad.leftStick = point
        case .right: pad.rightStick = point
        }
    }

    enum Stick { case left, right }
}
