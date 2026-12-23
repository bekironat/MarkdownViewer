import Foundation

struct LanguageSpec: Sendable {
    enum LineBased: Sendable { case none, diff }

    var name: String
    var keywords: Set<String> = []
    /// Words that are keywords only in certain places and ordinary names elsewhere, such as Java's
    /// `permits` and `when`. See `Tokenizer.isContextualKeyword`.
    var contextualKeywords: Set<String> = []
    var types: Set<String> = []
    var literals: Set<String> = []
    /// Words shown as macros, such as Unreal's `UCLASS` and `GENERATED_BODY`.
    var macros: Set<String> = []
    var lineComments: [String] = []
    var blockComment: (String, String)?
    var nestedComments = false
    var stringQuotes: Set<Unicode.Scalar> = ["\""]
    var tripleQuotes = false
    var backslashEscapes = true
    var charLiterals = false
    var lifetimes = false
    var rustStrings = false
    var swiftRawStrings = false
    var pythonPrefixes = false
    var attributePrefix: Character?
    var rustAttributes = false
    var cPreprocessor = false
    var hashDirectives = false
    var macroBang = false
    var dollarVariables = false
    var capitalizedTypes = false
    /// A capitalized word followed by `(` or a generic call is a method (C#'s `Update()`,
    /// `GetComponent<Rigidbody>()`), not a type.
    var pascalCaseFunctions = false
    var genericCalls = false
    var caseInsensitive = false
    var dashInIdentifiers = false
    var hashCommentNeedsBoundary = false
    var stringKeys = false
    var keyKeys = false
    var markupTags = false
    var lineBased: LineBased = .none

    static func spec(for language: String?) -> LanguageSpec? {
        guard let raw = language?.lowercased(), !raw.isEmpty else { return generic }
        switch raw {
        case "swift": return swift
        case "rust", "rs": return rust
        case "kotlin", "kt", "kts": return kotlin
        case "java": return java
        case "c", "h": return c
        case "hlsl", "fx", "cginc", "usf", "ush": return hlsl
        case "glsl", "vert", "frag", "gdshader", "gdshaderinc": return glsl
        case "gdscript", "gd": return gdscript
        case "cpp", "c++", "cc", "cxx", "hpp", "objc", "objective-c", "objectivec", "objcpp", "metal", "cuda", "unreal", "ue", "ue5":
            var spec = cpp
            if raw == "metal" { spec.name = "Metal"; spec.types.formUnion(metalTypes) }
            if raw.hasPrefix("obj") { spec.name = "Objective-C"; spec.attributePrefix = "@" }
            return spec
        case "python", "py", "python3": return python
        case "javascript", "js", "jsx", "mjs", "cjs": return javascript
        case "typescript", "ts", "tsx": return typescript
        case "go", "golang": return go
        case "bash", "sh", "shell", "zsh", "console", "shell-session", "terminal", "fish": return bash
        case "json", "jsonc", "json5": return json
        case "toml": return toml
        case "ini", "cfg", "conf", "properties": var t = toml; t.name = "INI"; return t
        case "yaml", "yml": return yaml
        case "sql", "postgres", "postgresql", "mysql", "sqlite": return sql
        case "wat", "wast", "wasm": return wat
        case "html", "xml", "svg", "plist", "xhtml", "vue": return markup
        case "css", "scss", "less": return css
        case "ruby", "rb": return ruby
        case "diff", "patch": return LanguageSpec(name: "Diff", lineBased: .diff)
        case "dockerfile", "docker": return dockerfile
        case "makefile", "make", "cmake": var b = bash; b.name = "Makefile"; return b
        case "csharp", "c#", "cs": return csharp
        case "php": return php
        case "dart": return dart
        case "lua": return lua
        case "haskell", "hs": return haskell
        case "scala", "sc": return scala
        case "elixir", "ex", "exs": return elixir
        case "r": return r
        case "powershell", "ps1", "pwsh", "ps": return powershell
        case "zig": return zig
        case "julia", "jl": return julia
        case "perl", "pl": return perl
        case "groovy", "gradle": return groovy
        case "graphql", "gql": return graphql
        case "protobuf", "proto": return protobuf
        case "text", "txt", "plaintext", "plain", "none", "output", "log", "ascii", "mermaid", "markdown", "md":
            return nil
        default: return generic
        }
    }

    // MARK: Definitions

