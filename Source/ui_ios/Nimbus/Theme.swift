import SwiftUI

enum Theme {
	static let background = LinearGradient(
		colors: [Color(red: 0.05, green: 0.05, blue: 0.12), Color(red: 0.10, green: 0.07, blue: 0.22)],
		startPoint: .top, endPoint: .bottom)
	static let accent = Color(red: 0.49, green: 0.42, blue: 1.0)
	static let accentSoft = Color(red: 0.49, green: 0.42, blue: 1.0).opacity(0.18)
	static let card = Color.white.opacity(0.06)
	static let cardStroke = Color.white.opacity(0.10)
	static let textSecondary = Color.white.opacity(0.62)
	static let coverAspect: CGFloat = 0.71 // PS2 DVD case
}

struct GlassCard: ViewModifier {
	var cornerRadius: CGFloat = 18
	func body(content: Content) -> some View {
		content
			.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
			.overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Theme.cardStroke, lineWidth: 1))
	}
}

extension View {
	func glassCard(cornerRadius: CGFloat = 18) -> some View {
		modifier(GlassCard(cornerRadius: cornerRadius))
	}
}

struct PrimaryButtonStyle: ButtonStyle {
	func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.font(.headline)
			.padding(.horizontal, 20)
			.padding(.vertical, 12)
			.background(Theme.accent.opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
			.foregroundStyle(.white)
			.scaleEffect(configuration.isPressed ? 0.97 : 1)
			.animation(.easeOut(duration: 0.12), value: configuration.isPressed)
	}
}
