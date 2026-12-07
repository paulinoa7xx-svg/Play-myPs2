import Combine
import CoreHaptics
import GameController
import SwiftUI
import UIKit

/// Navigation events produced by any connected game controller while a menu is on screen.
enum NavEvent {
	case up, down, left, right
	case confirm, back, secondary, menu
}

/// Keeps track of game controllers, starts wireless discovery as soon as the app opens,
/// shows a toast when one connects and turns its input into menu navigation.
final class ControllerManager: ObservableObject {
	static let shared = ControllerManager()

	@Published private(set) var controllers: [GCController] = []
	@Published var toast: String?
	/// True while a SwiftUI menu inside the emulator (pause menu) wants controller input.
	var menuActive = false

	let events = PassthroughSubject<NavEvent, Never>()

	private var observers: [NSObjectProtocol] = []
	private var lastDirection: NavEvent?
	private var toastWork: DispatchWorkItem?
	private var hapticEngines: [ObjectIdentifier: CHHapticEngine] = [:]

	private init() {}

	func start() {
		guard observers.isEmpty else { return }
		let center = NotificationCenter.default
		observers.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
			guard let self, let controller = note.object as? GCController else { return }
			self.attach(controller)
			self.refresh()
			self.showToast("\(Self.displayName(for: controller)) conectado")
			self.pulse(controller)
		})
		observers.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
			guard let self, let controller = note.object as? GCController else { return }
			self.hapticEngines[ObjectIdentifier(controller)] = nil
			self.refresh()
			self.showToast("\(Self.displayName(for: controller)) desconectado")
		})
		observers.append(center.addObserver(forName: .GCControllerDidBecomeCurrent, object: nil, queue: .main) { [weak self] _ in
			self?.refresh()
		})
		// Controllers paired before launch are already in the list: wire them up right away.
		GCController.controllers().forEach(attach)
		refresh()
		startDiscovery()
	}

	/// Lets controllers that were just put in pairing mode connect without leaving the app.
	func startDiscovery() {
		GCController.startWirelessControllerDiscovery(completionHandler: nil)
	}

	var current: GCController? {
		GCController.current ?? controllers.first
	}

	private func refresh() {
		controllers = GCController.controllers().filter { $0.extendedGamepad != nil || $0.microGamepad != nil }
	}

	private var navigationEnabled: Bool {
		!PlayBridge.isEmulatorRunning() || menuActive
	}

	private func send(_ event: NavEvent) {
		guard navigationEnabled else { return }
		DispatchQueue.main.async { self.events.send(event) }
	}

	private func attach(_ controller: GCController) {
		guard let pad = controller.extendedGamepad else { return }
		// Element handlers leave the gamepad-level valueChangedHandler free for the emulator.
		pad.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in if pressed { self?.send(.confirm) } }
		pad.buttonB.pressedChangedHandler = { [weak self] _, _, pressed in if pressed { self?.send(.back) } }
		pad.buttonY.pressedChangedHandler = { [weak self] _, _, pressed in if pressed { self?.send(.secondary) } }
		pad.buttonMenu.pressedChangedHandler = { [weak self] _, _, pressed in if pressed { self?.send(.menu) } }
		pad.dpad.valueChangedHandler = { [weak self] dpad, _, _ in self?.handleDirection(x: dpad.xAxis.value, y: dpad.yAxis.value) }
		pad.leftThumbstick.valueChangedHandler = { [weak self] stick, _, _ in self?.handleDirection(x: stick.xAxis.value, y: stick.yAxis.value) }
	}

	private func handleDirection(x: Float, y: Float) {
		let threshold: Float = 0.5
		var direction: NavEvent?
		if abs(x) > abs(y) {
			if x > threshold { direction = .right } else if x < -threshold { direction = .left }
		} else {
			if y > threshold { direction = .up } else if y < -threshold { direction = .down }
		}
		if direction != lastDirection {
			lastDirection = direction
			if let direction { send(direction) }
		}
	}

	private func showToast(_ text: String) {
		toastWork?.cancel()
		withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { toast = text }
		let work = DispatchWorkItem { [weak self] in
			withAnimation(.easeInOut) { self?.toast = nil }
		}
		toastWork = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
	}

	/// Short rumble so the player feels the controller is ready.
	private func pulse(_ controller: GCController) {
		guard let haptics = controller.haptics,
		      let engine = haptics.createEngine(withLocality: .default) else { return }
		hapticEngines[ObjectIdentifier(controller)] = engine
		do {
			try engine.start()
			let event = CHHapticEvent(eventType: .hapticContinuous,
			                          parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.8)],
			                          relativeTime: 0, duration: 0.18)
			let player = try engine.makePlayer(with: CHHapticPattern(events: [event], parameters: []))
			try player.start(atTime: 0)
		} catch {
			// Controller without rumble support: nothing to do.
		}
	}

	static func displayName(for controller: GCController) -> String {
		let category = controller.productCategory
		if category.localizedCaseInsensitiveContains("xbox") { return "Controle Xbox" }
		if category.localizedCaseInsensitiveContains("dualsense") { return "DualSense" }
		if category.localizedCaseInsensitiveContains("dualshock") { return "DualShock 4" }
		return controller.vendorName ?? "Controle"
	}

	static func symbol(for controller: GCController) -> String {
		let category = controller.productCategory.lowercased()
		if category.contains("xbox") { return "xbox.logo" }
		if category.contains("dual") { return "playstation.logo" }
		return "gamecontroller.fill"
	}
}

/// Floating banner shown when a controller connects or disconnects.
struct ControllerToast: View {
	@ObservedObject var manager = ControllerManager.shared

	var body: some View {
		VStack {
			if let toast = manager.toast {
				HStack(spacing: 10) {
					Image(systemName: "gamecontroller.fill")
					Text(toast).font(.subheadline.weight(.semibold))
				}
				.padding(.horizontal, 18)
				.padding(.vertical, 10)
				.glassCard(cornerRadius: 22)
				.transition(.move(edge: .top).combined(with: .opacity))
				.padding(.top, 8)
			}
			Spacer()
		}
		.allowsHitTesting(false)
	}
}
