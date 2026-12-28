import Foundation
@main struct Tests {
 static func main() throws {
    for display in [CGRect(x:0,y:0,width:1440,height:875),CGRect(x:-1920,y:-120,width:1920,height:1055),CGRect(x:0,y:0,width:640,height:360)] {
        for offset in [0.0,0.5,1.0] {
            let frame = panelFrame(anchor:CGRect(x:display.minX+offset*display.width,y:display.maxY,width:20,height:24),screen:display,size:CGSize(width:320,height:426))
            precondition(display.contains(frame) && frame.maxY < display.maxY)
        }
    }
    print("9 panel positions OK")
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at:dir.appendingPathComponent("sub"),withIntermediateDirectories:true)
    defer {try? fm.removeItem(at:dir)}
    for f in [".one","normal","sub/.two","flag"] {try Data().write(to:dir.appendingPathComponent(f))}
    var flag = dir.appendingPathComponent("flag"), v = URLResourceValues()
    v.isHidden = true; try flag.setResourceValues(v)
    func count(_ q:String,_ deep:Bool,_ only:Bool)->Int {
        var n = 0
        scan(dir,q,deep,only,cancelled:{false}) { a,e in precondition(e==0); n += a.count }
        return n
    }
    precondition(count("",false,true)==2 && count("",true,true)==3)
    precondition(count("TWO",true,true)==1 && count("",true,false)==5)
    let m = Model()
    m.root = dir
    m.recursive = true
    m.search()
    m.query = "ONE"
    m.schedule()
    m.query = "two"
    m.schedule()
    let end = Date().addingTimeInterval(4)
    while m.busy && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    precondition(!m.busy && m.hits.map{$0.url.lastPathComponent} == [".two"])
    m.query = ""
    m.schedule()
    m.stop()
    RunLoop.main.run(until:Date().addingTimeInterval(0.5))
    precondition(!m.busy && m.hits.isEmpty)
    print("search, stale results and cancellation OK")
    for i in 0..<240 { try Data().write(to:dir.appendingPathComponent(".batch-\(i)")) }
    precondition(count("batch",true,true)==240)
    let other = Model()
    other.root = dir
    other.search()
    other.root = dir.appendingPathComponent("sub")
    other.search()
    RunLoop.main.run(until:Date().addingTimeInterval(0.6))
    precondition(other.hits.map{$0.url.lastPathComponent} == [".two"])
    print("batch and folder change OK")
    let domain = "local.rejtek.test." + UUID().uuidString
    defer { _ = try? Visibility.run(["delete",domain]) }
    let control = Model()
    var sends = 0
    control.readVisibility = { Visibility.read(domain) }
    control.sendShortcut = {
        sends += 1
        let state = Visibility.read(domain) != true
        _ = try! Visibility.run(["write",domain,"AppleShowAllFiles","-bool",String(state)])
        return .sent
    }
    func waitForResult() {
        let deadline = Date().addingTimeInterval(5)
        while control.switching && Date() < deadline { RunLoop.main.run(until:Date().addingTimeInterval(0.02)) }
        precondition(!control.switching)
    }
    control.toggle(true)
    control.toggle(true)
    waitForResult()
    precondition(control.visible == true && sends == 1)
    control.toggle(true)
    waitForResult()
    precondition(control.visible == true && sends == 1)
    control.toggle(false)
    waitForResult()
    precondition(control.visible == false && sends == 2)
    var prompts = 0, settings = 0, allowed = false
    control.hasAccess = { allowed }
    control.promptAccess = { prompts += 1 }
    control.openAccess = { settings += 1 }
    control.requestAccess()
    precondition(prompts == 1 && settings == 0 && control.needsAccess)
    control.sendShortcut = { .access }
    control.toggle(true)
    waitForResult()
    precondition(control.needsAccess && control.visible == false)
    precondition(prompts == 1 && settings == 1)
    var resumed = 0
    control.sendShortcut = { resumed += 1; return .unavailable }
    allowed = true
    RunLoop.main.run(until:Date().addingTimeInterval(1.2))
    precondition(resumed == 1 && !control.needsAccess)
    control.requestAccess()
    precondition(prompts == 1 && settings == 1)
    print("first prompt, settings fallback, single retry and granted access OK")
    control.sendShortcut = { .unavailable }
    control.toggle(true)
    waitForResult()
    precondition(control.visible == false && !control.needsAccess && !control.note.isEmpty)
    control.sendShortcut = { .sent }
    control.toggle(true)
    waitForResult()
    precondition(control.visible == nil && !control.note.isEmpty)
    func sync() {
        control.syncVisibility()
        RunLoop.main.run(until:Date().addingTimeInterval(0.25))
    }
    sync()
    precondition(control.visible == nil)
    control.readVisibility = { true }
    sync()
    precondition(control.visible == true)
    control.toggle(false)
    waitForResult()
    sync()
    precondition(control.visible == nil)
    control.readVisibility = { false }
    sync()
    precondition(control.visible == false)
    print("stale ON and OFF ignored, external change recovered OK")
    print("ON/OFF, duplicate, permission, missing Finder, timeout OK")
    control.readVisibility = { nil }
    control.sendShortcut = { sends += 1; return .sent }
    control.toggle(nil)
    waitForResult()
    control.toggle(nil)
    waitForResult()
    precondition(sends == 4 && control.visible == nil && control.note.isEmpty)
    print("unknown state toggled twice OK")
 }
}
