import MarkdownCore
@testable import MarkdownRendering
import SwiftUI
import Testing

/// Records which renderer produced a view.
@MainActor
final class Calls {
    var names: [String] = []
}

@Suite("Custom renderers")
@MainActor
struct CustomRendererTests {
    let chart = MarkdownBlock.codeBlock(language: "chart", code: "a,1\nb,2")
    let swift = MarkdownBlock.codeBlock(language: "swift", code: "let x = 1")
    let paragraph = MarkdownBlock.paragraph([.text("Hi")])

    @Test func noRenderersKeepsBuiltInViews() {
        let renderers = MarkdownRenderers()
        #expect(renderers.isEmpty)
        #expect(renderers.view(for: chart) == nil)
    }

    @Test func codeRendererMatchesItsLanguagesOnly() {
        nonisolated(unsafe) var seen: [MarkdownCodeBlock] = []
        var renderers = MarkdownRenderers()
        renderers.setCodeRenderer(for: ["Chart", "plot"]) { block in seen.append(block); return AnyView(EmptyView()) }
        #expect(renderers.view(for: chart) != nil)
        #expect(seen == [MarkdownCodeBlock(language: "chart", code: "a,1\nb,2")])
        #expect(renderers.view(for: .codeBlock(language: "plot", code: "")) != nil)
        #expect(renderers.view(for: swift) == nil)
        #expect(renderers.view(for: .codeBlock(language: nil, code: "x")) == nil)
        #expect(renderers.view(for: paragraph) == nil)
    }

    @Test func laterRenderersWin() {
        let calls = Calls()
        var renderers = MarkdownRenderers()
        renderers.setCodeRenderer(for: ["chart"]) { _ in calls.names.append("outer code"); return AnyView(EmptyView()) }
        renderers.setCodeRenderer(for: ["chart"]) { _ in calls.names.append("inner code"); return AnyView(EmptyView()) }
        _ = renderers.view(for: chart)
        #expect(calls.names == ["inner code"])

        calls.names = []
        renderers.addBlockRenderer { _ in calls.names.append("outer block"); return AnyView(EmptyView()) }
        renderers.addBlockRenderer { block in
            calls.names.append("inner block")
            guard case .paragraph = block else { return nil }
            return AnyView(EmptyView())
        }
        _ = renderers.view(for: paragraph)
        #expect(calls.names == ["inner block"])
        calls.names = []
        _ = renderers.view(for: chart)   // inner declines, outer block renderer takes it before the code renderer
        #expect(calls.names == ["inner block", "outer block"])
    }

    /// The modifiers put renderers in the environment, and they reach blocks nested in a list.
    @Test func modifiersReachNestedBlocks() {
        let calls = Calls()
        let document = MarkdownParser.parse("- item\n\n  ```chart\n  a,1\n  ```\n\n```swift\nlet x = 1\n```\n")
        let view = VStack {
            ForEach(Array(document.blocks.enumerated()), id: \.offset) { _, block in BlockView(block: block) }
        }
        .markdownCodeBlockRenderer(for: "chart") { block in
            let _ = calls.names.append("chart: \(block.code)")
            Text(block.code)
        }
        .markdownBlockRenderer { block in
            if case .codeBlock("swift", _) = block { calls.names.append("swift") }
            return nil
        }
        .frame(width: 300)
        #expect(ImageRenderer(content: view).cgImage != nil)
        #expect(calls.names.contains("chart: a,1"))
        #expect(calls.names.contains("swift"))
    }

    @Test func defaultBlockViewSkipsBlockRenderers() {
        let calls = Calls()
        let view = DefaultBlockView(block: paragraph)
            .markdownBlockRenderer { _ in calls.names.append("custom"); return nil }
            .frame(width: 300)
        #expect(ImageRenderer(content: view).cgImage != nil)
        #expect(calls.names.isEmpty)
    }
}
