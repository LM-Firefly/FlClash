import AppIntents
import SwiftUI
import WidgetKit

@main
struct TunnelWidgets: WidgetBundle {
  var body: some Widget {
    TunnelToggle()
  }
}

struct TunnelToggle: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: TunnelControl.kind, provider: Provider()) { state in
      ControlWidgetToggle(
        "FlClash", isOn: state == .on || state == .paused, action: SetTunnelIntent()
      ) { isOn in
        let status: LocalizedStringResource =
          state == .notSetUp
          ? .notSetUp : !isOn ? .stopped : state == .paused ? .paused : .running
        Label(status, image: "FlClash").controlWidgetStatus(status)
      }
    }
    .displayName("FlClash")
  }

  struct Provider: ControlValueProvider {
    let previewValue = TunnelSwitch.State.off

    func currentValue() async throws -> TunnelSwitch.State {
      await TunnelSwitch.load().state
    }
  }
}

struct SetTunnelIntent: SetValueIntent {
  static let title: LocalizedStringResource = "FlClash"
  static let isDiscoverable = false

  @Parameter(title: "FlClash")
  var value: Bool

  func perform() async throws -> some IntentResult {
    try await TunnelSwitch.load().turn(on: value)
    return .result()
  }
}
