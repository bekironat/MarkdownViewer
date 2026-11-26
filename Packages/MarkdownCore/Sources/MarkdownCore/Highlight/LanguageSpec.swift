import Foundation

struct LanguageSpec: Sendable {
    enum LineBased: Sendable { case none, diff }

    var name: String
    var keywords: Set<String> = []
    var types: Set<String> = []
    var literals: Set<String> = []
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
        case "cpp", "c++", "cc", "cxx", "hpp", "objc", "objective-c", "objectivec", "objcpp", "metal", "cuda", "glsl", "hlsl":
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
        types: cTypes.union(["std", "string", "vector", "unique_ptr", "shared_ptr", "auto", "nullptr_t"]),
        literals: ["true", "false", "nullptr", "NULL"],
        lineComments: ["//"], blockComment: ("/*", "*/"), charLiterals: true, cPreprocessor: true,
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
}
