import Flutter

/// The links the system opens the app with, held until Dart takes them.
@MainActor
final class OpenedLinks: NSObject, LinksApi, @preconcurrency FlutterSceneLifeCycleDelegate {
  private let listener: LinksListener
  private var held: [String] = []
  private var taken = false

  init(listener: LinksListener) {
    self.listener = listener
  }

  nonisolated func take() -> [String] {
    MainActor.assumeIsolated {
      taken = true
      defer { held = [] }
      return held
    }
  }

  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    receive(connectionOptions?.urlContexts ?? [])
  }

  func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) -> Bool {
    receive(contexts)
  }

  private func receive(_ contexts: Set<UIOpenURLContext>) -> Bool {
    contexts.forEach { deliver($0.url.absoluteString) }
    return !contexts.isEmpty
  }

  private func deliver(_ link: String) {
    guard taken else {
      held.append(link)
      return
    }
    Task {
      do {
        try await listener.opened(link: link)
      } catch {
        held.append(link)
      }
    }
  }
}
