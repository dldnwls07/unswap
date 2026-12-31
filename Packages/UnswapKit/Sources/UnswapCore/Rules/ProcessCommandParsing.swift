import Foundation

// MARK: - Launcher & Node argument parsing

extension MCPRule {
    private enum LauncherKind {
        case npx
        case npmExec
        case uvx
    }

    private static let npmValueFlags: Set<String> = [
        "--prefix", "--cache", "--userconfig", "--globalconfig", "--registry",
        "--workspace", "-w", "--shell", "-c", "--call",
        "--loglevel", "--location", "--otp", "--tag", "--script-shell"
    ]
    private static let uvxValueFlags: Set<String> = [
        "--from", "-p", "--python", "--with", "--with-editable", "--with-requirements",
        "--index", "--default-index", "--index-url", "--extra-index-url", "--find-links",
        "-f", "--cache-dir", "--config-file", "--directory", "--project", "--constraints",
        "-c", "--overrides", "--exclude-newer", "--resolution", "--prerelease",
        "--index-strategy", "--keyring-provider", "--allow-insecure-host",
        "--python-preference", "--python-fetch",
        "--upgrade-package", "-P", "--reinstall-package", "--color", "--link-mode"
    ]

    /// First package token after an `npx`, `npm exec` or `uvx` launcher, skipping launcher flags.
    /// Reads only the process title or Node's script position, never later script arguments or inline code.
    static func launchedPackage(_ argv: [String]) -> String? {
        guard let resolved = resolveLauncher(argv) else { return nil }
        let valueFlags = resolved.kind == .uvx ? uvxValueFlags : npmValueFlags
        return firstPositionalToken(in: resolved.remainder, valueFlags: valueFlags)?.token
    }

    private static func resolveLauncher(_ argv: [String]) -> (kind: LauncherKind, remainder: [String])? {
        guard let first = argv.first else { return nil }
        if first.hasPrefix("npm ") || first.hasPrefix("npx ") {
            let head = splitShellLike(first)
            let rest = Array(head.dropFirst()) + argv.dropFirst().filter { !$0.isEmpty }
            if head.first == "npx" { return (.npx, rest) }
            return npmExecRemainder(rest)
        }
        let base = first.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? first
        switch base {
        case "uvx":
            return (.uvx, Array(argv.dropFirst()))
        case "npx":
            return (.npx, Array(argv.dropFirst()))
        case "npm":
            return npmExecRemainder(Array(argv.dropFirst()))
        case "node", "nodejs":
            return resolveNodeLauncher(argv)
        default:
            return nil
        }
    }

    private static func resolveNodeLauncher(_ argv: [String]) -> (kind: LauncherKind, remainder: [String])? {
        guard let (script, index) = ProcessDescriptor.firstScriptTokenWithIndex(in: argv) else { return nil }
        let scriptBase = script.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? script
        let rest = Array(argv[(index + 1)...])
        if scriptBase == "npx" || scriptBase == "npx-cli.js" { return (.npx, rest) }
        if scriptBase == "npm" || scriptBase == "npm-cli.js" { return npmExecRemainder(rest) }
        return nil
    }

    private static func npmExecRemainder(_ args: [String]) -> (kind: LauncherKind, remainder: [String])? {
        guard let found = firstPositionalToken(in: args, valueFlags: npmValueFlags, stopAtDoubleDash: true),
              found.token == "exec" else {
            return nil
        }
        return (.npmExec, Array(args[(found.index + 1)...]))
    }

    private static func firstPositionalToken(
        in args: [String], valueFlags: Set<String>, stopAtDoubleDash: Bool = false
    ) -> (token: String, index: Int)? {
        var index = 0
        while index < args.count {
            let token = args[index]
            if token == "--" {
                guard !stopAtDoubleDash else { return nil }
                let next = index + 1
                return next < args.count && !args[next].isEmpty ? (args[next], next) : nil
            }
            if valueFlags.contains(token) {
                index += 2
                continue
            }
            if token.hasPrefix("-") {
                index += 1
                continue
            }
            if !token.isEmpty { return (token, index) }
            index += 1
        }
        return nil
    }

