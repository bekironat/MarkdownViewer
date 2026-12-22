import Foundation

/// Rules for Markdown documents that live on the web: which URLs point at Markdown,
/// how to turn a hosting site's page URL into the raw file, and how links inside a
/// remote document resolve.
public enum RemoteMarkdown {
    /// File extensions treated as Markdown.
    public static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdx"]

    /// Whether `url` is an http(s) address rather than a local file.
    public static func isRemote(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// The raw Markdown URL for `url` if it points at a Markdown document, otherwise nil.
    /// Understands GitHub/GitLab "blob" pages, repository roots and folders (their README),
    /// and plain URLs ending in a Markdown extension. The fragment is dropped; read it from the input.
    public static func documentURL(for url: URL) -> URL? {
        guard isRemote(url), let host = url.host?.lowercased() else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }

        if host == "github.com" || host == "www.github.com" {
            // /owner/repo                         → README at HEAD
            // /owner/repo/blob/ref/path.md        → raw file
            // /owner/repo/tree/ref[/dir]          → README in that folder
            guard parts.count >= 2 else { return nil }
            let owner = parts[0], repo = parts[1]
            if parts.count == 2 {
                return rawGitHub(owner, repo, ref: "HEAD", path: ["README.md"])
            }
            guard parts.count >= 4 else { return nil }
            let ref = parts[3], rest = Array(parts.dropFirst(4))
            switch parts[2] {
            case "blob", "raw":
                guard let last = rest.last, isMarkdownName(last) else { return nil }
                return rawGitHub(owner, repo, ref: ref, path: rest)
            case "tree":
                return rawGitHub(owner, repo, ref: ref, path: rest + ["README.md"])
            default:
                return nil
            }
        }

        if host == "gitlab.com", let dash = parts.firstIndex(of: "-"), dash + 2 < parts.count,
           parts[dash + 1] == "blob" || parts[dash + 1] == "raw" {
            guard let last = parts.last, isMarkdownName(last) else { return nil }
            var rawParts = parts
            rawParts[dash + 1] = "raw"
            return build(url, path: rawParts)
        }

        guard let last = parts.last, isMarkdownName(last) else { return nil }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        return components?.url
    }

    /// Resolves a link destination found inside a remote document. Handles GitHub's
    /// repository-root-relative links (`/docs/x.md`), which on raw.githubusercontent.com
    /// must keep the `owner/repo/ref` prefix.
    public static func resolve(_ destination: String, against base: URL) -> URL? {
        let trimmed = destination.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if let absolute = URL(string: trimmed), absolute.scheme != nil { return absolute }
        // Escapes the author already wrote (`my%20file.md`) stay as they are.
        let encoded = (trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed.union(["#"])) ?? trimmed)
            .replacing(/%25(?=[0-9A-Fa-f]{2})/, with: "%")
        if trimmed.hasPrefix("/"), !trimmed.hasPrefix("//"), base.host?.lowercased() == "raw.githubusercontent.com" {
            let prefix = base.pathComponents.filter { $0 != "/" }.prefix(3)   // owner, repo, ref
            if prefix.count == 3 {
                return URL(string: "/" + prefix.joined(separator: "/") + encoded, relativeTo: base)?.absoluteURL
            }
        }
        return URL(string: encoded, relativeTo: base)?.absoluteURL
    }

    /// The page to show in a browser for a raw file that isn't Markdown (e.g. a source file
    /// linked from a README), so it opens on GitHub rather than as plain text.
    public static func browserURL(for url: URL) -> URL {
        guard url.host?.lowercased() == "raw.githubusercontent.com" else { return url }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 4 else { return url }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "github.com"
        components.path = "/" + ([parts[0], parts[1], "blob"] + parts[2...]).joined(separator: "/")
        components.fragment = url.fragment
        return components.url ?? url
    }

    /// Image sources: GitHub "blob" image pages become raw files so they load.
    public static func imageURL(_ source: String, base: URL?) -> URL? {
        let url: URL?
        if let base, isRemote(base) { url = resolve(source, against: base) } else { url = URL(string: source) }
        guard let url, isRemote(url) else { return nil }
        if url.host?.lowercased() == "github.com" {
            let parts = url.pathComponents.filter { $0 != "/" }
            if parts.count >= 5, parts[2] == "blob" || parts[2] == "raw" {
                return rawGitHub(parts[0], parts[1], ref: parts[3], path: Array(parts.dropFirst(4)))
            }
        }
        return url
    }

    static func isMarkdownName(_ name: String) -> Bool {
        guard let dot = name.lastIndex(of: ".") else { return false }
        return markdownExtensions.contains(name[name.index(after: dot)...].lowercased())
    }

    private static func rawGitHub(_ owner: String, _ repo: String, ref: String, path: [String]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "raw.githubusercontent.com"
        components.path = "/" + ([owner, repo, ref] + path).joined(separator: "/")
        return components.url
    }

    private static func build(_ url: URL, path: [String]) -> URL? {
        var components = URLComponents()
        components.scheme = url.scheme
        components.host = url.host
        components.port = url.port
        components.path = "/" + path.joined(separator: "/")
        return components.url
    }
}
