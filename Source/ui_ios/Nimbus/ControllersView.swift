import GameController
import SwiftUI

struct ControllersView: View {
	var embedded = false
	@ObservedObject private var manager = ControllerManager.shared
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		if embedded {
			list
		} else {
			NavigationStack {
				list.toolbar {
					ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
				}
			}
			.preferredColorScheme(.dark)
			.tint(Theme.accent)
		}
	}

	private var list: some View {
		List {
			Section("Conectados") {
				if manager.controllers.isEmpty {
					HStack(spacing: 12) {
						ProgressView()
						Text("Procurando controles…").foregroundStyle(.secondary)
					}
				} else {
					ForEach(manager.controllers, id: \.self) { controller in
						ControllerRow(controller: controller, isCurrent: controller == manager.current)
					}
				}
			}

			Section {
				step(1, "Segure o botão Xbox até ele acender.")
				step(2, "Segure o botão de parear (em cima, perto do USB-C) até a luz piscar rápido.")
				step(3, "No iPhone, abra Ajustes › Bluetooth e toque em \"Xbox Wireless Controller\".")
				step(4, "Pronto. Das próximas vezes, é só ligar o controle: ele conecta sozinho, mesmo com o jogo aberto.")
			} header: {
				Text("Parear controle Xbox Series")
			} footer: {
				Text("Se o controle não aparecer, atualize o firmware dele pelo app Xbox Accessories num PC ou Xbox.")
			}

			Section("Botões (Xbox → PS2)") {
				mapping("A", "✕ Xis")
				mapping("B", "○ Círculo")
				mapping("X", "□ Quadrado")
				mapping("Y", "△ Triângulo")
				mapping("LB / RB", "L1 / R1")
				mapping("LT / RT", "L2 / R2")
				mapping("Analógicos (clique)", "L3 / R3")
				mapping("View ⧉", "Select")
				mapping("Menu ≡", "Start")
				mapping("Botão Xbox", "Menu de pausa")
			}
		}
		.navigationTitle("Controles")
		.navigationBarTitleDisplayMode(.inline)
		.onAppear { manager.startDiscovery() }
	}

	private func step(_ number: Int, _ text: String) -> some View {
		HStack(alignment: .top, spacing: 12) {
			Text("\(number)")
				.font(.caption.bold())
				.frame(width: 22, height: 22)
				.background(Theme.accentSoft, in: Circle())
				.foregroundStyle(Theme.accent)
			Text(text).font(.subheadline)
		}
	}

	private func mapping(_ from: String, _ to: String) -> some View {
		LabeledContent(from) { Text(to).monospacedDigit() }
	}
}

private struct ControllerRow: View {
	let controller: GCController
	let isCurrent: Bool

	var body: some View {
		HStack(spacing: 14) {
			Image(systemName: ControllerManager.symbol(for: controller))
				.font(.title2)
				.frame(width: 36)
				.foregroundStyle(Theme.accent)
			VStack(alignment: .leading, spacing: 2) {
				Text(ControllerManager.displayName(for: controller)).font(.headline)
				Text(controller.vendorName ?? controller.productCategory)
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			Spacer()
			if let battery = controller.battery {
				Label("\(Int(battery.batteryLevel * 100))%", systemImage: batterySymbol(battery))
					.font(.caption)
					.foregroundStyle(battery.batteryLevel < 0.2 ? Color.orange : Color.secondary)
			}
			if isCurrent {
				Text("Jogador 1")
					.font(.caption2.bold())
					.padding(.horizontal, 8)
					.padding(.vertical, 4)
					.background(Theme.accentSoft, in: Capsule())
					.foregroundStyle(Theme.accent)
			}
		}
		.padding(.vertical, 4)
	}

	private func batterySymbol(_ battery: GCDeviceBattery) -> String {
		if battery.batteryState == .charging { return "battery.100.bolt" }
		switch battery.batteryLevel {
		case ..<0.2: return "battery.0"
		case ..<0.5: return "battery.25"
		case ..<0.8: return "battery.50"
		default: return "battery.100"
		}
	}
}
