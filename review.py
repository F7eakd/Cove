from pathlib import Path
p=Path('Sources/Routing.swift')
s=p.read_text().replace('    var terms:[String] {','''    var effective:Rules {
        guard locked else {return self}
        var strict=self
        strict.policy = .bypass
        strict.local=false
        strict.domains=""
        strict.apps=[]
        return strict
    }
    var terms:[String] {''').replace('        if mode == .tunnel { decisions.append(["protocol":"dns","action":"hijack-dns"]) }','''        if mode == .tunnel {
            decisions.append(["port":53,"action":"hijack-dns"])
            decisions.append(["protocol":"dns","action":"hijack-dns"])
        }''')
p.write_text(s)
p=Path('Sources/Session.swift')
s=p.read_text().replace('let rules=library.rules','let rules=library.rules.effective')
s=s.replace('private var opened=false','private var opened=false\n    private var draining=false')
s=s.replace('    func stop() {\n        serial+=1','    func stop() {\n        if draining {return}\n        draining=true\n        serial+=1')
s=s.replace('            for _ in 0..<60 {\n                if !children.contains(where:{$0.isRunning}) {break}\n                try? await Task.sleep(nanoseconds:100_000_000)\n            }','''            await Task.detached {
                for child in children {child.waitUntilExit()}
            }.value
            draining=false''')
p.write_text(s)
p=Path('Sources/Cove.swift');s=p.read_text().replace('var next=rules\n                    if next.locked {next.policy = .bypass;next.local=false;next.domains="";next.apps=[]}', 'let next=rules.effective').replace('candidate.rules=next','candidate.rules=rules')
s=s.replace('Requires a numeric server IP.', 'Exceptions are suspended. Uses Cloudflare DNS over the proxy and requires a numeric server IP.')
s=s.replace('    var body:some View {\n        let active=', '''    var body:some View {
        let active=''')
s=s.replace('                Text(model.library.server == nil ? "Add a server to get started" : rules.mode.description)', '                Text(model.library.server == nil ? "Add a server to get started" : (rules.locked ? "Full tunnel with kill switch" : rules.mode.description))')
p.write_text(s)
p=Path('Sources/Profiles.swift');s=p.read_text().replace('    static func unwrap', '''    // Subscriptions may supply connection parameters, never local file inputs.
    static func validateData(_ object:Any) throws {
        if let map=object as? JSON {
            for (key,value) in map {
                let name=key.lowercased().replacingOccurrences(of:"_",with:"")
                if name.hasSuffix("file") || name.hasSuffix("filepath") ||
                    ["certificatepath","keypath","privatekeypath","clientkeypath","clientcertificatepath","keylog","keylogpath","masterkeylog","dialerproxy","detour","sockopt","downloadsettings","proxysettings","externalcontroller","command","executepath","certificateprovider"].contains(name) {
                    throw Problem("This outbound uses local files, a chain or unsupported socket options.")
                }
                try validateData(value)
            }
        } else if let list=object as? [Any] {
            for item in list {try validateData(item)}
        }
    }
    static func unwrap''')
s=s.replace('                    out["tag"] = "exit"','''                    do {try validateData(out)} catch {skipped+=1;continue}
                    out["tag"] = "exit"''')
s=s.replace('            return (servers,skipped)','''            var unique=Set<String>()
            return (servers.filter{unique.insert($0.id).inserted},skipped)''')
s=s.replace('if net=="h2" || net=="http" {net="xhttp"}','if net=="h2" || net=="http" { throw Problem("Legacy HTTP/2 links require a compatible provider export.") }')
s=s.replace('if let extra=q["extra"] {opts["extra"]=try JSONSerialization.jsonObject(with:Data(extra.utf8))}', 'if let extra=q["extra"] {let value=try JSONSerialization.jsonObject(with:Data(extra.utf8));try validateData(value);opts["extra"]=value}')
p.write_text(s)
p=Path('Sources/Shield.swift');s=p.read_text().replace('            throw Problem("Kill switch requires','            throw Problem("Kill switch requires')
s=s.replace('        ip=addr;port=number','''        guard ["vless","trojan","vmess","shadowsocks","ss","hysteria2","hy2","tuic","anytls","wireguard","https","hysteria"].contains(server.kind) else {
            throw Problem("Choose an encrypted, fixed-endpoint transport for the kill switch.")
        }
        ip=addr;port=number''')
s=s.replace("        $pf -sr | /usr/bin/grep -Fq 'anchor \"com.apple/*\"'",'''        rules=$($pf -sr)
        /bin/echo "$rules" | /usr/bin/grep -Fq 'anchor "com.apple/*"'
        if /bin/echo "$rules" | /usr/bin/grep -Eq '^pass .*quick'; then exit 75; fi''')
s=s.replace('        $pf -F states','''        $pf -F states
        seal() {
            /bin/echo 'pass out quick on lo0 all no state
        block drop out quick all' | /sbin/pfctl -a \\(anchor) -f -
            /bin/rm -rf "$d"
        }
        trap seal EXIT''')
p.write_text(s)
p=Path('Sources/Engine.swift');s=p.read_text().replace('if let shield { script += Shield.install(shield) }','''if let shield {
            script += "/bin/kill -0 \\(owner)\\n"
            script += Shield.install(shield)
        }''')
p.write_text(s)