    static let generic = LanguageSpec(
        name: "Code", lineComments: ["//", "#"], blockComment: ("/*", "*/"),
        stringQuotes: ["\"", "'", "`"], hashCommentNeedsBoundary: true
    )

    static let swift = LanguageSpec(
        name: "Swift",
        keywords: [
            "actor", "any", "as", "associatedtype", "async", "await", "borrowing", "break", "case", "catch", "class",
            "consume", "consuming", "continue", "convenience", "copy", "default", "defer", "deinit", "didSet", "discard",
            "do", "dynamic", "each", "else", "enum", "extension", "fallthrough", "fileprivate", "final", "for", "func",
            "get", "guard", "if", "import", "in", "indirect", "infix", "init", "inout", "internal", "is", "isolated",
            "lazy", "let", "macro", "mutating", "nonisolated", "nonmutating", "open", "operator", "optional", "override",
            "package", "postfix", "precedencegroup", "prefix", "private", "protocol", "public", "repeat", "required",
            "rethrows", "return", "sending", "set", "some", "static", "struct", "subscript", "super", "switch", "throw",
            "throws", "try", "typealias", "unowned", "var", "weak", "where", "while", "willSet", "Self", "self",
            "inline", "then", "_",
        ],
        types: [
            "Int", "Int8", "Int16", "Int32", "Int64", "Int128", "UInt", "UInt8", "UInt16", "UInt32", "UInt64", "UInt128",
            "Double", "Float", "Float16", "Bool", "String", "Character", "Substring", "Array", "Dictionary", "Set",
            "Optional", "Result", "Never", "Void", "Any", "AnyObject", "Error", "Task", "Sendable", "Equatable",
            "Hashable", "Codable", "Identifiable", "Comparable", "Sequence", "Collection", "Span", "InlineArray",
        ],
        literals: ["true", "false", "nil"],
        lineComments: ["//"], blockComment: ("/*", "*/"), nestedComments: true,
        tripleQuotes: true, swiftRawStrings: true, attributePrefix: "@", hashDirectives: true,
        capitalizedTypes: true
    )

    static let rust = LanguageSpec(
        name: "Rust",
        keywords: [
            "as", "async", "await", "break", "const", "continue", "crate", "dyn", "else", "enum", "extern", "fn", "for",
            "gen", "if", "impl", "in", "let", "loop", "match", "mod", "move", "mut", "pub", "ref", "return", "self", "Self",
            "static", "struct", "super", "trait", "type", "union", "unsafe", "use", "where", "while", "yield", "macro_rules",
        ],
        types: [
            "i8", "i16", "i32", "i64", "i128", "isize", "u8", "u16", "u32", "u64", "u128", "usize", "f32", "f64", "bool",
            "char", "str", "String", "Vec", "Option", "Result", "Box", "Rc", "Arc", "RefCell", "Cell", "Mutex", "RwLock",
            "HashMap", "HashSet", "BTreeMap", "BTreeSet", "VecDeque", "Some", "None", "Ok", "Err",
        ],
        literals: ["true", "false"],
        lineComments: ["//"], blockComment: ("/*", "*/"), nestedComments: true,
        charLiterals: true, lifetimes: true, rustStrings: true, rustAttributes: true, macroBang: true,
        capitalizedTypes: true, genericCalls: true
    )

    static let kotlin = LanguageSpec(
        name: "Kotlin",
        keywords: [
            "abstract", "actual", "annotation", "as", "break", "by", "catch", "class", "companion", "const", "constructor",
            "continue", "crossinline", "data", "do", "else", "enum", "expect", "external", "final", "finally", "for", "fun",
            "get", "if", "import", "in", "infix", "init", "inline", "inner", "interface", "internal", "is", "lateinit",
            "noinline", "object", "open", "operator", "out", "override", "package", "private", "protected", "public",
            "reified", "return", "sealed", "set", "super", "suspend", "tailrec", "this", "throw", "try", "typealias",
            "val", "value", "var", "vararg", "when", "where", "while",
        ],
        types: ["Int", "Long", "Short", "Byte", "Double", "Float", "Boolean", "Char", "String", "Unit", "Any", "Nothing", "List", "Map", "Set"],
        literals: ["true", "false", "null"],
        lineComments: ["//"], blockComment: ("/*", "*/"), nestedComments: true,
        tripleQuotes: true, charLiterals: true, attributePrefix: "@", dollarVariables: true, capitalizedTypes: true
    )

