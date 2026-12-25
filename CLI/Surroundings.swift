import Foundation

/// What of keydeck's own environment the command gets. Some variables make a harmless-looking command run other code, send
/// its requests elsewhere, or write them to a log, and the prompt wouldn't show that. They're left out unless asked for by name.
/// Without them, programs fall back to their ordinary behavior, so everyday use of python, node, npm, uv, cargo and make goes on working.
enum Surroundings {
    private static let names: Set<String> = [
        // shells
        "BASH_ENV", "ENV", "ZDOTDIR", "SHELLOPTS", "BASHOPTS", "PS4", "PROMPT_COMMAND", "CDPATH", "GLOBIGNORE", "IFS",
        // options and code that languages load at the start
        "NODE_OPTIONS", "NODE_PATH", "NODE_EXTRA_CA_CERTS", "NODE_TLS_REJECT_UNAUTHORIZED", "NODE_REPL_EXTERNAL_MODULE", "NODE_DEBUG", "BUN_OPTIONS", "TS_NODE_PROJECT",
        "RUBYOPT", "RUBYLIB", "GEM_HOME", "GEM_PATH", "BUNDLE_GEMFILE", "PERL5LIB", "PERLLIB", "PERL5OPT", "PERL5DB",
        "JAVA_TOOL_OPTIONS", "_JAVA_OPTIONS", "JDK_JAVA_OPTIONS", "JAVA_OPTS", "CLASSPATH", "MAVEN_OPTS", "MAVEN_ARGS", "GRADLE_OPTS", "GRADLE_USER_HOME", "ANT_OPTS", "SBT_OPTS",
        "PHPRC", "PHP_INI_SCAN_DIR", "LUA_INIT", "LUA_PATH", "LUA_CPATH", "R_PROFILE", "R_PROFILE_USER", "R_ENVIRON", "R_ENVIRON_USER", "JULIA_LOAD_PATH",
        "DOTNET_STARTUP_HOOKS", "DOTNET_ADDITIONAL_DEPS", "VIMINIT", "EXINIT",
        // plugins
        "PYTEST_PLUGINS", "PYTEST_ADDOPTS", "MPLBACKEND", "MPLCONFIGDIR", "IPYTHONDIR",
        // compilers, build tools and their wrappers
        "MAKEFILES", "MAKEFLAGS", "GNUMAKEFLAGS", "CC", "CXX", "CPP", "LD", "AR", "AS", "RUSTC", "RUSTDOC", "RUSTFLAGS", "RUSTDOCFLAGS", "CARGO_ENCODED_RUSTFLAGS",
        "GOFLAGS", "GOPROXY", "GOSUMDB", "GONOSUMDB", "GONOSUMCHECK", "GOINSECURE", "GOENV", "GOTOOLCHAIN", "CMAKE_TOOLCHAIN_FILE", "TF_CLI_ARGS",
        // programs that other programs start
        "EDITOR", "VISUAL", "PAGER", "MANPAGER", "BROWSER", "LESSOPEN", "LESSCLOSE", "LESSKEY", "LESSKEYIN", "SSH_ASKPASS", "SUDO_ASKPASS",
        // certificates, logs and servers
        "OPENSSL_CONF", "OPENSSL_MODULES", "OPENSSL_ENGINES", "SSLKEYLOGFILE", "SSL_CERT_FILE", "SSL_CERT_DIR", "REQUESTS_CA_BUNDLE", "CURL_CA_BUNDLE", "AWS_CA_BUNDLE", "DENO_CERT",
        "OPENAI_LOG", "ANTHROPIC_LOG", "DOCKER_HOST", "OLLAMA_HOST",
        // where settings are read from
        "CURL_HOME", "WGETRC", "NETRC", "DOCKER_CONFIG", "KUBECONFIG", "AWS_SHARED_CREDENTIALS_FILE", "AZURE_CONFIG_DIR", "CLOUDSDK_CONFIG", "CONDARC", "INPUTRC",
    ]
    private static let starts = ["DYLD_", "__XPC_DYLD_", "LD_", "PYTHON", "BASH_FUNC_", "NPM_CONFIG_", "YARN_", "COREPACK_", "BUN_CONFIG_", "PIP_", "GIT_", "CFNETWORK_", "MALLOCSTACKLOGGING", "LUA_PATH_", "LUA_CPATH_", "LUA_INIT_",
                                 "CARGO_BUILD_RUST", "CARGO_REGISTR", "CARGO_SOURCE_", "CORECLR_", "COR_PROFILER", "ANSIBLE_", "XDG_CONFIG_", "AWS_ENDPOINT_URL", "CLOUDSDK_API_ENDPOINT_", "TF_CLI_ARGS_"]
    private static let ends = ["_PROXY", "_BASE_URL", "_API_BASE", "_API_URL", "_API_HOST", "_ENDPOINT", "_ENDPOINT_URL",
                               "_INDEX_URL", "_DEFAULT_INDEX", "_EXTRA_INDEX", "_REGISTRY", "_MIRROR", "_FIND_LINKS", "_WRAPPER", "_LAUNCHER", "_RUNNER", "_LINKER", "_PLUGINS", "_PLUGIN_PATH", "_CONFIG_FILE", "_CONFIG_PATH"]
    /// Not known to be dangerous, but named like something that loads code, wraps a program or points to a server.
    private static let unusualEnds = ["_URL", "_URI", "_HOST", "_SERVER", "_GATEWAY", "_INDEX", "_PRELOAD", "_PLUGIN", "_LOADER", "_HOOK", "_HOOKS", "_COMMAND", "_CMD", "_OPTS", "_OPTIONS", "FLAGS", "_STARTUP", "_CONFIG", "_CONFIG_DIR", "_RC"]

    static func risky(_ name: String) -> Bool {
        let n = name.uppercased()
        return names.contains(n) || starts.contains(where: n.hasPrefix) || ends.contains(where: n.hasSuffix)
    }
    static func unusual(_ name: String) -> Bool { let n = name.uppercased(); return !risky(n) && unusualEnds.contains(where: n.hasSuffix) }

    /// `out`: names left out. `kept`: risky ones the caller asked to keep, which the prompt has to mention. `odd`: passed on, but worth naming.
    static func sort(keep: Set<String>, home: String) -> (out: [String], kept: [String], odd: [String]) {
        var out: [String] = [], kept: [String] = [], odd: [String] = []
        for (n, v) in ProcessInfo.processInfo.environment.sorted(by: { $0.key < $1.key }) {
            if risky(n) || n == "HOME" && v != home { if keep.contains(n) { kept.append(n) } else { out.append(n) } }
            else if unusual(n), !keep.contains(n) { odd.append(n) }
        }
        return (out, kept, odd)
    }
}
