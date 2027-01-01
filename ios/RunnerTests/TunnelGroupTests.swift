import Foundation
import Testing

struct TunnelGroupTests {
  private static let built = "group.app"

  private func number(_ value: Int, isLittle: Bool = false) -> Data {
    let value = UInt32(value)
    return withUnsafeBytes(of: isLittle ? value.littleEndian : value.bigEndian) { Data($0) }
  }

  /// A program of nothing but its signature.
  private func program(groups: [String]) throws -> Data {
    let entitlements = try PropertyListSerialization.data(
      fromPropertyList: ["com.apple.security.application-groups": groups], format: .xml, options: 0)
    let blob = number(0xfade_7171) + number(entitlements.count + 8) + entitlements
    let signature =
      number(0xfade_0cc0) + number(20 + blob.count) + number(1) + number(5) + number(20) + blob
    let header = [0xfeed_facf, 0x0100_000c, 0, 2, 1, 16, 0, 0]
    let command = [0x1d, 16, 48, signature.count]
    return (header + command).reduce(Data()) { $0 + number($1, isLittle: true) } + signature
  }

  private func group(of program: Data) throws -> String {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try program.write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    return TunnelGroup.choose(from: SignedGroups.read(from: file), built: Self.built)
  }

  @Test func theGroupItWasBuiltWithIsKept() throws {
    #expect(try group(of: program(groups: ["group.app.other", "group.app"])) == "group.app")
  }

  @Test func aGroupRenamedByWhoeverSignedItIsTaken() throws {
    #expect(try group(of: program(groups: ["group.z", "group.app.TEAM"])) == "group.app.TEAM")
    #expect(try group(of: program(groups: ["group.z"])) == "group.z")
  }

  @Test func withoutASignedGroupItIsTheOneItWasBuiltWith() throws {
    #expect(try group(of: program(groups: [])) == "group.app")
  }

  @Test func aProgramCutShortIsReadAsOneWithoutGroups() throws {
    let whole = try program(groups: ["group.z"])
    for length in 0..<whole.count {
      #expect(try group(of: whole.prefix(length)) == "group.app")
    }
  }

  @Test func anExtensionReadsTheProgramOfItsApp() throws {
    let files = FileManager.default
    let app = files.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).app")
    let plugin = app.appendingPathComponent("PlugIns/Tunnel.appex")
    try files.createDirectory(at: plugin, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: app) }
    let info = try PropertyListSerialization.data(
      fromPropertyList: ["CFBundleExecutable": "Main"], format: .xml, options: 0)
    try info.write(to: app.appendingPathComponent("Info.plist"))
    try Data().write(to: app.appendingPathComponent("Main"))

    #expect(TunnelGroup.program(of: app)?.lastPathComponent == "Main")
    #expect(TunnelGroup.program(of: plugin)?.path == TunnelGroup.program(of: app)?.path)
  }
}