    static let java = LanguageSpec(
        name: "Java",
        keywords: [
            "abstract", "assert", "break", "case", "catch", "class", "const", "continue", "default", "do", "else", "enum",
            "extends", "final", "finally", "for", "goto", "if", "implements", "import", "instanceof", "interface", "native",
            "new", "package", "private", "protected", "public", "record", "return", "sealed", "static", "super", "switch",
            "synchronized", "this", "throw", "throws", "transient", "try", "var", "void", "volatile", "while", "yield",
        ],
        contextualKeywords: [
            "permits", "when", "non-sealed", "value",
            // module-info.java and `import module`
            "module", "open", "requires", "transitive", "exports", "opens", "to", "uses", "provides", "with",
        ],
        types: ["int", "long", "short", "byte", "double", "float", "boolean", "char", "String", "Object"],
        literals: ["true", "false", "null"],
        lineComments: ["//"], blockComment: ("/*", "*/"), tripleQuotes: true, charLiterals: true,
        attributePrefix: "@", capitalizedTypes: true
    )

    static let cKeywords: Set<String> = [
        "auto", "break", "case", "const", "continue", "default", "do", "else", "enum", "extern", "for", "goto", "if",
        "inline", "register", "restrict", "return", "sizeof", "static", "struct", "switch", "typedef", "union",
        "volatile", "while", "_Atomic", "_Bool", "_Static_assert", "_Thread_local", "alignas", "alignof",
    ]
    static let cTypes: Set<String> = [
        "void", "char", "short", "int", "long", "float", "double", "signed", "unsigned", "bool", "size_t", "ssize_t",
        "int8_t", "int16_t", "int32_t", "int64_t", "uint8_t", "uint16_t", "uint32_t", "uint64_t", "uintptr_t", "intptr_t",
        "FILE", "off_t", "pid_t",
    ]

    static let c = LanguageSpec(
        name: "C", keywords: cKeywords, types: cTypes, literals: ["true", "false", "NULL"],
        lineComments: ["//"], blockComment: ("/*", "*/"), charLiterals: true, cPreprocessor: true
    )

    static let cpp = LanguageSpec(
        name: "C++",
        keywords: cKeywords.union([
            "class", "namespace", "template", "typename", "public", "private", "protected", "virtual", "override",
            "final", "new", "delete", "this", "using", "try", "catch", "throw", "noexcept", "constexpr", "consteval",
            "constinit", "decltype", "explicit", "friend", "mutable", "operator", "static_cast", "dynamic_cast",
            "reinterpret_cast", "const_cast", "co_await", "co_return", "co_yield", "concept", "requires",
            "kernel", "vertex", "fragment", "device", "constant", "threadgroup", "thread",
        ]),
        types: cTypes.union(["std", "string", "vector", "unique_ptr", "shared_ptr", "auto", "nullptr_t"]).union(unrealTypes),
        literals: ["true", "false", "nullptr", "NULL"],
        macros: unrealMacros,
        lineComments: ["//"], blockComment: ("/*", "*/"), charLiterals: true, cPreprocessor: true,
        capitalizedTypes: true
    )

    /// Unreal Engine's reflection and logging macros.
    static let unrealMacros: Set<String> = [
        "UCLASS", "USTRUCT", "UENUM", "UINTERFACE", "UPROPERTY", "UFUNCTION", "UPARAM", "UMETA", "UDELEGATE",
        "GENERATED_BODY", "GENERATED_UCLASS_BODY", "GENERATED_USTRUCT_BODY", "GENERATED_IINTERFACE_BODY",
        "TEXT", "UE_LOG", "DECLARE_LOG_CATEGORY_EXTERN", "DEFINE_LOG_CATEGORY", "DECLARE_DYNAMIC_MULTICAST_DELEGATE",
        "DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam", "DECLARE_DYNAMIC_MULTICAST_DELEGATE_TwoParams",
        "DECLARE_DELEGATE", "DECLARE_MULTICAST_DELEGATE", "check", "checkf", "ensure", "ensureMsgf", "verify",
        "FORCEINLINE", "UE_API",
    ]
    /// Unreal Engine's sized integer types (`FString`, `TArray` and friends are capitalized types already).
    static let unrealTypes: Set<String> = ["int8", "int16", "int32", "int64", "uint8", "uint16", "uint32", "uint64", "TCHAR"]

