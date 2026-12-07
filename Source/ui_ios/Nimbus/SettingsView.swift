import SwiftUI

/// Reads and writes one emulator preference through the bridge.
@propertyWrapper
struct BridgeBool: DynamicProperty {
	@State private var value: Bool
	let setting: PlaySetting
	init(_ setting: PlaySetting) {
		self.setting = setting
		_value = State(initialValue: PlayBridge.bool(for: setting))
	}
	var wrappedValue: Bool {
		get { value }
		nonmutating set { value = newValue; PlayBridge.setBool(newValue, for: setting) }
	}
	var projectedValue: Binding<Bool> {
		Binding(get: { wrappedValue }, set: { wrappedValue = $0 })
	}
}

@propertyWrapper
struct BridgeInt: DynamicProperty {
	@State private var value: Int
	let setting: PlaySetting
	init(_ setting: PlaySetting) {
		self.setting = setting
		_value = State(initialValue: PlayBridge.int(for: setting))
	}
	var wrappedValue: Int {
		get { value }
		nonmutating set { value = newValue; PlayBridge.setInt(newValue, for: setting) }
	}
	var projectedValue: Binding<Int> {
		Binding(get: { wrappedValue }, set: { wrappedValue = $0 })
	}
}

struct SettingsView: View {
	private let onFullScan: (() -> Void)?
	private let onClose: (() -> Void)?

	init(onFullScan: (() -> Void)? = nil, onClose: (() -> Void)? = nil) {
		self.onFullScan = onFullScan
		self.onClose = onClose
	}
	@Environment(\.dismiss) private var dismiss

	@BridgeInt(.gsHandler) private var renderer
	@BridgeInt(.resolutionFactor) private var resolution
	@BridgeBool(.widescreen) private var widescreen
	@BridgeBool(.forceBilinear) private var bilinear
	@BridgeBool(.audioEnabled) private var audio
	@BridgeBool(.showVirtualPad) private var showPad
	@BridgeInt(.virtualPadOpacity) private var padOpacity
	@BridgeBool(.hideVirtualPadWithController) private var hidePadWithController
	@BridgeBool(.virtualPadHaptics) private var padHaptics
	@BridgeBool(.showFps) private var showFps
	@BridgeBool(.altServerJit) private var altServerJit
	@BridgeBool(.tvMode) private var tvMode

	var body: some View {
		NavigationStack {
			Form {
				Section {
					if PlayBridge.isVulkanAvailable() {
						Picker("Renderizador", selection: $renderer) {
							Text("OpenGL").tag(0)
							Text("Vulkan (Metal)").tag(1)
						}
					}
					Picker("Resolução", selection: $resolution) {
						Text("Nativa (1x)").tag(1)
						Text("2x").tag(2)
						Text("4x").tag(4)
						Text("8x").tag(8)
					}
					Toggle("Tela widescreen (16:9)", isOn: $widescreen)
					Toggle("Forçar filtro bilinear", isOn: $bilinear)
				} header: {
					Text("Vídeo")
				} footer: {
					Text("Resoluções altas deixam a imagem mais nítida, mas pesam no aparelho. Comece em 2x.")
				}

				Section {
					Toggle("Modo TV", isOn: $tvMode)
				} header: {
					Text("TV")
				} footer: {
					Text("Com a TV ligada pelo hub USB-C/HDMI ou AirPlay, o jogo ocupa a TV em tela cheia e o iPhone vira controle. Dá para conectar no meio do jogo. Ative o \"Modo jogo\" da sua TV para reduzir o atraso.")
				}

				Section("Áudio") {
					Toggle("Som ligado", isOn: $audio)
				}

				Section {
					Toggle("Mostrar controle na tela", isOn: $showPad)
					VStack(alignment: .leading) {
						Text("Opacidade: \(padOpacity)%")
						Slider(value: Binding(get: { Double(padOpacity) }, set: { padOpacity = Int($0) }), in: 10...100, step: 5)
					}
					Toggle("Esconder com controle físico", isOn: $hidePadWithController)
					Toggle("Vibrar ao tocar", isOn: $padHaptics)
				} header: {
					Text("Controle na tela")
				}

				Section("Controles físicos") {
					NavigationLink { ControllersView(embedded: true) } label: {
						Label("Controles conectados", systemImage: "gamecontroller")
					}
				}

				Section {
					Toggle("Mostrar FPS", isOn: $showFps)
					Toggle("Ativar JIT pelo AltServer", isOn: $altServerJit)
					LabeledContent("Status do JIT") {
						Text(PlayBridge.isJitAvailable() ? "Ativo" : "Inativo")
							.foregroundStyle(PlayBridge.isJitAvailable() ? Color.green : Color.orange)
					}
				} header: {
					Text("Desempenho")
				} footer: {
					Text("O JIT é obrigatório para rodar jogos. Ative com StikDebug, SideStore ou AltServer antes de abrir o Nimbus.")
				}

				if let onFullScan {
					Section("Biblioteca") {
						Button {
							dismiss()
							onFullScan()
						} label: {
							Label("Procurar jogos em todo o aparelho", systemImage: "magnifyingglass")
						}
					}
				}

				Section("Sobre") {
					LabeledContent("Versão", value: PlayBridge.versionString())
					Text("Nimbus usa o núcleo de emulação do Play! (licença BSD), de Jean-Philip Desjardins e colaboradores.")
						.font(.footnote)
						.foregroundStyle(.secondary)
				}
			}
			.navigationTitle("Configurações")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button("OK") { dismiss() }
				}
			}
		}
		.preferredColorScheme(.dark)
		.tint(Theme.accent)
		.onDisappear {
			PlayBridge.saveSettings()
			onClose?()
		}
	}
}
