import Foundation

/// Words the person added, plus TabForge's starter list of programming terms.
/// A listed word is never autocorrected, and its capitals are restored when
/// it is typed in lowercase ("github" becomes "GitHub").
public struct UserVocabulary: Equatable, Sendable {
    public static let maximumTerms = 500
    public static let maximumTermLength = 64

    /// In the order added, without duplicates that differ only in case.
    public private(set) var terms: [String] = []
    private var byFoldedTerm: [String: String] = [:]

    public init(_ terms: [String] = []) {
        for term in terms { add(term) }
    }

    public var isEmpty: Bool { terms.isEmpty }

    /// Trims a term and collapses runs of white space. Returns nil for empty
    /// or overlong terms and for any with control or invisible characters.
    public static func cleaned(_ term: String) -> String? {
        let normalized = term.precomposedStringWithCanonicalMapping
        var result = "", pendingSpace = false
        for scalar in normalized.unicodeScalars {
            if scalar.properties.isWhitespace {
                pendingSpace = !result.isEmpty
                continue
            }
            switch scalar.properties.generalCategory {
            case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator: return nil
            default: break
            }
            if pendingSpace { result.append(" "); pendingSpace = false }
            result.unicodeScalars.append(scalar)
        }
        guard !result.isEmpty, result.unicodeScalars.count <= maximumTermLength else { return nil }
        return result
    }

    /// Returns false when the term is unusable, already listed, or the list is full.
    @discardableResult
    public mutating func add(_ term: String) -> Bool {
        guard terms.count < Self.maximumTerms, let cleaned = Self.cleaned(term) else { return false }
        let folded = cleaned.lowercased()
        guard byFoldedTerm[folded] == nil else { return false }
        byFoldedTerm[folded] = cleaned
        terms.append(cleaned)
        return true
    }

    @discardableResult
    public mutating func remove(_ term: String) -> Bool {
        let folded = (Self.cleaned(term) ?? term).lowercased()
        guard let existing = byFoldedTerm.removeValue(forKey: folded) else { return false }
        terms.removeAll { $0 == existing }
        return true
    }

    public func contains(_ word: String) -> Bool { byFoldedTerm[word.lowercased()] != nil }

    /// The listed spelling when `word` was typed entirely in lowercase and the
    /// listed term has capitals. Nil when there is nothing to restore.
    public func preferredCasing(for word: String) -> String? {
        guard word == word.lowercased(), let listed = byFoldedTerm[word], listed != word else { return nil }
        return listed
    }

    /// Single words of ASCII letters, for the correction word list.
    public var lexiconWords: [String] {
        terms.filter { Lexicon.normalized($0) != nil }
    }

    /// Both lists, the person's own terms first so their spelling wins.
    public func merging(_ other: UserVocabulary) -> UserVocabulary {
        var result = self
        for term in other.terms { result.add(term) }
        return result
    }

    /// Programming terms written for TabForge. Names that are also ordinary
    /// English words ("swift", "rust", "go") are left out so prose is not
    /// recapitalized by surprise.
    public static let starter = UserVocabulary(
        ("GitHub GitLab Bitbucket JavaScript TypeScript CoffeeScript Kubernetes PostgreSQL MySQL SQLite MongoDB Redis "
        + "GraphQL OAuth JSON YAML TOML HTML CSS HTTP HTTPS API APIs SDK SDKs CLI URL URLs URI UUID UTF ASCII "
        + "regex async boolean config configs repo repos localhost middleware frontend backend namespace "
        + "npm pnpm webpack Xcode SwiftUI UIKit AppKit macOS iOS iPadOS watchOS tvOS visionOS Linux Ubuntu Debian "
        + "Docker Dockerfile Terraform Ansible Nginx Python Django FastAPI NumPy PyTorch TensorFlow Kotlin Android "
        + "Vim Neovim Emacs tmux zsh bash ssh sudo stdin stdout stderr grep awk curl wget chmod mkdir "
        + "enum struct const func init param params args kwargs bool int str nil null mutex linter lint "
        + "refactor changelog README TODO FIXME WebSocket WebAssembly Wasm CORS JWT TLS SSL DNS TCP UDP IPv4 IPv6 "
        + "DevOps Homebrew Vercel Netlify Supabase Firebase Vite Vue Svelte Tailwind Postgres Kafka RabbitMQ "
        + "Elasticsearch Grafana Prometheus Jenkins CircleCI TestFlight CocoaPods Gradle Maven LLVM Clang GCC "
        + "pytest unittest stdlib dataclass tuple iterable hashable codable sendable nonisolated typealias "
        + "OpenAPI gRPC protobuf WebRTC WebGL OpenGL Vulkan CUDA GPU CPU RAM SSD VPN VPC IAM AWS GCP Azure "
        + "Cloudflare Lambda DynamoDB BigQuery Snowflake Databricks Jupyter Markdown LaTeX Unicode emoji")
            .split(separator: " ").map(String.init)
    )
}