    static let shaderKeywords: Set<String> = [
        "break", "case", "const", "continue", "default", "discard", "do", "else", "for", "if", "in", "inout", "out",
        "return", "static", "struct", "switch", "uniform", "while",
    ]

    static let hlsl = LanguageSpec(
        name: "HLSL",
        keywords: shaderKeywords.union([
            "cbuffer", "tbuffer", "register", "packoffset", "groupshared", "nointerpolation", "linear", "centroid",
            "noperspective", "precise", "row_major", "column_major", "typedef", "namespace",
        ]),
        types: [
            "void", "bool", "int", "uint", "half", "float", "double", "min16float", "min10float", "min16int",
            "bool2", "bool3", "bool4", "int2", "int3", "int4", "uint2", "uint3", "uint4", "half2", "half3", "half4",
            "float2", "float3", "float4", "float2x2", "float3x3", "float4x4", "float3x4", "float4x3", "half3x3", "half4x4",
            "Texture2D", "Texture3D", "TextureCube", "Texture2DArray", "RWTexture2D", "SamplerState",
            "SamplerComparisonState", "StructuredBuffer", "RWStructuredBuffer", "ByteAddressBuffer", "Buffer",
            "sampler2D", "samplerCUBE", "fixed", "fixed2", "fixed3", "fixed4",
        ],
        literals: ["true", "false"],
        lineComments: ["//"], blockComment: ("/*", "*/"), cPreprocessor: true, capitalizedTypes: true
    )

    static let glsl = LanguageSpec(
        name: "GLSL",
        keywords: shaderKeywords.union([
            "layout", "attribute", "varying", "flat", "smooth", "noperspective", "centroid", "invariant", "precision",
            "highp", "mediump", "lowp", "buffer", "shared", "coherent", "readonly", "writeonly",
            // Godot shading language (.gdshader)
            "shader_type", "render_mode", "instance", "global", "group_uniforms", "hint_range",
            "source_color", "hint_normal", "filter_linear", "filter_nearest", "repeat_enable", "repeat_disable",
        ]),
        types: [
            "void", "bool", "int", "uint", "float", "double", "vec2", "vec3", "vec4", "ivec2", "ivec3", "ivec4",
            "uvec2", "uvec3", "uvec4", "bvec2", "bvec3", "bvec4", "dvec2", "dvec3", "dvec4", "mat2", "mat3", "mat4",
            "mat2x3", "mat3x4", "mat4x3", "sampler2D", "sampler3D", "samplerCube", "sampler2DArray", "isampler2D",
            "usampler2D", "image2D",
        ],
        literals: ["true", "false"],
        lineComments: ["//"], blockComment: ("/*", "*/"), cPreprocessor: true
    )

    static let gdscript = LanguageSpec(
        name: "GDScript",
        keywords: [
            "and", "as", "assert", "await", "break", "breakpoint", "class", "class_name", "const", "continue", "elif",
            "else", "enum", "extends", "for", "func", "if", "in", "is", "match", "not", "or", "pass", "preload",
            "return", "self", "signal", "static", "super", "var", "when", "while", "yield", "get", "set",
        ],
        types: [
            "void", "bool", "int", "float", "String", "StringName", "NodePath", "Array", "Dictionary", "Variant",
            "Callable", "Signal", "Object", "Vector2", "Vector2i", "Vector3", "Vector3i", "Vector4", "Color", "Rect2",
            "Transform2D", "Transform3D", "Basis", "Quaternion", "PackedStringArray", "PackedFloat32Array",
            "PackedInt32Array", "PackedVector2Array", "PackedByteArray",
        ],
        literals: ["true", "false", "null", "PI", "TAU", "INF", "NAN"],
        lineComments: ["#"], stringQuotes: ["\"", "'"], tripleQuotes: true, attributePrefix: "@",
        capitalizedTypes: true
    )

    static let metalTypes: Set<String> = [
        "float2", "float3", "float4", "half", "half2", "half3", "half4", "int2", "int3", "int4", "uint2", "uint3",
        "uint4", "float2x2", "float3x3", "float4x4", "texture2d", "sampler", "access",
    ]