    /// Splits a rewritten process title on spaces while keeping `'...'` and `"..."` arguments intact.
    private static func splitShellLike(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        for char in text {
            if let activeQuote = quote {
                if char == activeQuote { quote = nil } else { current.append(char) }
            } else if char == "'" || char == "\"" {
                quote = char
            } else if char == " " {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else {
                current.append(char)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}

// MARK: - Node script scanning & secret redaction

extension ProcessDescriptor {
    private static let runtimeNames: Set<String> = [
        "node", "nodejs", "npm", "npx", "python", "uvx"
    ]
    private static let secretTitlePrefixes: [String] = [
        "sk-", "ghp_", "gho_", "ghu_", "ghs_", "ghr_", "AKIA", "xox"
    ]
    private static let nodeValueFlags: Set<String> = [
        "-r", "--require", "--import", "--loader", "--experimental-loader",
        "-C", "--conditions", "--env-file", "--env-file-if-exists", "--title",
        "--redirect-warnings", "--diagnostic-dir", "--input-type", "--icu-data-dir",
        "--openssl-config", "--max-http-header-size", "--report-dir", "--report-directory",
        "--report-filename", "--watch-path", "--test-reporter", "--test-reporter-destination",
        "--test-name-pattern", "--unhandled-rejections", "--dns-result-order"
    ]

    static func firstScriptToken(in arguments: [String]) -> String? {
        firstScriptTokenWithIndex(in: arguments)?.token
    }

    static func firstScriptTokenWithIndex(in arguments: [String]) -> (token: String, index: Int)? {
        var index = 1
        while index < arguments.count {
            let token = arguments[index]
            if token == "--" {
                let next = index + 1
                guard next < arguments.count, !arguments[next].isEmpty else { return nil }
                return (arguments[next], next)
            }
            if token == "-" { return nil } // Read from stdin; what follows are the script's arguments.
            // `node -e <source>` has no script: the next token is inline code and may carry secrets.
            // Short flags cluster (`-pe`); Node has no other short flag spelled with e or p.
            let isShortCluster = token.hasPrefix("-") && !token.hasPrefix("--")
            if (isShortCluster && token.dropFirst().contains { $0 == "e" || $0 == "p" })
                || ["--eval", "--print"].contains(token)
                || token.hasPrefix("--eval=") || token.hasPrefix("--print=") {
                return nil
            }
            if nodeValueFlags.contains(token) {
                index += 2
                continue
            }
            if !token.isEmpty, !token.hasPrefix("-") { return (token, index) }
            index += 1
        }
        return nil
    }

    /// True when a path component below the user's home folder has `mcp` as a delimited token.
    static func scriptContainsMCP(_ script: String) -> Bool {
        var parts = script.split(separator: "/", omittingEmptySubsequences: true)[...]
        if parts.first == "Users", parts.count > 2 {
            parts = parts.dropFirst(2)
        } else if parts.first == "~", parts.count > 1 {
            parts = parts.dropFirst()
        }
        return parts.contains { component in
            component.lowercased().split { !$0.isLetter && !$0.isNumber }.contains("mcp")
        }
    }

    static func isRuntime(_ name: String) -> Bool {
        let lower = name.lowercased()
        return runtimeNames.contains(lower) || lower.hasPrefix("python")
    }

    /// What to call the package `npx` or `uvx` was given. A URL or path can hold a token or a home folder, so only a
    /// plain package name is kept as it is; anything else is cut down to one path component, or nil.
    static func packageName(from argument: String) -> String? {
        if !secretTitlePrefixes.contains(where: { argument.hasPrefix($0) }),
           let match = argument.wholeMatch(of: /(@[\w.\-]+\/)?[\w.\-]+(\[[\w,\-]+\])?((?:@|==)([\w.\-^~*+]+))?/),
           match.4.map(isVersionOrTag) ?? true {
            return argument
        }
        // The query and fragment go first: they can contain slashes.
        guard let location = argument.split(whereSeparator: { "?#".contains($0) }).first else { return nil }
        let isURL = location.contains("://")
        var parts = location.split(separator: "/")
        // Drop the scheme and the host with its credentials. A later component may still be a token, so only one
        // that says what it is counts.
        if isURL { parts = parts.dropFirst(2).filter { $0.lowercased().contains("mcp") } }
        // `/Users/<name>` alone is a home folder.
        guard isURL || (parts.count > 1 && !(parts.count == 2 && parts[0] == "Users")),
              let name = parts.last?.split(whereSeparator: { "@:".contains($0) }).first else { return nil }
        return safeProcessTitle(name.hasSuffix(".git") ? String(name.dropLast(4)) : String(name))
    }

    /// The value of an option such as `--server`, unless it is a URL or looks like a secret.
    static func safeOptionValue(_ value: String) -> String? {
        value.contains("://") || value.contains("@") ? nil : safeProcessTitle(value)
    }

    static func safeProcessTitle(_ argument: String?) -> String? {
        guard let argument, !argument.contains("://"),
              let title = basename(argument), !isRuntime(title) else { return nil }
        guard !title.hasPrefix("-"),
              title.count <= 64,
              !title.contains("="),
              !secretTitlePrefixes.contains(where: { title.hasPrefix($0) }),
              title.unicodeScalars.allSatisfy({ scalar in
                  let value = scalar.value
                  return (48...57).contains(value)
                      || (65...90).contains(value)
                      || (97...122).contains(value)
                      || value == 45 || value == 95 || value == 46
              }) else {
            return nil
        }
        return title
    }

    /// Distinguishes `@1.11.0` / `@^1.2` / `@latest` from hostnames such as `token@mcp.internal`.
    private static func isVersionOrTag(_ suffix: Substring) -> Bool {
        guard let first = suffix.first else { return false }
        return first.isNumber || "^~*".contains(first) || !suffix.contains(".")
    }
}
