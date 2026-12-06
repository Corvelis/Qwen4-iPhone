import Flutter
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene,
          let appDelegate = UIApplication.shared.delegate as? AppDelegate else { return }

    let engine = appDelegate.flutterEngine
    let sceneWindow = UIWindow(windowScene: windowScene)
    sceneWindow.rootViewController = engine.viewController
      ?? FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    window = sceneWindow
    // Flutter 3.32 also uses the app delegate's window to find the controller.
    appDelegate.window = sceneWindow
    sceneWindow.makeKeyAndVisible()
  }

  func sceneDidDisconnect(_ scene: UIScene) {
    if let appDelegate = UIApplication.shared.delegate as? AppDelegate,
       appDelegate.window === window {
      appDelegate.window = nil
    }
    window = nil
  }
}