    static let python = LanguageSpec(
        name: "Python",
        keywords: [
            "and", "as", "assert", "async", "await", "break", "class", "continue", "def", "del", "elif", "else", "except",
            "finally", "for", "from", "global", "if", "import", "in", "is", "lambda", "match", "case", "nonlocal", "not",
            "or", "pass", "raise", "return", "try", "while", "with", "yield", "self",
        ],
        types: ["int", "float", "str", "bool", "list", "dict", "set", "tuple", "bytes", "object", "type"],
        literals: ["True", "False", "None"],
        lineComments: ["#"], stringQuotes: ["\"", "'"], tripleQuotes: true, pythonPrefixes: true,
        attributePrefix: "@", capitalizedTypes: true
    )

    static let jsKeywords: Set<String> = [
        "async", "await", "break", "case", "catch", "class", "const", "continue", "debugger", "default", "delete", "do",
        "else", "export", "extends", "finally", "for", "from", "function", "if", "import", "in", "instanceof", "let",
        "new", "of", "return", "static", "super", "switch", "this", "throw", "try", "typeof", "var", "void", "while",
        "with", "yield", "get", "set",
    ]

    static let javascript = LanguageSpec(
        name: "JavaScript", keywords: jsKeywords, literals: ["true", "false", "null", "undefined", "NaN"],
        lineComments: ["//"], blockComment: ("/*", "*/"), stringQuotes: ["\"", "'", "`"],
        attributePrefix: "@", capitalizedTypes: true
    )

    static let typescript = LanguageSpec(
        name: "TypeScript",
        keywords: jsKeywords.union(["interface", "type", "enum", "implements", "private", "public", "protected",
                                    "readonly", "declare", "namespace", "abstract", "as", "satisfies", "keyof", "infer"]),
        types: ["string", "number", "boolean", "any", "unknown", "never", "void", "object", "bigint", "symbol"],
        literals: ["true", "false", "null", "undefined"],
        lineComments: ["//"], blockComment: ("/*", "*/"), stringQuotes: ["\"", "'", "`"],
        attributePrefix: "@", capitalizedTypes: true
    )

    static let go = LanguageSpec(
        name: "Go",
        keywords: [
            "break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough", "for", "func", "go",
            "goto", "if", "import", "interface", "map", "package", "range", "return", "select", "struct", "switch", "type", "var",
        ],
        types: ["int", "int8", "int16", "int32", "int64", "uint", "uint8", "uint16", "uint32", "uint64", "float32",
                "float64", "string", "bool", "byte", "rune", "error", "any"],
        literals: ["true", "false", "nil", "iota"],
        lineComments: ["//"], blockComment: ("/*", "*/"), stringQuotes: ["\"", "`"], charLiterals: true,
        capitalizedTypes: true
    )

    static let bash = LanguageSpec(
        name: "Bash",
        keywords: ["if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done", "case", "esac", "in",
                   "function", "return", "export", "local", "readonly", "set", "unset", "source", "alias", "sudo"],
        lineComments: ["#"], stringQuotes: ["\"", "'"], dollarVariables: true, dashInIdentifiers: true,
        hashCommentNeedsBoundary: true
    )

    static let json = LanguageSpec(
        name: "JSON", literals: ["true", "false", "null"], lineComments: ["//"], blockComment: ("/*", "*/"),
        stringKeys: true
    )

    static let toml = LanguageSpec(
        name: "TOML", literals: ["true", "false"], lineComments: ["#"], stringQuotes: ["\"", "'"], tripleQuotes: true,
        dashInIdentifiers: true, stringKeys: true, keyKeys: true
    )

    static let yaml = LanguageSpec(
        name: "YAML", literals: ["true", "false", "null", "yes", "no", "on", "off", "~"], lineComments: ["#"],
        stringQuotes: ["\"", "'"], dashInIdentifiers: true, hashCommentNeedsBoundary: true, stringKeys: true, keyKeys: true
    )

    static let sql = LanguageSpec(
        name: "SQL",
        keywords: [
            "select", "from", "where", "insert", "into", "values", "update", "set", "delete", "create", "table", "drop",
            "alter", "add", "index", "primary", "key", "foreign", "references", "join", "left", "right", "inner", "outer",
            "on", "as", "and", "or", "not", "null", "is", "in", "group", "by", "order", "having", "limit", "offset",
            "distinct", "union", "all", "returning", "default", "unique", "constraint", "begin", "commit", "rollback",
            "transaction", "if", "exists", "case", "when", "then", "else", "end", "with", "asc", "desc", "cascade",
        ],
        types: ["INT", "INTEGER", "BIGINT", "TEXT", "VARCHAR", "BOOLEAN", "UUID", "TIMESTAMP", "TIMESTAMPTZ", "SERIAL",
                "BIGSERIAL", "REAL", "BLOB", "JSONB", "DATE", "int", "integer", "bigint", "text", "varchar", "boolean", "uuid", "timestamptz"],
        literals: ["true", "false"],
        lineComments: ["--"], blockComment: ("/*", "*/"), stringQuotes: ["'", "\""], backslashEscapes: false,
        caseInsensitive: true
    )

