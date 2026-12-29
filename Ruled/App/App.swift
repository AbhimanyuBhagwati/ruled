import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        self.window = window
        window.backgroundColor = UIColor(hex: 0xF6EDD8)
        do {
            guard let paper = Bundle.main.url(forResource: "paper", withExtension: "tile") else { throw InkEngine.Trouble(description: "The paper is missing.") }
            // A page is as large as the glass of this iPad, so that the distances on it are those of real paper.
            let glass = scene.screen.bounds.size
            let page = SIMD2(Float(min(glass.width, glass.height)), Float(max(glass.width, glass.height)))
            let shelf = ShelfController(library: Library(root: Self.root(), pageSize: page), engine: try InkEngine(paper: paper))
            window.rootViewController = shelf
            window.makeKeyAndVisible()
        } catch {
            let sorry = UIViewController(), words = UILabel()
            words.text = "Ruled cannot draw on this iPad.\n\(error)"
            words.numberOfLines = 0
            words.textAlignment = .center
            words.frame = sorry.view.bounds.insetBy(dx: 60, dy: 60)
            words.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            sorry.view.addSubview(words)
            window.rootViewController = sorry
            window.makeKeyAndVisible()
        }
    }

    /// The notes lie where the Files app shows them. A test run (`-notes NAME`) has a place of its own and never touches them.
    private static func root() -> URL {
        guard let name = UserDefaults.standard.string(forKey: "notes") else { return URL.documentsDirectory }
        return URL.cachesDirectory.appendingPathComponent("test-\(name)", isDirectory: true)
    }
}
