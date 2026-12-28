import SwiftUI
import Security

enum AccountKey {
    static func query(_ host: String, profile: String = LocalProfiles.current) -> [String: Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"Biblia.community", kSecAttrAccount as String:(profile.isEmpty ? host : profile + "|" + host)]
    }
    static func load(_ host:String) -> String {
        var q = query(host); q[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&value) == errSecSuccess, let data = value as? Data else { return "" }
        return String(decoding:data,as:UTF8.self)
    }
    static func save(_ token:String,host:String,profile:String = LocalProfiles.current) throws {
        let q = query(host, profile:profile)
        if token.isEmpty {
            let status = SecItemDelete(q as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(message:"Check-out failed.") }
            return
        }
        let values:[String:Any] = [kSecValueData as String: Data(token.utf8),kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(q as CFDictionary,values as CFDictionary)
        if status == errSecItemNotFound {status = SecItemAdd(q.merging(values){_,v in v} as CFDictionary,nil)}
        guard status == errSecSuccess else {throw Failure(message:"Save account key failed.")}
    }
}

struct GroupMember: Decodable,Identifiable { let id:Int; let name:String; let done:Int? }
struct PlanGroup: Decodable,Identifiable { let id:Int; let invite:String; let members:[GroupMember] }
struct CommunityReply: Decodable {
    var account:String?; var email:String?; var revision:Int?; var snapshot:ReadingArchive?
    var settings:[String:String]?
    var token:String?; var name:String?; var rooms:[PlanGroup]?; var visible:Bool?; var error:String?
}
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust, space.port == 8764,
              ["127.0.0.2","127.0.0.1"].contains(space.host),
              let trust = space.serverTrust, let url = Bundle.main.url(forResource:"Biblia-CA",withExtension:"cer"),
              let data = try? Data(contentsOf:url), let cert = SecCertificateCreateWithData(nil,data as CFData) else {
            completionHandler(.performDefaultHandling,nil)
            return
        }
        guard SecTrustSetAnchorCertificates(trust,[cert] as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust,true) == errSecSuccess,
              SecTrustEvaluateWithError(trust,nil) else { completionHandler(.cancelAuthenticationChallenge,nil); return }
        completionHandler(.useCredential,URLCredential(trust:trust))
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void) {completionHandler(nil)}
}

enum Community {
    static var host: String { LocalProfiles.store(LocalProfiles.current).string(forKey:"community.host") ?? "" }
    static func token(_ host:String) -> String { AccountKey.load(host) }
    static func canonical(_ value:String) throws -> String {
        guard let parts = URLComponents(string:value.trimmingCharacters(in:.whitespacesAndNewlines)),parts.scheme == "https",let host = parts.host,!host.isEmpty,parts.user == nil,parts.password == nil,parts.query == nil,parts.fragment == nil,["","/"].contains(parts.path),let url = parts.url else { throw Failure(message:"Enter a HTTPS server address without route.") }
        return url.absoluteString.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
    }
    static func call(_ action:String, host:String, token:String, body:[String:Any]) async throws -> CommunityReply {
        if action == "sync" {
            let state = try await call("rooms", host:host, token:token, body:["plan":body["plan"] ?? ""])
            guard state.visible == true else { return state }
            try Task.checkCancellation()
        }
        let origin = try canonical(host)
        guard let url = URL(string:origin+"/v1/"+action) else {throw Failure(message:"Error server address.")}
        var request = URLRequest(url:url,timeoutInterval:12)
        request.httpMethod = "POST"; request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if !token.isEmpty { request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject:body)
        let (data,response) = try await URLSession.shared.data(for:request,delegate:NoRedirect())
        let result = try JSONDecoder().decode(CommunityReply.self,from:data)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure(message:result.error ?? "Server error.") }
        return result
    }
}

struct CommunityProfile: View {
    @AppStorage("community.host") private var host = ""
    @AppStorage("account.email") private var signedIn = ""
    @AppStorage("community.installLink") private var installLink = ""
    @State private var address = ""
    @State private var email = ""
    @State private var password = ""
    @State private var registering = false
    @State private var busy = false
    @State private var status = ""
    @ObservedObject private var replica = ReadingReplica.shared

