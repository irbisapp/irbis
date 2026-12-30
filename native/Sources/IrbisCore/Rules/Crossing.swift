import Foundation

/// When Irbis may try more than one answer to a question by itself, and when it has to wait for you. Fixed rules, no model is asked. When in doubt it waits.
enum Crossing {
  /// Two answers per question, and two questions in a row, so never more than four versions. And no third question while two are being tried.
  static let ways = 2, deep = 2, crowd = 2
  private static let stops: [(Rx, String)] = [
    (#"\b(delet\w*|eras(e|es|ed|ing)|wip(e|es|ed|ing)|purg\w*|destroy\w*|overwrit\w*|discard\w*|rm -|reset --hard|(drop|truncat)(e|s|ing|ping|ped)? ([\w-]+ ){0,3}(tables?|columns?|databases?|index(es)?|collections?|schemas?)|(remov|clear|reset|empt|clean)(e|s|es|y|ied|ies|ed|ing|ting)?( up| out)? ((the|your|my|all|old|every|existing|this|any|these|those) )*(data|files?|records?|rows?|tables?|users?|accounts?|histor(y|ies)|logs?|backups?|folders?|branch(es)?|caches?|storage|databases?|commits?)\b)"#, "it may delete something"),
    (#"\b(pay|pays|paid|paying|payments?|purchas\w*|buy|buys|buying|bought|charg(e|es|ed|ing)|refund\w*|billing|invoic\w*|subscri\w*|credit cards?|costs? money)\b"#, "it may cost money"),
    (#"(?<!design )\b(passwords?|passcodes?|passphrases?|secrets?|tokens?|credentials?|oauth|2fa|certificates?|sign[- ]?ins?|log[- ]?ins?)\b|\b(api|access|private|signing|licen[sc]e|ssh)[ -]?keys?\b|(^|[^\w])\.env\b"#, "it is about a password or a key"),
    (#"\b(sudo|administrators?|admin (rights|password)|root (access|rights|password|user))\b"#, "it needs more rights on your Mac"),
    (#"\b(databases?|db|postgres\w*|mysql|mariadb|mongo\w*|redis|sqlite|supabase|firebase|prisma|migrat\w*|docker\w*|podman|kubernetes|k8s|s3|buckets?|aws|gcp|azure|cloudflare|stripe|dns|your [\w ]{0,20}accounts?)\b"#, "both ways would share the same database or service"),
    (#"\b(send|sends|sent|sending|e-?mail\w*|push(es|ed|ing)?|publish\w*|deploy\w*|releas(e|es|ed|ing)|upload\w*|submit\w*|tweet\w*|invit(e|es|ed|ing)|post(s|ed|ing)? (it|this|to)|merg(e|es|ed|ing) (it|this|to|into)|roll ?back|go(es)? live|production)\b"#, "it may send something out"),
  ].map { (Rx($0.0, .caseInsensitive), $0.1) }
  /// Files and commands that reach past an agent's own copy, whatever the question says.
  private static let common = Rx(#"(^|/)((docker-)?compose[^/]*\.ya?ml|dockerfile[^/]*|migrations?/|prisma/|schema\.(rb|prisma|sql))|\.(sql|sqlite3?|db)$"#, .caseInsensitive)
  private static let service = Rx(#"\b(docker|podman|psql|postgres\w*|psycopg2?|asyncpg|pg|mysql2?|pymysql|mongo\w*|pymongo|redis|redis-cli|ioredis|sqlite3?|sqlalchemy|prisma|knex|sequelize|typeorm|drizzle-orm|supabase|firebase-admin|migrat\w*|DROP|DELETE FROM|TRUNCATE|INSERT INTO)\b"#, .caseInsensitive)

  /// Why this question waits for you, or nil. The words of the agent only ever stop it. They never allow more.
  static func why(_ q: [Question]) -> String? {
    guard let f = q.first, !f.question.isEmpty else { return "it has no answers to choose from" }; if q.contains(where: { $0.multiple == true }) { return "you can choose more than one answer" }; guard best(f.options).count == ways else { return "it has no two answers to choose from" }
    let all = q.flatMap { [$0.question] + $0.options.flatMap { [$0.label, $0.description ?? ""] } }.joined(separator: "\n"); return stops.first { $0.0.test(all) }?.1
  }
  /// The same for what the agent already did in its copy, and for the project's own check.
  static func why(files: [String], commands: [String], risk: String?) -> String? { files.contains(where: common.test) || (commands + [risk ?? ""]).contains(where: service.test) ? "both ways would share the same database or service" : nil }
  /// The answers that are tried: what the agent recommends first, then its own order.
  static func best(_ o: [Question.Option]) -> [Question.Option] { var seen = Set<String>(); let l = o.filter { !$0.label.isEmpty && seen.insert($0.label).inserted }; return Array((l.filter { $0.label.lowercased().contains("recommended") } + l.filter { !$0.label.lowercased().contains("recommended") }).prefix(ways)) }
  private static let hint = Rx(#"\s*[\(\[]\s*recommended\s*[\)\]]\s*"#, .caseInsensitive); static func tidy(_ s: String) -> String { let t = hint.replace(s, " ").trimmingCharacters(in: .whitespaces); return t.isEmpty ? s : t }
}
