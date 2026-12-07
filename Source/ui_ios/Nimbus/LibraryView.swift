import SwiftUI

struct LibraryView: View {
	@StateObject private var store = LibraryStore()
	@ObservedObject private var controllers = ControllerManager.shared
	@State private var focusedIndex: Int?
	@State private var columns = 3
	@State private var showImporter = false
	@State private var showSettings = false
	@State private var showControllers = false
	@State private var detailGame: GameItem?
	@State private var jitWarningGame: GameItem?

	private let spacing: CGFloat = 16

	var body: some View {
		NavigationStack {
			ZStack {
				Theme.background.ignoresSafeArea()
				if store.games.isEmpty && !store.isBusy {
					EmptyLibraryView(onImport: { showImporter = true }, onScan: { store.rescan(fullDevice: true) })
				} else {
					content
				}
				if store.isBusy { busyOverlay }
			}
			.navigationTitle("Nimbus")
			.toolbar { toolbar }
			.searchable(text: $store.search, prompt: "Buscar jogo ou ID do disco")
		}
		.preferredColorScheme(.dark)
		.tint(Theme.accent)
		.overlay { ControllerToast() }
		.fileImporter(isPresented: $showImporter, allowedContentTypes: LibraryStore.importTypes, allowsMultipleSelection: true) { result in
			if case let .success(urls) = result { store.importFiles(urls) }
		}
		.sheet(item: $detailGame) { game in
			GameDetailView(game: game, store: store, onPlay: { launch(game) })
		}
		.sheet(isPresented: $showSettings) {
			SettingsView(onFullScan: { store.rescan(fullDevice: true) })
		}
		.sheet(isPresented: $showControllers) { ControllersView() }
		.alert("JIT não está ativo", isPresented: Binding(get: { jitWarningGame != nil }, set: { if !$0 { jitWarningGame = nil } })) {
			Button("Jogar mesmo assim") { if let game = jitWarningGame { PlayBridge.launchGame(atPath: game.id, from: topController()) } }
			Button("Cancelar", role: .cancel) {}
		} message: {
			Text("Sem JIT o emulador fecha ao abrir o jogo. Ative o JIT com StikDebug, SideStore ou AltServer e tente de novo.")
		}
		.alert("Erro", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
			Button("OK", role: .cancel) {}
		} message: {
			Text(store.errorMessage ?? "")
		}
		.onAppear {
			PlayBridge.startJitService()
			store.rescan()
		}
		.onReceive(controllers.events) { handle($0) }
	}

	// MARK: Content

