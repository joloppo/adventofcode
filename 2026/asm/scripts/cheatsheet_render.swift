import AppKit
import WebKit

// Renders an HTML cheat sheet to an A4 PDF with WebKit.
// Each `.sheet` element is one page. The script prints the height of each sheet
// and exits with status 1 if a sheet has more content than fits on its page.
// Usage: cheatsheet_render <input.html> <output.pdf>

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write("usage: cheatsheet_render <input.html> <output.pdf>\n".data(using: .utf8)!)
    exit(2)
}
let inputURL = URL(fileURLWithPath: arguments[1]).absoluteURL
let outputURL = URL(fileURLWithPath: arguments[2]).absoluteURL

// Time for the Tailwind browser build to generate the CSS.
let styleDelaySeconds = 3.0
// Stop if the print never finishes.
let watchdogSeconds = 60.0

let sheetHeightScript = """
[...document.querySelectorAll('.sheet')].map(sheet => [sheet.scrollHeight, sheet.clientHeight])
"""

class RenderDelegate: NSObject, WKNavigationDelegate {
    var sheetOverflow = false

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + styleDelaySeconds) {
            webView.evaluateJavaScript(sheetHeightScript) { result, error in
                self.checkSheetHeights(result: result, error: error)
                self.printPDF(webView: webView)
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        print("load failed:", error.localizedDescription)
        exit(1)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        print("load failed:", error.localizedDescription)
        exit(1)
    }

    func checkSheetHeights(result: Any?, error: Error?) {
        guard let sheetHeights = result as? [[Int]], !sheetHeights.isEmpty else {
            print("no .sheet element found:", error?.localizedDescription ?? "empty result")
            sheetOverflow = true
            return
        }
        for (index, heights) in sheetHeights.enumerated() {
            let scrollHeight = heights[0]
            let clientHeight = heights[1]
            let fits = scrollHeight <= clientHeight
            if !fits { sheetOverflow = true }
            print("sheet \(index + 1): scrollHeight \(scrollHeight) px, clientHeight \(clientHeight) px, \(fits ? "fits" : "OVERFLOW")")
        }
    }

    func printPDF(webView: WKWebView) {
        let printInfo = NSPrintInfo()
        printInfo.paperSize = NSSize(width: 595.28, height: 841.89)  // A4 in points
        printInfo.topMargin = 0
        printInfo.bottomMargin = 0
        printInfo.leftMargin = 0
        printInfo.rightMargin = 0
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.jobDisposition = .save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = outputURL
        let printOperation = webView.printOperation(with: printInfo)
        printOperation.showsPrintPanel = false
        printOperation.showsProgressPanel = false
        printOperation.view?.frame = webView.bounds
        printOperation.runModal(
            for: NSWindow(),
            delegate: self,
            didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
            contextInfo: nil)
    }

    @objc func printOperationDidRun(_ printOperation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        print(success ? "wrote \(outputURL.path)" : "print failed")
        exit(success && !sheetOverflow ? 0 : 1)
    }
}

let application = NSApplication.shared
let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 794, height: 1123))  // A4 at 96 dpi
let renderDelegate = RenderDelegate()
webView.navigationDelegate = renderDelegate
webView.loadFileURL(inputURL, allowingReadAccessTo: inputURL.deletingLastPathComponent())
DispatchQueue.main.asyncAfter(deadline: .now() + watchdogSeconds) {
    print("timeout after \(Int(watchdogSeconds)) s")
    exit(1)
}
application.run()
