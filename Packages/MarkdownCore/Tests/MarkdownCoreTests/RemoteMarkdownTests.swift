import Foundation
import Testing
@testable import MarkdownCore

@Suite("Remote Markdown URLs")
struct RemoteMarkdownTests {
    func doc(_ s: String) -> String? { RemoteMarkdown.documentURL(for: URL(string: s)!)?.absoluteString }

    @Test func githubBlobBecomesRaw() {
        #expect(doc("https://github.com/apple/swift/blob/main/docs/README.md")
                == "https://raw.githubusercontent.com/apple/swift/main/docs/README.md")
        #expect(doc("https://github.com/apple/swift/blob/main/docs/README.md#building")
                == "https://raw.githubusercontent.com/apple/swift/main/docs/README.md")
    }

    @Test func githubRepoAndFolderOpenTheirReadme() {
        #expect(doc("https://github.com/apple/swift") == "https://raw.githubusercontent.com/apple/swift/HEAD/README.md")
        #expect(doc("https://github.com/apple/swift/tree/main/docs")
                == "https://raw.githubusercontent.com/apple/swift/main/docs/README.md")
    }

    @Test func nonMarkdownLinksAreNotDocuments() {
        #expect(doc("https://github.com/apple/swift/blob/main/Package.swift") == nil)
        #expect(doc("https://github.com/apple/swift/issues") == nil)
        #expect(doc("https://www.swift.org/documentation/") == nil)
        #expect(doc("file:///tmp/a.md") == nil)
    }

    @Test func plainAndGitLabUrls() {
        #expect(doc("https://example.com/notes/guide.markdown?x=1") == "https://example.com/notes/guide.markdown?x=1")
        #expect(doc("https://gitlab.com/group/proj/-/blob/main/README.md")
                == "https://gitlab.com/group/proj/-/raw/main/README.md")
    }

    @Test func relativeLinksResolveAgainstRawBase() {
        let base = URL(string: "https://raw.githubusercontent.com/apple/swift/main/docs/README.md")!
        #expect(RemoteMarkdown.resolve("HowToGuides/GettingStarted.md", against: base)?.absoluteString
                == "https://raw.githubusercontent.com/apple/swift/main/docs/HowToGuides/GettingStarted.md")
        #expect(RemoteMarkdown.resolve("../CHANGELOG.md#swift-6", against: base)?.absoluteString
                == "https://raw.githubusercontent.com/apple/swift/main/CHANGELOG.md#swift-6")
        // GitHub treats "/x" as repository-root relative.
        #expect(RemoteMarkdown.resolve("/CONTRIBUTING.md", against: base)?.absoluteString
                == "https://raw.githubusercontent.com/apple/swift/main/CONTRIBUTING.md")
        // Escapes already in the link aren't escaped again.
        #expect(RemoteMarkdown.resolve("My%20Notes.md", against: base) == RemoteMarkdown.resolve("My Notes.md", against: base))
        #expect(RemoteMarkdown.resolve("My Notes.md", against: base)?.absoluteString
                == "https://raw.githubusercontent.com/apple/swift/main/docs/My%20Notes.md")
    }

    @Test func rawSourceFilesOpenOnGitHub() {
        let raw = URL(string: "https://raw.githubusercontent.com/apple/swift/main/Package.swift")!
        #expect(RemoteMarkdown.browserURL(for: raw).absoluteString == "https://github.com/apple/swift/blob/main/Package.swift")
    }

    @Test func images() {
        let base = URL(string: "https://raw.githubusercontent.com/o/r/main/README.md")!
        #expect(RemoteMarkdown.imageURL("assets/logo.png", base: base)?.absoluteString
                == "https://raw.githubusercontent.com/o/r/main/assets/logo.png")
        #expect(RemoteMarkdown.imageURL("https://github.com/o/r/blob/main/a.png", base: nil)?.absoluteString
                == "https://raw.githubusercontent.com/o/r/main/a.png")
        #expect(RemoteMarkdown.imageURL("local.png", base: URL(fileURLWithPath: "/tmp/a.md")) == nil)
    }
}
