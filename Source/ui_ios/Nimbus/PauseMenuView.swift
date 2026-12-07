import SwiftUI

/// In-game menu, shown over the paused game (Menu button on screen or the Xbox button on the controller).
struct PauseMenuView: View {
	let title: String
	let occupiedSlots: Set<Int>
	let handler: (PlayPauseAction, Int) -> Void

	@ObservedObject private var controllers = ControllerManager.shared
	@State private var mode: Mode = .main
	@State private var focus = 0
	@State private var showSettings = false

	enum Mode { case main, save, load }

	private static let slotCount = 10

	private struct Item {
		let title: String
		let icon: String
		let role: ButtonRole?
		let action: () -> Void
	}

	private var items: [Item] {
		[
			Item(title: "Continuar", icon: "play.fill", role: nil) { handler(.resume, 0) },
			Item(title: "Salvar estado", icon: "square.and.arrow.down", role: nil) { mode = .save; focus = 0 },
			Item(title: "Carregar estado", icon: "clock.arrow.circlepath", role: nil) { mode = .load; focus = firstOccupied },
			Item(title: "Configurações", icon: "gearshape", role: nil) { showSettings = true },
			Item(title: "Reiniciar jogo", icon: "arrow.counterclockwise", role: nil) { handler(.reset, 0) },
			Item(title: "Sair do jogo", icon: "xmark", role: .destructive) { handler(.exit, 0) },
		]
	}

	private var firstOccupied: Int { occupiedSlots.min() ?? 0 }

	var body: some View {
		ZStack {
			Color.black.opacity(0.55).ignoresSafeArea()
				.onTapGesture { if mode == .main { handler(.resume, 0) } else { mode = .main } }
			VStack(spacing: 16) {
				Text(mode == .main ? title : (mode == .save ? "Salvar em qual slot?" : "Carregar qual slot?"))
					.font(.title3.bold())
					.lineLimit(1)
					.foregroundStyle(.white)
				if mode == .main { mainMenu } else { slots }
			}
			.padding(22)
			.frame(maxWidth: 420)
			.glassCard(cornerRadius: 26)
			.padding()
		}
		.preferredColorScheme(.dark)
		.onAppear { controllers.menuActive = true }
		.onDisappear { controllers.menuActive = false }
		.onReceive(controllers.events) { handle($0) }
		.sheet(isPresented: $showSettings) { SettingsView() }
	}

	private var mainMenu: some View {
		VStack(spacing: 6) {
			ForEach(Array(items.enumerated()), id: \.offset) { index, item in
				Button(role: item.role, action: item.action) {
					HStack {
						Image(systemName: item.icon).frame(width: 24)
						Text(item.title)
						Spacer()
					}
					.font(.headline)
					.padding(.horizontal, 16)
					.padding(.vertical, 12)
					.background(focus == index ? Theme.accent.opacity(0.35) : Color.white.opacity(0.05),
					            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
				}
				.foregroundStyle(item.role == .destructive ? Color.red : Color.white)
			}
		}
	}

	private var slots: some View {
		VStack(spacing: 14) {
			LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
				ForEach(0 ..< Self.slotCount, id: \.self) { slot in
					let occupied = occupiedSlots.contains(slot)
					let enabled = mode == .save || occupied
					Button { choose(slot) } label: {
						VStack(spacing: 4) {
							Text("\(slot + 1)").font(.title3.bold())
							Image(systemName: occupied ? "checkmark.circle.fill" : "circle.dashed").font(.caption)
						}
						.frame(maxWidth: .infinity, minHeight: 58)
						.background(focus == slot ? Theme.accent.opacity(0.45) : Color.white.opacity(occupied ? 0.12 : 0.05),
						            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
					}
					.disabled(!enabled)
					.foregroundStyle(enabled ? Color.white : Color.white.opacity(0.3))
				}
			}
			Button("Voltar") { mode = .main; focus = 0 }
				.foregroundStyle(Theme.accent)
		}
	}

	private func choose(_ slot: Int) {
		if mode == .save {
			handler(.saveState, slot)
		} else if occupiedSlots.contains(slot) {
			handler(.loadState, slot)
		}
	}

	private func handle(_ event: NavEvent) {
		guard !showSettings else { return }
		switch mode {
		case .main:
			switch event {
			case .up: focus = (focus - 1 + items.count) % items.count
			case .down: focus = (focus + 1) % items.count
			case .confirm: items[focus].action()
			case .back, .menu: handler(.resume, 0)
			default: break
			}
		case .save, .load:
			switch event {
			case .left: focus = max(0, focus - 1)
			case .right: focus = min(Self.slotCount - 1, focus + 1)
			case .up: focus = max(0, focus - 5)
			case .down: focus = min(Self.slotCount - 1, focus + 5)
			case .confirm: choose(focus)
			case .back: mode = .main; focus = 0
			default: break
			}
		}
	}
}
