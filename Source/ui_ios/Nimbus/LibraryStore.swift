import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct GameItem: Identifiable, Hashable {
	let id: String // file path
	let title: String
	let discId: String
	let coverURL: URL?
	let overview: String
	let lastPlayed: Date?
	let isHomebrew: Bool

	init(_ game: PlayGame) {
		id = game.path
		title = game.title
		discId = game.discId
		coverURL = game.coverUrl.isEmpty ? nil : URL(string: game.coverUrl)
		overview = game.overview
		lastPlayed = game.lastPlayed
		isHomebrew = game.isHomebrew
	}

	var fileName: String { (id as NSString).lastPathComponent }
}

enum LibrarySort: String, CaseIterable, Identifiable {
	case recent = "Recentes"
	case title = "A–Z"
	var id: String { rawValue }
}

@MainActor
final class LibraryStore: ObservableObject {
	@Published private(set) var games: [GameItem] = []
	@Published var favorites: Set<String> = []
	@Published var isBusy = false
	@Published var busyMessage = ""
	@Published var search = ""
	@Published var sort: LibrarySort = .recent
	@Published var errorMessage: String?

	private let favoritesKey = "nimbus.favorites"

	init() {
		favorites = Set(UserDefaults.standard.stringArray(forKey: favoritesKey) ?? [])
		games = PlayBridge.games().map(GameItem.init)
	}

	static let gameFileExtensions = ["iso", "bin", "cue", "chd", "cso", "zso", "isz", "elf", "mds", "nrg", "img"]

	static var importTypes: [UTType] {
		let specific = gameFileExtensions.compactMap { UTType(filenameExtension: $0) }
		return specific + [.data]
	}

	var filtered: [GameItem] {
		var list = games
		let query = search.trimmingCharacters(in: .whitespaces)
		if !query.isEmpty {
			list = list.filter { $0.title.localizedCaseInsensitiveContains(query) || $0.discId.localizedCaseInsensitiveContains(query) }
		}
		switch sort {
		case .recent:
			list.sort { ($0.lastPlayed ?? .distantPast, $1.title) > ($1.lastPlayed ?? .distantPast, $0.title) }
		case .title:
			list.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
		}
		return list
	}

	var recent: [GameItem] {
		games.filter { $0.lastPlayed != nil }
			.sorted { $0.lastPlayed! > $1.lastPlayed! }
			.prefix(8)
			.map { $0 }
	}

	var favoriteGames: [GameItem] {
		games.filter { favorites.contains($0.id) }.sorted { $0.title < $1.title }
	}

	func isFavorite(_ game: GameItem) -> Bool { favorites.contains(game.id) }

	func toggleFavorite(_ game: GameItem) {
		if favorites.contains(game.id) { favorites.remove(game.id) } else { favorites.insert(game.id) }
		UserDefaults.standard.set(Array(favorites), forKey: favoritesKey)
	}

	func reload() {
		games = PlayBridge.games().map(GameItem.init)
	}

	func rescan(fullDevice: Bool = false) {
		guard !isBusy else { return }
		isBusy = true
		busyMessage = "Atualizando biblioteca…"
		PlayBridge.rescan(withFullDeviceScan: fullDevice, progress: { [weak self] message in
			self?.busyMessage = message
		}, completion: { [weak self] in
			self?.isBusy = false
			self?.reload()
		})
	}

	func remove(_ game: GameItem, deleteFile: Bool) {
		PlayBridge.removeGame(atPath: game.id)
		if deleteFile {
			try? FileManager.default.removeItem(atPath: game.id)
		}
		favorites.remove(game.id)
		reload()
	}

	/// Copies the picked files into the app's Documents/Jogos folder and adds them to the library.
	func importFiles(_ urls: [URL]) {
		guard !urls.isEmpty else { return }
		isBusy = true
		busyMessage = "Importando \(urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) arquivos")…"
		let destinationDir = URL(fileURLWithPath: PlayBridge.gamesDirectory())
		Task.detached(priority: .userInitiated) {
			var failures: [String] = []
			for url in urls {
				let scoped = url.startAccessingSecurityScopedResource()
				defer { if scoped { url.stopAccessingSecurityScopedResource() } }
				let destination = destinationDir.appendingPathComponent(url.lastPathComponent)
				do {
					if FileManager.default.fileExists(atPath: destination.path) {
						try FileManager.default.removeItem(at: destination)
					}
					try FileManager.default.copyItem(at: url, to: destination)
					PlayBridge.registerGame(atPath: destination.path)
				} catch {
					failures.append(url.lastPathComponent)
				}
			}
			await MainActor.run {
				self.isBusy = false
				if !failures.isEmpty {
					self.errorMessage = "Não foi possível importar: \(failures.joined(separator: ", "))"
				}
				self.rescan()
			}
		}
	}
}
