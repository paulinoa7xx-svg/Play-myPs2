import SwiftUI

struct CoverImage: View {
	let game: GameItem

	var body: some View {
		ZStack {
			LinearGradient(colors: [Theme.accent.opacity(0.55), Color(red: 0.12, green: 0.1, blue: 0.3)],
			               startPoint: .topLeading, endPoint: .bottomTrailing)
			if let url = game.coverURL {
				AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.2))) { phase in
					switch phase {
					case let .success(image):
						image.resizable().scaledToFill()
					default:
						placeholder
					}
				}
			} else {
				placeholder
			}
		}
		.aspectRatio(Theme.coverAspect, contentMode: .fit)
		.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
	}

	private var placeholder: some View {
		VStack(spacing: 8) {
			Image(systemName: game.isHomebrew ? "hammer.fill" : "opticaldisc.fill")
				.font(.system(size: 30, weight: .semibold))
			Text(game.title)
				.font(.caption.weight(.semibold))
				.multilineTextAlignment(.center)
				.lineLimit(3)
				.padding(.horizontal, 8)
		}
		.foregroundStyle(.white.opacity(0.9))
	}
}

struct GameCard: View {
	let game: GameItem
	let isFavorite: Bool
	let isFocused: Bool

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			CoverImage(game: game)
				.overlay(alignment: .topTrailing) {
					if isFavorite {
						Image(systemName: "star.fill")
							.font(.caption)
							.padding(6)
							.background(.black.opacity(0.5), in: Circle())
							.foregroundStyle(.yellow)
							.padding(6)
					}
				}
				.overlay(
					RoundedRectangle(cornerRadius: 12, style: .continuous)
						.stroke(Theme.accent, lineWidth: isFocused ? 3 : 0)
				)
				.shadow(color: isFocused ? Theme.accent.opacity(0.6) : .black.opacity(0.35), radius: isFocused ? 14 : 6, y: 4)
			Text(game.title)
				.font(.footnote.weight(.semibold))
				.lineLimit(1)
				.foregroundStyle(.white)
			if !game.discId.isEmpty {
				Text(game.discId)
					.font(.caption2.monospaced())
					.foregroundStyle(Theme.textSecondary)
			}
		}
		.scaleEffect(isFocused ? 1.05 : 1)
		.animation(.spring(response: 0.3, dampingFraction: 0.75), value: isFocused)
	}
}