    static let wat = LanguageSpec(
        name: "WAT",
        keywords: ["module", "func", "param", "result", "local", "global", "memory", "data", "export", "import", "type",
                   "table", "elem", "start", "mut", "block", "loop", "if", "then", "else", "end", "br", "br_if", "call",
                   "return", "drop", "select"],
        types: ["i32", "i64", "f32", "f64", "v128", "funcref", "externref"],
        lineComments: [";;"], blockComment: ("(;", ";)"), nestedComments: true, dollarVariables: true,
        dashInIdentifiers: false
    )

    static let markup = LanguageSpec(
        name: "HTML", blockComment: ("<!--", "-->"), stringQuotes: ["\"", "'"], backslashEscapes: false,
        markupTags: true
    )

    static let css = LanguageSpec(
        name: "CSS", keywords: ["@media", "@import", "!important"], blockComment: ("/*", "*/"),
        stringQuotes: ["\"", "'"], attributePrefix: "@", dashInIdentifiers: true
    )

    static let ruby = LanguageSpec(
        name: "Ruby",
        keywords: ["alias", "and", "begin", "break", "case", "class", "def", "defined?", "do", "else", "elsif", "end",
                   "ensure", "for", "if", "in", "module", "next", "not", "or", "redo", "rescue", "retry", "return", "self",
                   "super", "then", "undef", "unless", "until", "when", "while", "yield", "require", "attr_accessor"],
        literals: ["true", "false", "nil"],
        lineComments: ["#"], stringQuotes: ["\"", "'"], capitalizedTypes: true, hashCommentNeedsBoundary: true
    )

    static let dockerfile = LanguageSpec(
        name: "Dockerfile",
        keywords: ["FROM", "RUN", "CMD", "COPY", "ADD", "WORKDIR", "ENV", "ARG", "EXPOSE", "ENTRYPOINT", "USER",
                   "VOLUME", "LABEL", "AS", "HEALTHCHECK", "SHELL"],
        lineComments: ["#"], stringQuotes: ["\"", "'"], dollarVariables: true, hashCommentNeedsBoundary: true
    )

    // MARK: More languages

    static let csharp = LanguageSpec(
        name: "C#",
        keywords: [
            "abstract", "as", "async", "await", "base", "break", "case", "catch", "checked", "class", "const", "continue",
            "default", "delegate", "do", "else", "enum", "event", "explicit", "extern", "finally", "fixed", "for",
            "foreach", "get", "goto", "if", "implicit", "in", "init", "interface", "internal", "is", "lock", "namespace",
            "new", "operator", "out", "override", "params", "partial", "private", "protected", "public", "readonly",
            "record", "ref", "required", "return", "sealed", "set", "sizeof", "stackalloc", "static", "struct", "switch",
            "this", "throw", "try", "typeof", "unchecked", "unsafe", "using", "var", "virtual", "void", "volatile",
            "when", "where", "while", "yield",
        ],
        types: ["int", "long", "short", "byte", "uint", "ulong", "double", "float", "decimal", "bool", "char", "string",
                "object", "dynamic", "nint", "Task", "List", "Dictionary"],
        literals: ["true", "false", "null"],
        lineComments: ["//"], blockComment: ("/*", "*/"), charLiterals: true, cPreprocessor: true, capitalizedTypes: true,
        pascalCaseFunctions: true, genericCalls: true
    )

    static let php = LanguageSpec(
        name: "PHP",
        keywords: [
            "abstract", "and", "array", "as", "break", "case", "catch", "class", "clone", "const", "continue", "declare",
            "default", "do", "echo", "else", "elseif", "enum", "extends", "final", "finally", "fn", "for", "foreach",
            "function", "global", "if", "implements", "include", "include_once", "instanceof", "interface", "match",
            "namespace", "new", "or", "print", "private", "protected", "public", "readonly", "require", "require_once",
            "return", "static", "switch", "throw", "trait", "try", "use", "while", "yield",
        ],
        types: ["int", "float", "string", "bool", "void", "mixed", "never", "iterable", "callable", "self"],
        literals: ["true", "false", "null", "TRUE", "FALSE", "NULL"],
        lineComments: ["//", "#"], blockComment: ("/*", "*/"), stringQuotes: ["\"", "'"], dollarVariables: true,
        capitalizedTypes: true, hashCommentNeedsBoundary: true
    )