    var body: some View {
        Form {
            Section(signedIn.isEmpty ? "Local account" : signedIn) {
                if signedIn.isEmpty {
                    Text("Your reading data will automatically remain on this device.")
                } else {
                    Text(replica.status)
                    Button("Synchronization now") { Task { await replica.refresh() } }
                    Button("Sign Out") { perform { try await replica.signOut() } }
                }
                NavigationLink("Import and export data") { ReadingTransfer() }
            }
            if signedIn.isEmpty {
                Section {
                    Picker("Account",selection:$registering) {
                        Text("Entry").tag(false)
                        Text("Registration").tag(true)
                    }.pickerStyle(.segmented)
                    TextField("Email address",text:$email).keyboardType(.emailAddress).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Password",text:$password).textContentType(registering ? .newPassword : .password)
                    if registering { Text("At least 10 characters. Your new account will be transferred to your local reading data.").font(.footnote) }
                    DisclosureGroup("Server address") { TextField("HTTPS address",text:$address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled() }
                    Button(registering ? "Creation of accounts" : "Login") {
                        perform {
                            try await replica.enter(register:registering,email:email,password:password,address:address)
                            password = ""
                        }
                    }.disabled(email.isEmpty || password.isEmpty)
                }
            }
            if !status.isEmpty { Text(status) }
            Section("Invitation to the app") {
                TextField("Body Flight or App Store link (if available)",text:$installLink).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                if installLink.isEmpty {
                    ShareLink(item:"Read in the Bible app together! You can find common reading in the Tools → Reading plans menu.") { Label("Share Text Invitation",systemImage:"square.and.arrow.up") }
                } else if let url = URL(string:installLink),url.scheme == "https",["apps.apple.com","testflight.apple.com"].contains(url.host ?? "") {
                    ShareLink(item:url,message:Text("Let’s read in the Bible app together")) { Text("Sharing installation invitation") }
                } else { Text("We need valid Apple invitations.") }
            }
        }.disabled(busy).navigationTitle("Account").onAppear {
            address = host.isEmpty ? "https://127.0.0.2:8764" : host
        }
    }
    private func perform(_ work:@escaping @MainActor () async throws -> Void) {
        busy = true
        Task { @MainActor in
            defer {busy = false}
            do { try await work(); status = "" } catch { status = error.localizedDescription }
        }
    }
}

struct SharedPlanView: View {
    let plan:ReadingPlan
    let done:Int
    @AppStorage("community.host") private var host = ""
    @State private var authenticated = false
    @State private var rooms:[PlanGroup] = []
    @State private var visible = false
    @State private var code = ""
    @State private var status = ""
    @State private var busy = false
    var body: some View {
        List {
            if authenticated {
                Section("Visibility of progress") {
                    Toggle("Visible to the participants in the joint plan",isOn:Binding(get:{visible},set:{ run("progress",fields:["done":$0 ? done as Any : NSNull()]) }))
                    Text(visible ? "Group members see the number of days they read." : "Your progress is private.").font(.caption)
                }
                Button("Start a new joint group") {run("create")}
                TextField("Entrance code received",text:$code).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Connection with code") {run("join",fields:["invite":code])}.disabled(code.isEmpty)
                ForEach(rooms) { room in
                    Section("Group #\(room.id)") {
                        ShareLink(item:"Let’s read together: \(plan.title). In the Bible app choose Common Reading. Server: \(host) · Invitation code: \(room.invite)") { Label("Invitation of Friend",systemImage:"person.badge.plus") }
                        ForEach(room.members) { person in LabeledContent(person.name,value:person.done.map{"\($0) / \(plan.days.count) nap"} ?? "Private") }
                    }
                }
                Button("Updating participants") {run("sync",fields:["done":done])}
            } else {
                Text("For a joint plan, participants log in on the same server.")
                NavigationLink("Account") { CommunityProfile() }
            }
            if !status.isEmpty { Text(status) }
        }.disabled(busy).navigationTitle("Common reading").onAppear {
            authenticated = !Community.token(host).isEmpty
            if authenticated {run("sync",fields:["done":done])}
        }
    }
    private func run(_ action:String,fields:[String:Any] = [:]) {
        busy = true
        Task {
            defer {busy = false}
            do {
                let result = try await Community.call(action,host:host,token:Community.token(host),body:fields.merging(["plan":plan.id]){a,_ in a})
                rooms = result.rooms ?? []; visible = result.visible ?? false; status = ""
                if action == "join" {code = ""}
            } catch {status = error.localizedDescription}
        }
    }
}
