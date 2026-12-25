import Foundation

/// Which icon a file gets. Everything not named here gets a plain page.
public enum FileIcon {
  private static let ends: [String: String] = { var m: [String: String] = [:]
    for (i, e) in ["worm": "py pyi pyw", "js": "js mjs cjs jsx", "ts": "ts tsx mts cts", "bird": "swift", "braces": "json jsonc json5 yaml yml toml ini cfg conf env plist xml lock properties xcconfig", "markdown": "md markdown mdx", "notebook-text": "ipynb", "image": "png jpg jpeg gif svg webp avif heic ico icns bmp tif tiff",
      "database": "csv tsv parquet sql sqlite sqlite3 db xls xlsx jsonl ndjson arrow feather npy npz h5 pkl", "square-terminal": "sh bash zsh fish command ps1 bat"] { for x in e.split(separator: " ") { m[String(x)] = i } }; return m }()
  private static let code: Set<String> = ["worm", "js", "ts", "bird"]
  public static func name(_ file: String, dir: Bool = false, open: Bool = false) -> String {
    if dir { return open ? "folder-open" : "folder" }; let whole = (file as NSString).lastPathComponent, n = whole.lowercased(), stem = (n as NSString).deletingPathExtension, i = ends[(n as NSString).pathExtension]
    // Instructions for agents. A company's own file gets its logo, AGENTS.md belongs to all of them.
    if let l = ["claude.md": "logo-claude", "claude.local.md": "logo-claude", "gemini.md": "logo-gemini", "agents.md": "bot", "agents.override.md": "bot"][n] { return l }
    if n.hasPrefix("dockerfile") || n == ".dockerignore" || stem.hasPrefix("docker-compose") || (stem == "compose" && i == "braces") { return "container" }
    if [".gitignore", ".gitattributes", ".gitmodules", ".gitkeep", ".mailmap"].contains(n) { return "git-branch" }
    if ["license", "licence", "copying", "notice"].contains(where: { stem == $0 || stem.hasPrefix($0 + "-") || stem.hasSuffix("-" + $0) }) { return "scale" }
    if stem.hasSuffix(".test") || stem.hasSuffix(".spec") || (i.map(code.contains) == true && (stem == "test" || stem == "tests" || stem.hasPrefix("test_") || stem.hasSuffix("_test") || (whole as NSString).deletingPathExtension.hasSuffix("Tests"))) { return "flask-conical" }
    if [".zshrc", ".bashrc", ".zprofile", ".bash_profile", ".profile", ".zshenv"].contains(n) { return "square-terminal" }
    if n == ".env" || n.hasPrefix(".env.") || n == ".editorconfig" || (n.hasPrefix(".") && n.hasSuffix("rc")) { return "braces" }
    return i ?? "file"
  }
}
