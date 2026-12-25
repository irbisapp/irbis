import Foundation

public enum Secrets {
  private static let example = Rx(#"\.(example|sample|template|dist|defaults?)$|\.pub$"#, .caseInsensitive)
  private static let folders = Rx(#"(^|/)(\.aws|\.ssh|\.gnupg|\.kube|\.docker|\.azure|\.gcloud)/"#, .caseInsensitive)
  private static let names = [
    #"^\.env(\..+)?$"#, #"^.+\.env$"#, #"^\.envrc$"#, #"^id_(rsa|dsa|ecdsa|ed25519)(\..+)?$"#, #"\.(pem|key|p12|pfx|jks|keystore|ppk|p8|kdbx|asc|gpg)$"#,
    #"^\.(npmrc|pypirc|netrc|pgpass|htpasswd|git-credentials|dockercfg)$"#, #"^(credentials|secrets?)(\.(json|ya?ml|toml|ini|txt|env|xml))?$"#,
    #"^.*(service[-_]?account|client[-_]?secret|credentials?)[^/]*\.json$"#, #"^(terraform\.tfvars|.*\.auto\.tfvars|.*\.tfstate(\.backup)?)$"#,
    #"^(google-services\.json|GoogleService-Info\.plist|master\.key|auth\.json)$"#
  ].map { Rx($0, .caseInsensitive) }
  public static func isSecret(path p: String) -> Bool {
    if folders.test(p) { return true }; let n = (p as NSString).lastPathComponent
    return !example.test(n) && names.contains { $0.test(n) }
  }
}