    static let dart = LanguageSpec(
        name: "Dart",
        keywords: [
            "abstract", "as", "assert", "async", "await", "base", "break", "case", "catch", "class", "const", "continue",
            "covariant", "default", "deferred", "do", "dynamic", "else", "enum", "export", "extends", "extension",
            "external", "factory", "final", "finally", "for", "get", "if", "implements", "import", "in", "interface",
            "is", "late", "library", "mixin", "new", "on", "operator", "part", "required", "rethrow", "return", "sealed",
            "set", "show", "static", "super", "switch", "sync", "this", "throw", "try", "typedef", "var", "void", "when",
            "while", "with", "yield",
        ],
        types: ["int", "double", "num", "bool", "String", "List", "Map", "Set", "Future", "Stream", "Object", "Never"],
        literals: ["true", "false", "null"],
        lineComments: ["//"], blockComment: ("/*", "*/"), stringQuotes: ["\"", "'"], tripleQuotes: true,
        attributePrefix: "@", dollarVariables: true, capitalizedTypes: true, genericCalls: true
    )

    static let lua = LanguageSpec(
        name: "Lua",
        keywords: ["and", "break", "do", "else", "elseif", "end", "for", "function", "goto", "if", "in", "local", "not",
                   "or", "repeat", "return", "then", "until", "while", "self", "require"],
        literals: ["true", "false", "nil"],
        lineComments: ["--"], blockComment: ("--[[", "]]"), stringQuotes: ["\"", "'"]
    )

    static let haskell = LanguageSpec(
        name: "Haskell",
        keywords: ["case", "class", "data", "default", "deriving", "do", "else", "family", "forall", "foreign", "if",
                   "import", "in", "infix", "infixl", "infixr", "instance", "let", "module", "newtype", "of",
                   "qualified", "then", "type", "where", "as", "hiding"],
        types: ["Int", "Integer", "Double", "Float", "Bool", "Char", "String", "Maybe", "Either", "IO"],
        literals: ["True", "False", "Nothing", "Just", "Left", "Right"],
        lineComments: ["--"], blockComment: ("{-", "-}"), nestedComments: true, charLiterals: true,
        capitalizedTypes: true
    )

    static let scala = LanguageSpec(
        name: "Scala",
        keywords: [
            "abstract", "case", "catch", "class", "def", "do", "else", "enum", "export", "extends", "extension", "final",
            "finally", "for", "forSome", "given", "if", "implicit", "import", "lazy", "match", "new", "object",
            "override", "package", "private", "protected", "return", "sealed", "super", "then", "this", "throw",
            "trait", "try", "type", "using", "val", "var", "while", "with", "yield",
        ],
        types: ["Int", "Long", "Double", "Float", "Boolean", "Char", "String", "Unit", "Any", "Nothing", "Option",
                "List", "Map", "Seq"],
        literals: ["true", "false", "null", "None", "Some"],
        lineComments: ["//"], blockComment: ("/*", "*/"), nestedComments: true, tripleQuotes: true,
        charLiterals: true, attributePrefix: "@", capitalizedTypes: true
    )

    static let elixir = LanguageSpec(
        name: "Elixir",
        keywords: ["after", "alias", "and", "case", "catch", "cond", "def", "defp", "defmodule", "defstruct",
                   "defmacro", "defprotocol", "defimpl", "do", "else", "end", "fn", "for", "if", "import", "in", "not",
                   "or", "quote", "raise", "receive", "require", "rescue", "try", "unless", "unquote", "use", "when",
                   "with"],
        literals: ["true", "false", "nil"],
        lineComments: ["#"], stringQuotes: ["\"", "'"], tripleQuotes: true, attributePrefix: "@",
        capitalizedTypes: true, hashCommentNeedsBoundary: true
    )

    static let r = LanguageSpec(
        name: "R",
        keywords: ["if", "else", "repeat", "while", "function", "for", "in", "next", "break", "library", "return",
                   "require", "source"],
        literals: ["TRUE", "FALSE", "NULL", "NA", "Inf", "NaN", "T", "F"],
        lineComments: ["#"], stringQuotes: ["\"", "'"]
    )

