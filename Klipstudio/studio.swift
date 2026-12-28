import AppKit
import WebKit

final class Studio: NSObject, NSApplicationDelegate, NSWindowDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    var window: NSWindow!
    var web: WKWebView!
    var busy = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        NSApp.mainMenu = menu
        let appMenu = NSMenu()
        let first = NSMenuItem()
        menu.addItem(first)
        first.submenu = appMenu
        appMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        let second = NSMenuItem()
        menu.addItem(second)
        second.submenu = edit
        for (name, action, key) in [("Withdrawal","undo:","z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(self, name:"studio")
        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width:1280,height:800)
        let rect = NSRect(x:0,y:0,width:min(1350,screen.width-36),height:min(880,screen.height-60))
        web = WKWebView(frame:rect,configuration:config)
        web.navigationDelegate = self
        window = NSWindow(contentRect:rect,styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        window.title="Video studio"
        window.delegate=self
        window.isReleasedWhenClosed=false
        window.contentView=web
        window.center()
        let folder=root.appendingPathComponent("Studio")
        web.loadFileURL(folder.appendingPathComponent("index.html"),allowingReadAccessTo:folder)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy)->Void) {
        decisionHandler(action.request.url?.standardizedFileURL == root.appendingPathComponent("Studio/index.html").standardizedFileURL ? .allow : .cancel)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {busy ? .terminateCancel : .terminateNow}
    func windowShouldClose(_ sender:NSWindow)->Bool {!busy}
    func finish(_ ok:Bool,_ text:String){
        busy=false
        let args=try! JSONSerialization.data(withJSONObject:[ok,text])
        web.evaluateJavaScript("finished(..."+String(decoding:args,as:UTF8.self)+")")
    }
    func userContentController(_ userContentController:WKUserContentController,didReceive message:WKScriptMessage){
        guard !busy, message.frameInfo.isMainFrame, let json=message.body as? String, json.utf8.count<100000 else{return}
        busy=true
        let dir=root.appendingPathComponent(".work")
        let input=dir.appendingPathComponent(UUID().uuidString+".json")
        let task=Process()
        task.executableURL=URL(fileURLWithPath:"/usr/bin/env")
        task.arguments=["python3","studio.py","export",input.path]
        task.currentDirectoryURL=root
        let output=Pipe()
        task.standardOutput=output
        task.terminationHandler={ process in
            let bytes=output.fileHandleForReading.readDataToEndOfFile()
            let line=String(decoding:bytes,as:UTF8.self).split(separator:"\n").last.map(String.init) ?? ""
            try? FileManager.default.removeItem(at:input)
            DispatchQueue.main.async {
                let folder=URL(fileURLWithPath:line)
                if process.terminationStatus==0 && folder.deletingLastPathComponent().path == self.root.appendingPathComponent("Studio-export").path {
                    self.finish(true,"Made in Studio Export Folder · "+folder.lastPathComponent)
                    NSWorkspace.shared.activateFileViewerSelecting([folder.appendingPathComponent("video.mp4")])
                }else{self.finish(false,"Exports fail. Details are in Terminal.")}
            }
        }
        do {
            try json.write(to:input,atomically:true,encoding:.utf8)
            try task.run()
        }catch{
            try? FileManager.default.removeItem(at:input)
            finish(false,error.localizedDescription)
        }
    }
}
let app=NSApplication.shared
let delegate=Studio()
app.setActivationPolicy(.regular)
app.delegate=delegate
app.run()
