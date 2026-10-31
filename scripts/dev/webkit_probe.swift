// 用系统 WebKit（Safari 同内核）像普通浏览器一样打开一个公开网页，打印标题和正文开头。
// 只读，不填表、不点滑块。用法：swift webkit_probe.swift <url>
import Cocoa
import WebKit
class D: NSObject, WKNavigationDelegate {
  func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
      w.evaluateJavaScript("document.title + '\\n' + document.body.innerText.slice(0,600) + '\\nHTML_LEN=' + document.documentElement.outerHTML.length") { r, e in
        print(r ?? e ?? "nil"); exit(0) }
    }
  }
  func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { print("FAIL", e); exit(1) }
  func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { print("FAILP", e); exit(1) }
}
let app = NSApplication.shared
let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 900))
w.customUserAgent = nil
let d = D(); w.navigationDelegate = d
w.load(URLRequest(url: URL(string: CommandLine.arguments[1])!))
DispatchQueue.main.asyncAfter(deadline: .now() + 40) { print("TIMEOUT"); exit(2) }
app.run()
