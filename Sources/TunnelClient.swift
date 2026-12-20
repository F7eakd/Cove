import Foundation
import Security
import XPC

enum TunnelClient {
  static let failed = Problem(
    "Cove couldn’t start its tunnel helper. Check Background Items in System Settings or reinstall the helper in Cove settings."
  )
  static let binaryPath = tunnelDirectory + "/CoveTunnel"
  static let identity: String? = {
    var code: SecCode?
    var disk: SecStaticCode?
    var info: CFDictionary?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
      SecCodeCopyStaticCode(code, [], &disk) == errSecSuccess, let disk,
      SecCodeCopySigningInformation(disk, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        == errSecSuccess,
      let hash = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data, hash.count == 20
    else { return nil }
    return hash.map { String(format: "%02x", $0) }.joined()
  }()
  static func plist(_ hash: String) throws -> Data {
    let properties: JSON = [
      "Label": tunnelLabel, "MachServices": [tunnelLabel: true],
      "AssociatedBundleIdentifiers": ["local.cove.network"],
      "ProgramArguments": [binaryPath, String(getuid()), hash],
      "RunAtLoad": false, "KeepAlive": false, "ThrottleInterval": 2,
    ]
    return try PropertyListSerialization.data(
      fromPropertyList: properties, format: .xml, options: 0)
  }
  static var present: Bool { FileManager.default.fileExists(atPath: tunnelPlist) }
  static var installed: Bool {
    guard let hash = identity, let plist = NSDictionary(contentsOfFile: tunnelPlist),
      let args = plist["ProgramArguments"] as? [String],
      args == [binaryPath, String(getuid()), hash],
      FileManager.default.isExecutableFile(atPath: binaryPath)
    else { return false }
    return true
  }
  static let prefix = """
    set -eu
    umask 077
    base='\(tunnelDirectory)'
    plist='\(tunnelPlist)'
    label='\(tunnelLabel)'
    test ! -L "$base" && test ! -L "$plist" || exit 71
    if [ -e "$base" ]; then
      test -d "$base"
      test "$(/usr/bin/stat -f '%u:%Lp' "$base")" = '0:755'
    fi

    """
  static let unload = """
    if /bin/launchctl print "system/$label" >/dev/null 2>&1; then
      /bin/launchctl bootout "system/$label"
    fi

    """
  static let removeScript =
    prefix + """
      test ! -e /var/run/cove-pf-token

      """ + unload + """
      /bin/rm -f "$plist" "$base/CoveTunnel" "$base/router" "$base/watch"
      if [ -d "$base" ]; then /bin/rmdir "$base"; fi
      """
  static func installScript(_ hash: String) throws -> String {
    let encoded = try plist(hash).base64EncodedString()
    var script =
      prefix + """
        stage=$(/usr/bin/mktemp -d /private/var/tmp/cove-install.XXXXXXXX)
        trap '/bin/rm -rf "$stage"' EXIT

        """
    for (name, digest) in [
      ("CoveTunnel", helperDigest), ("router", routerDigest), ("watch", watchDigest),
    ] {
      let source = Engine.shellQuote(Engine.binary(name).path)
      script += """
        /bin/cat \(source) > "$stage/\(name)"
        test "$(/usr/bin/shasum -a 256 "$stage/\(name)" | /usr/bin/cut -d ' ' -f1)" = '\(digest)'
        /bin/chmod 755 "$stage/\(name)"

        """
    }
    script += """
      /bin/echo '\(encoded)' | /usr/bin/base64 -D > "$stage/job.plist"
      /usr/bin/plutil -lint "$stage/job.plist" >/dev/null
      /bin/chmod 644 "$stage/job.plist"
      if [ ! -d "$base" ]; then /bin/mkdir -m 755 "$base"; fi

      """ + unload + """
        for item in CoveTunnel router watch; do /bin/mv -f "$stage/$item" "$base/$item"; done
        /bin/mv -f "$stage/job.plist" "$plist"
        /bin/launchctl bootstrap system "$plist" || { /bin/rm -f "$plist"; exit 72; }
        """
    return script
  }
  static func configure(remove: Bool = false) throws {
    guard let hash = identity else { throw failed }
    let task = try Engine.authorize(remove ? removeScript : installScript(hash))
    task.waitUntilExit()
    guard task.terminationStatus == 0, remove ? !present : installed else { throw failed }
  }
  static func ensure() throws {
    if !installed { try configure() }
  }
  static func call(_ data: Data) async -> Int32 {
    await withCheckedContinuation { wait in
      let connection = xpc_connection_create_mach_service(
        tunnelLabel, nil, UInt64(XPC_CONNECTION_MACH_SERVICE_PRIVILEGED))
      sendTunnelMessage(data, to: connection, hash: helperCDHash) { wait.resume(returning: $0) }
    }
  }
}
