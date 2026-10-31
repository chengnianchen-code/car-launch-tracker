// 打开公开查询页，等页面自己的脚本跑完后，执行一段只读/普通查询的 JS，打印结果。
// 用法：swift webkit_dom.swift <url> <js文件> [等待秒]
import Cocoa
import WebKit
let js = try! String(contentsOfFile: CommandLine.arguments[2])
let waitS = Double(CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "6")!
class D: NSObject, WKNavigationDelegate {
  var done = false
  func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
    if done { return }; done = true
    w.evaluateJavaScript(js) { _, _ in }
    DispatchQueue.main.asyncAfter(deadline: .now() + waitS) {
      w.evaluateJavaScript("window.__out || document.body.innerText.slice(0,1500)") { r, e in
        print(r ?? e ?? "nil"); exit(0) }
    }
  }
  func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { print("FAILP", e); exit(1) }
}
let app = NSApplication.shared
let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 900))
let d = D(); w.navigationDelegate = d
w.load(URLRequest(url: URL(string: CommandLine.arguments[1])!))
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { print("TIMEOUT"); exit(2) }
app.run()
