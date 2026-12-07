import SwiftUI

struct GameDetailView: View {
	let game: GameItem
	@ObservedObject var store: LibraryStore
	let onPlay: () -> Void
	@Environment(\.dismiss) private var dismiss
	@State private var confirmDelete = false

	var body: some View {
		NavigationStack {
			ScrollView {
				VStack(spacing: 20) {
					CoverImage(game: game)
						.frame(width: 180)
						.shadow(color: Theme.accent.opacity(0.4), radius: 24, y: 8)
						.padding(.top, 12)
					Text(game.title)
						.font(.title2.bold())
						.multilineTextAlignment(.center)
					HStack(spacing: 12) {
						Button(action: onPlay) { Label("Jogar", systemImage: "play.fill") }
							.buttonStyle(PrimaryButtonStyle())
						Button { store.toggleFavorite(game) } label: {
							Image(systemName: store.isFavorite(game) ? "star.fill" : "star")
								.font(.title3)
								.frame(width: 46, height: 46)
								.glassCard(cornerRadius: 23)
						}
						.foregroundStyle(store.isFavorite(game) ? Color.yellow : Color.white)
					}
					VStack(alignment: .leading, spacing: 12) {
						if !game.discId.isEmpty { row("ID do disco", game.discId) }
						row("Arquivo", game.fileName)
						if let date = game.lastPlayed {
							row("Última vez", date.formatted(date: .abbreviated, time: .shortened))
						}
					}
					.padding()
					.frame(maxWidth: .infinity, alignment: .leading)
					.glassCard()
					if !game.overview.isEmpty {
						Text(game.overview)
							.font(.callout)
							.foregroundStyle(Theme.textSecondary)
							.frame(maxWidth: .infinity, alignment: .leading)
					}
					Button(role: .destructive) { confirmDelete = true } label: {
						Label("Remover da biblioteca", systemImage: "trash")
					}
					.padding(.top, 8)
				}
				.padding()
			}
			.background(Theme.background.ignoresSafeArea())
			.toolbar {
				ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
			}
			.confirmationDialog("Remover \(game.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
				Button("Remover só da biblioteca") { store.remove(game, deleteFile: false); dismiss() }
				Button("Remover e apagar o arquivo", role: .destructive) { store.remove(game, deleteFile: true); dismiss() }
			}
		}
		.preferredColorScheme(.dark)
		.presentationDetents([.large])
	}

	private func row(_ label: String, _ value: String) -> some View {
		HStack(alignment: .firstTextBaseline) {
			Text(label).foregroundStyle(Theme.textSecondary)
			Spacer()
			Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
		}
		.font(.subheadline)
	}
}
