import SwiftUI
import UIKit

/// Entry point called from AppDelegate (Objective-C) through NSClassFromString("NimbusBootstrap").
@objc(NimbusBootstrap)
final class NimbusBootstrap: NSObject {
	@objc static func makeRootViewController() -> UIViewController {
		ControllerManager.shared.start()

		PlayBridge.pauseMenuFactory = { title, occupied, handler in
			let slots = Set(occupied.map(\.intValue))
			let controller = UIHostingController(rootView: PauseMenuView(title: title, occupiedSlots: slots, handler: handler))
			controller.view.backgroundColor = .clear
			controller.modalPresentationStyle = .overFullScreen
			controller.modalTransitionStyle = .crossDissolve
			return controller
		}

		PlayBridge.settingsFactory = { onClose in
			UIHostingController(rootView: SettingsView(onClose: onClose))
		}

		let root = UIHostingController(rootView: LibraryView())
		root.view.backgroundColor = .black
		return root
	}
}
