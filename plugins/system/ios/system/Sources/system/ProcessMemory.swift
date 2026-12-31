import Darwin

final class ProcessMemory: IosProcessApi {
  func footprint() throws -> Int64 {
    var info = task_vm_info_data_t()
    let words = MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size
    var count = mach_msg_type_number_t(words)
    let status = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: words) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    guard status == KERN_SUCCESS else {
      throw IosError(code: "task_info", message: "task_info returned \(status)", details: nil)
    }
    return Int64(info.phys_footprint)
  }
}