    static let powershell = LanguageSpec(
        name: "PowerShell",
        keywords: ["begin", "break", "catch", "class", "continue", "data", "do", "dynamicparam", "else", "elseif",
                   "end", "enum", "exit", "filter", "finally", "for", "foreach", "function", "if", "in", "param",
                   "process", "return", "switch", "throw", "trap", "try", "until", "using", "while"],
        literals: ["$true", "$false", "$null"],
        lineComments: ["#"], blockComment: ("<#", "#>"), stringQuotes: ["\"", "'"], backslashEscapes: false,
        dollarVariables: true, caseInsensitive: true, dashInIdentifiers: true, hashCommentNeedsBoundary: true
    )

    static let zig = LanguageSpec(
        name: "Zig",
        keywords: ["align", "allowzero", "and", "anytype", "asm", "async", "await", "break", "catch", "comptime",
                   "const", "continue", "defer", "else", "enum", "errdefer", "error", "export", "extern", "fn", "for",
                   "if", "inline", "noalias", "or", "orelse", "packed", "pub", "resume", "return", "struct", "suspend",
                   "switch", "test", "threadlocal", "try", "union", "unreachable", "usingnamespace", "var", "volatile",
                   "while"],
        types: ["i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "usize", "isize", "f32", "f64", "bool", "void",
                "anyerror", "type", "noreturn"],
        literals: ["true", "false", "null", "undefined"],
        lineComments: ["//"], charLiterals: true, attributePrefix: "@", capitalizedTypes: true
    )

    static let julia = LanguageSpec(
        name: "Julia",
        keywords: ["abstract", "baremodule", "begin", "break", "catch", "const", "continue", "do", "else", "elseif",
                   "end", "export", "finally", "for", "function", "global", "if", "import", "let", "local", "macro",
                   "module", "mutable", "primitive", "quote", "return", "struct", "try", "type", "using", "where",
                   "while"],
        types: ["Int", "Int64", "Float64", "Bool", "String", "Char", "Vector", "Matrix", "Array", "Dict", "Any"],
        literals: ["true", "false", "nothing", "missing"],
        lineComments: ["#"], blockComment: ("#=", "=#"), nestedComments: true, tripleQuotes: true,
        charLiterals: true, attributePrefix: "@", capitalizedTypes: true
    )

    static let perl = LanguageSpec(
        name: "Perl",
        keywords: ["my", "our", "local", "sub", "if", "elsif", "else", "unless", "while", "until", "for", "foreach",
                   "last", "next", "redo", "return", "use", "no", "package", "require", "do", "eval", "and", "or",
                   "not", "print", "say"],
        lineComments: ["#"], stringQuotes: ["\"", "'"], dollarVariables: true, hashCommentNeedsBoundary: true
    )

    static let groovy = LanguageSpec(
        name: "Groovy",
        keywords: java.keywords.union(["def", "in", "as", "trait"]),
        types: java.types,
        literals: ["true", "false", "null"],
        lineComments: ["//"], blockComment: ("/*", "*/"), stringQuotes: ["\"", "'"], tripleQuotes: true,
        attributePrefix: "@", dollarVariables: true, capitalizedTypes: true
    )

    static let graphql = LanguageSpec(
        name: "GraphQL",
        keywords: ["query", "mutation", "subscription", "fragment", "on", "type", "interface", "union", "enum",
                   "input", "scalar", "schema", "extend", "implements", "directive", "repeatable"],
        types: ["Int", "Float", "String", "Boolean", "ID"],
        literals: ["true", "false", "null"],
        lineComments: ["#"], tripleQuotes: true, attributePrefix: "@", dollarVariables: true, capitalizedTypes: true
    )

    static let protobuf = LanguageSpec(
        name: "Protocol Buffers",
        keywords: ["syntax", "package", "import", "option", "message", "enum", "service", "rpc", "returns", "stream",
                   "oneof", "map", "repeated", "optional", "required", "reserved", "extend", "public", "weak", "edition"],
        types: ["double", "float", "int32", "int64", "uint32", "uint64", "sint32", "sint64", "fixed32", "fixed64",
                "sfixed32", "sfixed64", "bool", "string", "bytes"],
        literals: ["true", "false"],
        lineComments: ["//"], blockComment: ("/*", "*/"), stringQuotes: ["\"", "'"], capitalizedTypes: true
    )
}
