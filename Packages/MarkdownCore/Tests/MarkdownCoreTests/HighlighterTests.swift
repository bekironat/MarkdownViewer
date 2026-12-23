import Testing
@testable import MarkdownCore

@Suite("Syntax highlighting")
struct HighlighterTests {
    func kinds(_ code: String, _ lang: String) -> [String: TokenKind] {
        var map: [String: TokenKind] = [:]
        for seg in SyntaxHighlighter.highlight(code, language: lang) where seg.kind != .plain {
            map[seg.text.trimmingCharacters(in: .whitespaces)] = seg.kind
        }
        return map
    }

    @Test func roundTripsText() {
        let code = "fn main() {\n    let s = r#\"raw \"x\"\"#; // hi\n    println!(\"{}\", 'a');\n}"
        let joined = SyntaxHighlighter.highlight(code, language: "rust").map(\.text).joined()
        #expect(joined == code)
    }

    @Test func rust() {
        let k = kinds("#[derive(Debug)]\nfn longest<'a>(x: &'a str) -> Vec<u8> { vec![1]; Some(0x1F) }", "rust")
        #expect(k["#[derive(Debug)]"] == .attribute)
        #expect(k["fn"] == .keyword)
        #expect(k["'a"] == .lifetime)
        #expect(k["str"] == .type)
        #expect(k["vec!"] == .macro)
        #expect(k["0x1F"] == .number)
        #expect(k["longest"] == .function)
    }

    @Test func swift() {
        let k = kinds("@MainActor final class A { /* a /* nested */ b */ let x = #\"q\"# ; #if DEBUG\n}", "swift")
        #expect(k["@MainActor"] == .attribute)
        #expect(k["/* a /* nested */ b */"] == .comment)
        #expect(k["#\"q\"#"] == .string)
        #expect(k["#if"] == .preprocessor)
        #expect(k["A"] == .type)
    }

    @Test func bashAndJSON() {
        let b = kinds("$ cargo build --release # build\necho \"$HOME\"", "bash")
        #expect(b["cargo"] == .function)
        #expect(b["--release"] == .attribute)
        #expect(b["# build"] == .comment)
        let j = kinds("{\"name\": \"x\", \"n\": 1.5e3, \"ok\": true}", "json")
        #expect(j["\"name\""] == .property)
        #expect(j["\"x\""] == .string)
        #expect(j["1.5e3"] == .number)
    }

    @Test func csharpUnity() {
        let k = kinds("public class Player : MonoBehaviour { [SerializeField] float speed = 5f; void Update() { } }", "csharp")
        #expect(k["public"] == .keyword)
        #expect(k["MonoBehaviour"] == .type)
        #expect(k["float"] == .type)
        #expect(k["Update"] == .function)
        let g = kinds("var rb = GetComponent<Rigidbody>(); var v = new Vector3(0, 1, 0); Debug.Log(v);", "csharp")
        #expect(g["GetComponent"] == .function)
        #expect(g["Rigidbody"] == .type)
        #expect(g["Vector3"] == .type)
        #expect(g["Debug"] == .type)
        #expect(g["Log"] == .function)
    }

    @Test func unrealCpp() {
        let code = "UCLASS(Blueprintable)\nclass AMyActor : public AActor {\n    GENERATED_BODY()\n    UPROPERTY(EditAnywhere) int32 Health = 100;\n    UFUNCTION() void Fire();\n};\nUSTRUCT() struct FData { };"
        let k = kinds(code, "cpp")
        #expect(k["UCLASS"] == .macro)
        #expect(k["GENERATED_BODY"] == .macro)
        #expect(k["UPROPERTY"] == .macro)
        #expect(k["UFUNCTION"] == .macro)
        #expect(k["USTRUCT"] == .macro)
        #expect(k["int32"] == .type)
        #expect(k["AActor"] == .type)
        #expect(k["class"] == .keyword)
        #expect(SyntaxHighlighter.highlight(code, language: "unreal").map(\.text).joined() == code)
    }

