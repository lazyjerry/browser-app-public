// 印出指定 PID 最大一個一般層級視窗的 CGWindowID 並把該 APP 叫到最前面，找不到就結束碼 1。給 scripts/make-screenshots.sh 用 screencapture -l 拍視窗。
import AppKit
import CoreGraphics

guard CommandLine.arguments.count == 2, let pid = Int32(CommandLine.arguments[1]) else {
  FileHandle.standardError.write("用法：window-id <pid>\n".data(using: .utf8)!)
  exit(2)
}
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
var best: (id: Int, area: Double)?
for w in list where (w[kCGWindowOwnerPID as String] as? Int32) == pid && (w[kCGWindowLayer as String] as? Int ?? -1) >= 0 {
  guard let id = w[kCGWindowNumber as String] as? Int,
        let b = w[kCGWindowBounds as String] as? [String: Double] else { continue }
  let area = (b["Width"] ?? 0) * (b["Height"] ?? 0)
  if area > (best?.area ?? 0) { best = (id, area) }
}
guard let found = best else { exit(1) }
// 拍照前把 APP 叫到最前面，視窗才是作用中的樣子（紅黃綠按鈕有顏色）。
NSRunningApplication(processIdentifier: pid)?.activate()
Thread.sleep(forTimeInterval: 0.8)
print(found.id)
