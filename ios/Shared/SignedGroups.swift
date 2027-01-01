import Foundation

/// The app groups a program is signed with, which iOS has no call for.
enum SignedGroups {
  private static let key = "com.apple.security.application-groups"
  private static let largest = 1 << 20

  static func read(from program: URL) -> [String] {
    guard let file = try? FileHandle(forReadingFrom: program) else {
      return []
    }
    defer { try? file.close() }
    guard let entitlements = entitlements(in: file),
      let values = try? PropertyListSerialization.propertyList(from: entitlements, format: nil)
    else {
      return []
    }
    return (values as? [String: Any])?[key] as? [String] ?? []
  }

  /// The layout of `mach-o/loader.h` and of xnu's `cs_blobs.h`.
  private static func entitlements(in file: FileHandle) -> Data? {
    guard let signature = signature(in: file),
      let head = bytes(of: file, in: signature, at: 0, count: 12),
      head.number(at: 0) == 0xfade_0cc0,
      let index = bytes(of: file, in: signature, at: 12, count: head.number(at: 8) * 8)
    else {
      return nil
    }
    for entry in stride(from: 0, to: index.count, by: 8) where index.number(at: entry) == 5 {
      let start = index.number(at: entry + 4)
      guard let blob = bytes(of: file, in: signature, at: start, count: 8),
        blob.number(at: 0) == 0xfade_7171
      else {
        return nil
      }
      return bytes(of: file, in: signature, at: start + 8, count: blob.number(at: 4) - 8)
    }
    return nil
  }

  private static func signature(in file: FileHandle) -> Range<Int>? {
    let whole = 0..<Int.max
    guard let header = bytes(of: file, in: whole, at: 0, count: 32),
      header.number(at: 0, isLittle: true) == 0xfeed_facf,
      let commands = bytes(
        of: file, in: whole, at: 32, count: header.number(at: 20, isLittle: true))
    else {
      return nil
    }
    var at = 0
    while at + 16 <= commands.count {
      let size = commands.number(at: at + 4, isLittle: true)
      if commands.number(at: at, isLittle: true) == 0x1d {
        let start = commands.number(at: at + 8, isLittle: true)
        return start..<start + commands.number(at: at + 12, isLittle: true)
      }
      guard size >= 8 else {
        return nil
      }
      at += size
    }
    return nil
  }

  private static func bytes(
    of file: FileHandle, in range: Range<Int>, at offset: Int, count: Int
  ) -> Data? {
    guard count > 0, count <= largest, offset + count <= range.count,
      (try? file.seek(toOffset: UInt64(range.lowerBound + offset))) != nil,
      let data = try? file.read(upToCount: count), data.count == count
    else {
      return nil
    }
    return data
  }
}

extension Data {
  fileprivate func number(at offset: Int, isLittle: Bool = false) -> Int {
    let bytes = self[(startIndex + offset)..<(startIndex + offset + 4)]
    let ordered = isLittle ? Array(bytes.reversed()) : Array(bytes)
    return ordered.reduce(0) { $0 << 8 | Int($1) }
  }
}