    /// The kinds of every occurrence of `word`, in order.
    func occurrences(of word: String, in code: String) -> [TokenKind] {
        SyntaxHighlighter.highlight(code, language: "java").flatMap { segment in
            segment.text.split { !($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
                .filter { $0 == word }.map { _ in segment.kind }
        }
    }

    @Test func javaSealedTypesAndGuards() {
        let code = """
            sealed interface Shape permits
                Circle, Square {}
            public non-sealed class Square implements Shape {}
            switch (s) {
                case Circle c when c.r() > 1 -> 1;
                case Circle c when (c.r() > 0) -> 2;
                case Pair(int a, int b) when !(a > b) -> 3;
                case Circle _ when "x".equals(name) -> 4;
            }
            """
        #expect(occurrences(of: "permits", in: code) == [.keyword])
        #expect(occurrences(of: "non-sealed", in: code) == [.keyword])
        #expect(occurrences(of: "when", in: code) == [.keyword, .keyword, .keyword, .keyword])
        #expect(SyntaxHighlighter.highlight(code, language: "java").map(\.text).joined() == code)
    }

    @Test func javaModules() {
        let code = """
            import module java.net.http;
            open module com.acme.shop {
                requires transitive java.sql;
                exports com.acme.api to com.acme.web;
                opens com.acme.model;
                uses com.acme.Plugin;
                provides com.acme.Plugin with com.acme.Impl;
            }
            """
        for word in ["open", "requires", "transitive", "exports", "to", "opens", "uses", "provides", "with"] {
            #expect(occurrences(of: word, in: code) == [.keyword], "\(word)")
        }
        #expect(occurrences(of: "module", in: code) == [.keyword, .keyword])
    }

    /// The same words stay ordinary names everywhere else.
    @Test func javaContextualWordsAsNames() {
        let code = """
            // set up
            when(repo.find(1)).thenReturn(book);
            Mockito.when(repo.count()).thenReturn(2);
            return when(x);
            int permits = 3;
            var s = new Semaphore(permits);
            Instant to = from.plus(1), when = to;
            if (to instanceof Object || value == non - sealed) with(value).open();
            """
        for word in ["when", "permits", "to", "value", "with", "open"] {
            #expect(!occurrences(of: word, in: code).contains(.keyword), "\(word)")
        }
        #expect(occurrences(of: "when", in: code).prefix(3) == [.function, .function, .function])
    }

    @Test func gdscript() {
        let code = "class_name Player extends CharacterBody2D\n@export var speed: float = 300.0 # px/s\nfunc _physics_process(delta: float) -> void:\n\tvelocity = Vector2.ZERO\n\tawait get_tree().process_frame\n\tvar s := \"\"\"doc\"\"\""
        let k = kinds(code, "gdscript")
        #expect(k["class_name"] == .keyword)
        #expect(k["extends"] == .keyword)
        #expect(k["@export"] == .attribute)
        #expect(k["func"] == .keyword)
        #expect(k["await"] == .keyword)
        #expect(k["CharacterBody2D"] == .type)
        #expect(k["Vector2"] == .type)
        #expect(k["float"] == .type)
        #expect(k["# px/s"] == .comment)
        #expect(k["300.0"] == .number)
        #expect(k["_physics_process"] == .function)
        #expect(k["\"\"\"doc\"\"\""] == .string)
        #expect(SyntaxHighlighter.highlight(code, language: "gd").map(\.text).joined() == code)
    }

    @Test func hlsl() {
        let k = kinds("cbuffer PerFrame : register(b0) { float4x4 ViewProj; };\nTexture2D Albedo;\nfloat4 PS(float2 uv : TEXCOORD0) : SV_Target { return Albedo.Sample(Samp, uv); } // pixel", "hlsl")
        #expect(k["cbuffer"] == .keyword)
        #expect(k["register"] == .keyword)
        #expect(k["float4x4"] == .type)
        #expect(k["float4"] == .type)
        #expect(k["Texture2D"] == .type)
        #expect(k["Sample"] == .function)
        #expect(k["// pixel"] == .comment)
    }

    @Test func glslAndGodotShaders() {
        let g = kinds("#version 450\nlayout(location = 0) in vec3 pos;\nuniform mat4 mvp;\nvoid main() { gl_Position = mvp * vec4(pos, 1.0); }", "glsl")
        #expect(g["#version 450"] == .preprocessor)
        #expect(g["layout"] == .keyword)
        #expect(g["uniform"] == .keyword)
        #expect(g["vec3"] == .type)
        #expect(g["mat4"] == .type)
        #expect(g["1.0"] == .number)
        let d = kinds("shader_type canvas_item;\nuniform vec4 tint : source_color;\nvoid fragment() { COLOR *= tint; }", "gdshader")
        #expect(d["shader_type"] == .keyword)
        #expect(d["source_color"] == .keyword)
        #expect(d["vec4"] == .type)
    }

    @Test func luaForDefold() {
        let code = "--[[ block\ncomment ]]\nlocal M = {}\nfunction init(self)\n    msg.post(\".\", \"acquire_input_focus\") -- focus\n    self.speed = 200\nend"
        let k = kinds(code, "lua")
        #expect(k["--[[ block\ncomment ]]"] == .comment)
        #expect(k["local"] == .keyword)
        #expect(k["function"] == .keyword)
        #expect(k["end"] == .keyword)
        #expect(k["self"] == .keyword)
        #expect(k["post"] == .function)
        #expect(k["\"acquire_input_focus\""] == .string)
        #expect(k["-- focus"] == .comment)
        #expect(k["200"] == .number)
        #expect(SyntaxHighlighter.highlight(code, language: "lua").map(\.text).joined() == code)
    }

    @Test func iniAndShellForEngineConfig() {
        let i = kinds("[/Script/Engine.RendererSettings]\nr.DefaultFeature.AntiAliasing=2 ; TAA", "ini")
        #expect(i.values.contains(.meta) || i.values.contains(.tag) || i.values.contains(.property))
        let b = kinds("godot --headless --export-release \"Web\" build/index.html", "bash")
        #expect(b["godot"] == .function)
        #expect(b["--headless"] == .attribute)
    }

    @Test func plainTextIsUntouched() {
        #expect(SyntaxHighlighter.highlight("let x = 1", language: "text") == [HighlightSegment(text: "let x = 1", kind: .plain)])
    }
}
