import Foundation
enum Visibility {
    static func run(_ args: [String]) throws -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/defaults")
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
    }
    static func read(_ domain:String = "com.apple.finder") -> Bool? {
        ((try? run(["read",domain,"AppleShowAllFiles"])) as NSString?)?.boolValue
    }

}
struct Hit: Identifiable {
    let url:URL
    let folder:Bool
    let hidden:Bool
    var id:String { url.path }
}
func scan(_ root:URL, _ query:String, _ recursive:Bool, _ hiddenOnly:Bool, cancelled:()->Bool, deliver:([Hit],Int)->Void) {
    var errors = 0, batch = [Hit]()
    var lastDelivery = ProcessInfo.processInfo.systemUptime
    var first = true
    let keys:Set<URLResourceKey> = [.isHiddenKey,.isDirectoryKey,.isSymbolicLinkKey]
    var options:FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
    if !recursive { options.insert(.skipsSubdirectoryDescendants) }
    guard let items = FileManager.default.enumerator(at:root,includingPropertiesForKeys:Array(keys),options:options,errorHandler:{_,_ in errors += 1; return true}) else { deliver([],1); return }
    for case let url as URL in items {
        if cancelled() { return }
        autoreleasepool {
            let name = url.lastPathComponent
            guard query.isEmpty || name.localizedStandardContains(query) else {return}
            let info = try? url.resourceValues(forKeys:keys)
            let hidden = name.hasPrefix(".") || info?.isHidden == true
            if !hiddenOnly || hidden {
                batch.append(Hit(url:url,folder:info?.isDirectory == true,hidden:hidden))
            }
        }
        if !batch.isEmpty && (first || batch.count >= 1000 || ProcessInfo.processInfo.systemUptime - lastDelivery > 0.2) {
            deliver(batch,errors)
            first = false
            batch = []
            lastDelivery = ProcessInfo.processInfo.systemUptime
        }
    }
    deliver(batch,errors)
}

func panelFrame(anchor:CGRect, screen:CGRect, size:CGSize) -> CGRect {
    let area = screen.insetBy(dx:6,dy:6)
    let w = min(size.width,area.width), h = min(size.height,area.height)
    let x = min(max(area.minX,anchor.midX-w/2),area.maxX-w)
    let y = min(max(area.minY,anchor.minY-h-4),area.maxY-h)
    return CGRect(x:x.rounded(),y:y.rounded(),width:w,height:h)
}