	private var content: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 28) {
				if store.search.isEmpty, let hero = store.recent.first {
					HeroCard(game: hero, onPlay: { launch(hero) }, onDetails: { detailGame = hero })
				}
				if store.search.isEmpty && store.recent.count > 1 {
					shelf("Jogados recentemente", games: Array(store.recent.dropFirst()))
				}
				if store.search.isEmpty && !store.favoriteGames.isEmpty {
					shelf("Favoritos", games: store.favoriteGames)
				}
				allGames
			}
			.padding(.horizontal)
			.padding(.bottom, 32)
		}
		.refreshable { store.rescan() }
	}

	private func shelf(_ title: String, games: [GameItem]) -> some View {
		VStack(alignment: .leading, spacing: 12) {
			Text(title).font(.title3.bold()).foregroundStyle(.white)
			ScrollView(.horizontal, showsIndicators: false) {
				LazyHStack(spacing: spacing) {
					ForEach(games) { game in
						GameCard(game: game, isFavorite: store.isFavorite(game), isFocused: false)
							.frame(width: 120)
							.onTapGesture { launch(game) }
							.contextMenu { menu(for: game) }
					}
				}
			}
		}
	}

	private var allGames: some View {
		let list = store.filtered
		return VStack(alignment: .leading, spacing: 12) {
			HStack {
				Text("Biblioteca").font(.title3.bold()).foregroundStyle(.white)
				Text("\(list.count)").font(.subheadline).foregroundStyle(Theme.textSecondary)
				Spacer()
				Picker("Ordem", selection: $store.sort) {
					ForEach(LibrarySort.allCases) { Text($0.rawValue).tag($0) }
				}
				.pickerStyle(.segmented)
				.frame(width: 170)
			}
			GeometryReader { proxy in
				Color.clear.onAppear { updateColumns(width: proxy.size.width) }
					.onChange(of: proxy.size.width) { updateColumns(width: $0) }
			}
			.frame(height: 0)
			LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: columns), spacing: 20) {
				ForEach(Array(list.enumerated()), id: \.element.id) { index, game in
					GameCard(game: game, isFavorite: store.isFavorite(game), isFocused: focusedIndex == index)
						.onTapGesture { launch(game) }
						.contextMenu { menu(for: game) }
				}
			}
		}
	}

	@ViewBuilder
	private func menu(for game: GameItem) -> some View {
		Button { launch(game) } label: { Label("Jogar", systemImage: "play.fill") }
		Button { store.toggleFavorite(game) } label: {
			Label(store.isFavorite(game) ? "Remover dos favoritos" : "Favoritar", systemImage: store.isFavorite(game) ? "star.slash" : "star")
		}
		Button { detailGame = game } label: { Label("Detalhes", systemImage: "info.circle") }
	}

	@ToolbarContentBuilder
	private var toolbar: some ToolbarContent {
		ToolbarItem(placement: .navigationBarLeading) {
			Button { showControllers = true } label: {
				Image(systemName: controllers.controllers.isEmpty ? "gamecontroller" : "gamecontroller.fill")
			}
			.accessibilityLabel("Controles")
		}
		ToolbarItemGroup(placement: .navigationBarTrailing) {
			Button { showImporter = true } label: { Image(systemName: "plus") }
				.accessibilityLabel("Importar jogos")
			Button { showSettings = true } label: { Image(systemName: "gearshape") }
				.accessibilityLabel("Configurações")
		}
	}

	private var busyOverlay: some View {
		VStack(spacing: 12) {
			ProgressView().controlSize(.large)
			Text(store.busyMessage).font(.subheadline).foregroundStyle(.white)
		}
		.padding(28)
		.glassCard()
	}

	// MARK: Actions

	private func updateColumns(width: CGFloat) {
		let minCard: CGFloat = 110
		columns = max(2, Int((width + spacing) / (minCard + spacing)))
	}

	private func launch(_ game: GameItem) {
		if detailGame != nil || showSettings || showControllers {
			// Close any open sheet first, then start the game.
			detailGame = nil
			showSettings = false
			showControllers = false
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { launch(game) }
			return
		}
		if PlayBridge.isJitAvailable() {
			PlayBridge.launchGame(atPath: game.id, from: topController())
			// Refresh "last played" once the emulator is on screen.
			DispatchQueue.main.asyncAfter(deadline: .now() + 1) { store.reload() }
		} else {
			jitWarningGame = game
		}
	}

	private func handle(_ event: NavEvent) {
		guard detailGame == nil, !showSettings, !showControllers, !showImporter else {
			if event == .back { detailGame = nil; showSettings = false; showControllers = false }
			return
		}
		let list = store.filtered
		guard !list.isEmpty else { return }
		guard let index = focusedIndex else { focusedIndex = 0; return }
		switch event {
		case .left: focusedIndex = max(0, index - 1)
		case .right: focusedIndex = min(list.count - 1, index + 1)
		case .up: focusedIndex = max(0, index - columns)
		case .down: focusedIndex = min(list.count - 1, index + columns)
		case .confirm: launch(list[index])
		case .secondary: store.toggleFavorite(list[index])
		case .menu: showSettings = true
		case .back: focusedIndex = nil
		}
	}
}

func topController() -> UIViewController {
	let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
	var controller = scene?.windows.first { $0.isKeyWindow }?.rootViewController ?? UIViewController()
	while let presented = controller.presentedViewController { controller = presented }
	return controller
}

struct HeroCard: View {
	let game: GameItem
	let onPlay: () -> Void
	let onDetails: () -> Void

	var body: some View {
		HStack(spacing: 16) {
			CoverImage(game: game).frame(width: 110)
			VStack(alignment: .leading, spacing: 8) {
				Text("CONTINUAR").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
				Text(game.title).font(.title2.bold()).foregroundStyle(.white).lineLimit(2)
				if let date = game.lastPlayed {
					Text("Jogado \(date.formatted(.relative(presentation: .named)))")
						.font(.footnote).foregroundStyle(Theme.textSecondary)
				}
				Spacer(minLength: 0)
				HStack {
					Button(action: onPlay) { Label("Jogar", systemImage: "play.fill") }
						.buttonStyle(PrimaryButtonStyle())
					Button(action: onDetails) { Image(systemName: "info.circle").font(.title2) }
						.foregroundStyle(.white.opacity(0.8))
				}
			}
			Spacer(minLength: 0)
		}
		.padding(16)
		.frame(maxHeight: 190)
		.background(
			ZStack {
				CoverImage(game: game).blur(radius: 40).opacity(0.5)
				Theme.card
			}
			.clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
		)
		.overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.cardStroke))
	}
}

struct EmptyLibraryView: View {
	let onImport: () -> Void
	let onScan: () -> Void

	var body: some View {
		VStack(spacing: 18) {
			Image(systemName: "opticaldisc")
				.font(.system(size: 64, weight: .thin))
				.foregroundStyle(Theme.accent)
			Text("Sua biblioteca está vazia").font(.title2.bold()).foregroundStyle(.white)
			Text("Importe as imagens dos seus discos (ISO, CHD, CSO, BIN/CUE) ou coloque-as na pasta do Nimbus no app Arquivos.")
				.multilineTextAlignment(.center)
				.foregroundStyle(Theme.textSecondary)
				.padding(.horizontal, 32)
			Button(action: onImport) { Label("Importar jogos", systemImage: "plus") }
				.buttonStyle(PrimaryButtonStyle())
			Button("Procurar no aparelho", action: onScan)
				.foregroundStyle(Theme.accent)
		}
	}
}
