import Foundation

enum TestResult: Equatable, Codable {
    case works(String)      // short friendly detail, e.g. "Accepted by Anthropic"
    case rejected(String)   // the service said no
    case unknown(String)    // offline, timeout, rate limit, unsupported
}

/// Sends a key only to its own provider, only when the user asks.
/// Every check is a read-only call that costs nothing. The key travels in a header, never in a URL.
struct KeyTester {
    var session: URLSession = KeyTester.privateSession

    static let privateSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil; c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never
        c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 12; c.timeoutIntervalForResource = 20; c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    private struct Check {
        let who: String                  // the company, for messages
        let url: String
        var method = "GET"
        var header = "Authorization"
        var scheme = "Bearer "
        var extra: [String: String] = [:]
        /// Keys of this service that this call can't judge, by how they start.
        var skip: [(start: String, why: String)] = []
        /// The whole shape of this service's keys. Anything else is never sent, because it may be another company's key.
        let shape: String
        /// Real keys from before this service had its own shape. Another service's may look the same.
        var older: String?
    }

    private static let checks: [String: Check] = [
        "ANTHROPIC_API_KEY": Check(who: "Anthropic", url: "https://api.anthropic.com/v1/models?limit=1", extra: ["anthropic-version": "2026-10-21"],
                                   skip: [("sk-ant-admin", "Admin keys can't be tested here"), ("sk-ant-oat", "Sign-in tokens can't be tested here")],
                                   shape: "sk-ant-[A-Za-z0-9_-]{20,}"),
        "GEMINI_API_KEY": Check(who: "Google", url: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1", header: "x-goog-api-key", scheme: "",
                                   shape: "AIza[A-Za-z0-9_-]{30,}|AQ\\.[A-Za-z0-9_-]{30,}"),
        "INSTAGRAM_ACCESS_TOKEN": Check(who: "Instagram", url: "https://graph.facebook.com/v25.0/me?fields=id",
                                        skip: [("IG", "This kind of Instagram token can't be tested here")],
                                   shape: "EA[A-Za-z0-9]{60,}|IG[A-Za-z0-9_-]{60,}"),
        "OPENAI_API_KEY": Check(who: "OpenAI", url: "https://api.openai.com/v1/models", skip: [("sk-admin-", "Admin keys can't be tested here")],
                                   shape: "sk-(proj|svcacct|admin)-[A-Za-z0-9_-]{20,}|sk-[A-Za-z0-9_-]{16,}T3BlbkFJ[A-Za-z0-9_-]{16,}"),
        "GITHUB_TOKEN": Check(who: "GitHub", url: "https://api.github.com/user",
                              extra: ["Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2026-03-10"],
                                   shape: "gh[pous]_[A-Za-z0-9_.-]{30,}|github_pat_[A-Za-z0-9_]{30,}", older: "[0-9a-f]{40}"),
        "STRIPE_API_KEY": Check(who: "Stripe", url: "https://api.stripe.com/v1/balance",
                                skip: [("pk_", "Publishable keys can't be tested here"), ("sk_org_", "Organization keys can't be tested here")],
                                   shape: "(sk|rk|pk)_(live|test)_[A-Za-z0-9]{16,}|sk_org_[A-Za-z0-9_]{16,}"),
        "HF_TOKEN": Check(who: "Hugging Face", url: "https://huggingface.co/api/whoami-v2",
                                   shape: "hf_[A-Za-z0-9]{20,}|api_org_[A-Za-z0-9]{20,}"),
        "REPLICATE_API_TOKEN": Check(who: "Replicate", url: "https://api.replicate.com/v1/account",
                                   shape: "r8_[A-Za-z0-9]{30,}", older: "[0-9a-f]{40}"),
        "ELEVENLABS_API_KEY": Check(who: "ElevenLabs", url: "https://api.elevenlabs.io/v1/user", header: "xi-api-key", scheme: "",
                                   shape: "sk_[0-9a-f]{48}", older: "[0-9a-f]{32}"),
        "GROQ_API_KEY": Check(who: "Groq", url: "https://api.groq.com/openai/v1/models",
                                   shape: "gsk_[A-Za-z0-9]{30,}"),
        "MISTRAL_API_KEY": Check(who: "Mistral", url: "https://api.mistral.ai/v1/models",
                                   shape: "(?![0-9a-f]{32}$)[A-Za-z0-9]{32}"),
        "PERPLEXITY_API_KEY": Check(who: "Perplexity", url: "https://api.perplexity.ai/v1/models",
                                   shape: "pplx-[A-Za-z0-9]{30,}"),
        "DEEPSEEK_API_KEY": Check(who: "DeepSeek", url: "https://api.deepseek.com/models",
                                   shape: "sk-[0-9a-f]{32}"),
        "SLACK_BOT_TOKEN": Check(who: "Slack", url: "https://slack.com/api/auth.test", method: "POST",
                                   shape: "xox[a-z][-.][A-Za-z0-9.-]{20,}|x(app|wfp)-[A-Za-z0-9-]{20,}"),
        "DISCORD_BOT_TOKEN": Check(who: "Discord", url: "https://discord.com/api/v10/users/@me", scheme: "Bot ",
                                   extra: ["User-Agent": "DiscordBot (https://example.com, 2.0)"],
                                   shape: "[MNO][A-Za-z0-9_-]{22,30}\\.[A-Za-z0-9_-]{6}\\.[A-Za-z0-9_-]{27,45}"),
        "NOTION_API_KEY": Check(who: "Notion", url: "https://api.notion.com/v1/users/me", extra: ["Notion-Version": "2026-03-11"],
                                   shape: "ntn_[A-Za-z0-9]{30,}|secret_[A-Za-z0-9]{43}"),
        "VERCEL_TOKEN": Check(who: "Vercel", url: "https://api.vercel.com/v2/user", skip: [("vck_", "AI Gateway keys can't be tested here")],
                                   shape: "vc[pk]_[A-Za-z0-9_-]{20,}|(?![0-9a-f]{24}$)[A-Za-z0-9]{24}", older: "[0-9a-f]{24}"),
        "CLOUDFLARE_API_TOKEN": Check(who: "Cloudflare", url: "https://api.cloudflare.com/client/v4/user/tokens/verify",
                                      skip: [("cfat_", "Account tokens can't be tested here"), ("cfk_", "Global API keys can't be tested here")],
                                   shape: "cf(ut|at|k)_[A-Za-z0-9]{40,}|(?=.*[_-])[A-Za-z0-9_-]{40}", older: "[A-Za-z0-9]{40}"),
    ]

    static func canTest(_ name: String) -> Bool { checks[Provider.canonical(name)] != nil }

    /// `all` shows whether the same key is also saved for another service.
    func test(_ entry: KeyEntry, all: [KeyEntry]) async -> TestResult {
        let id = Provider.canonical(entry.name)
        guard let check = Self.checks[id], let url = URL(string: check.url) else { return .unknown("This key can't be tested here") }
        let key = entry.value
        // Never hand one service's key to another.
        if Provider.isPlaceholder(key) { return .unknown("There's no key here yet") }
        if let other = Provider.clearOwner(of: key), other.id != id { return .unknown("Looks like \(Provider.article(other.title)) \(other.title) key, so it wasn't sent to \(check.who)") }
        func fits(_ shape: String) -> Bool { key.range(of: "\\A(?:\(shape))\\z", options: .regularExpression) != nil }
        if let twin = all.first(where: { $0.value == key && Provider.of($0.name).service != nil && Provider.of($0.name).service != Provider.of(entry.name).service }) {
            return .unknown("The same key is saved for \(Provider.of(twin.name).title), so it wasn't sent to \(check.who)")
        }
        if !fits(check.shape) {
            if let older = check.older, fits(older) { return .unknown("This looks like an older \(check.who) key, so it can't be told apart from another service's. It wasn't sent") }
            return .unknown("This isn't clearly \(Provider.article(check.who)) \(check.who) key, so it wasn't sent")
        }
        if let s = check.skip.first(where: { key.hasPrefix($0.start) }) { return .unknown(s.why) }
        guard key.utf8.allSatisfy({ (33...126).contains($0) }) else { return .unknown("This key has characters that can't be sent. Copy it again") }

        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        r.httpMethod = check.method
        r.httpShouldHandleCookies = false
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue("KeyDeck", forHTTPHeaderField: "User-Agent")
        for (k, v) in check.extra { r.setValue(v, forHTTPHeaderField: k) }
        r.setValue(check.scheme + key, forHTTPHeaderField: check.header)
        do {
            let (data, response) = try await session.data(for: r, delegate: NoRedirects())
            guard let http = response as? HTTPURLResponse else { return .unknown("\(check.who) gave an unexpected answer") }
            return Self.judge(id, check.who, key: key, status: http.statusCode, body: data)
        } catch let e as URLError {
            switch e.code {
            case .notConnectedToInternet, .dataNotAllowed: return .unknown("You're offline")
            case .timedOut: return .unknown("\(check.who) didn't answer in time")
            case .cancelled: return .unknown("Test stopped")
            default: return .unknown("Couldn't reach \(check.who)")
            }
        } catch is CancellationError { return .unknown("Test stopped") } catch { return .unknown("Couldn't reach \(check.who)") }
    }

    /// These calls never need a redirect, and following one could forward the key.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }

    /// Turns an answer into fixed wording. Text from the service is only matched, never shown.
    private static func judge(_ id: String, _ who: String, key: String, status: Int, body: Data) -> TestResult {
        let json = body.count <= 4_000_000 ? try? JSONSerialization.jsonObject(with: body) : nil
        let top = json as? [String: Any]
        let no = TestResult.rejected("\(who) didn't accept this key"), odd = TestResult.unknown("\(who) gave an unexpected answer")
        let yes = TestResult.works("Accepted by \(who)"), limited = TestResult.works("Accepted by \(who), with limited access")

        if (200..<300).contains(status) {
            guard json != nil else { return odd }          // a sign-in page or proxy, not the service
            if id == "SLACK_BOT_TOKEN" { return top?["ok"] as? Bool == true ? yes : slack(top?["error"] as? String, no: no, limited: limited, odd: odd) }
            if id == "CLOUDFLARE_API_TOKEN" {
                switch (top?["result"] as? [String: Any])?["status"] as? String {
                case "active": return yes
                case "disabled", "expired": return .rejected("Cloudflare says this token is turned off or expired")
                default: return odd
                }
            }
            return yes
        }
        if status == 429 { return .unknown("\(who) is busy or limiting requests. Try again in a minute") }
        if status >= 500 || status == 408 { return .unknown("\(who) is having trouble. Try again later") }
        guard (400..<500).contains(status) else { return odd }

        let error = top?["error"] as? [String: Any], said = strings(in: json).joined(separator: "\n").lowercased()
        func says(_ any: String...) -> Bool { any.contains(where: said.contains) }

        if id == "INSTAGRAM_ACCESS_TOKEN", let code = error?["code"] as? Int {
            switch code {
            case 190, 102: return error?["error_subcode"] as? Int == 463 ? .rejected("Instagram says this token has expired") : no
            case 10, 200...299: return limited
            case 4, 17, 32, 613: return .unknown("Instagram is limiting requests. Try again later")
            default: return odd
            }
        }
        if id == "GEMINI_API_KEY" {
            if says("api_key_invalid", "api key not valid", "api key expired") { return no }
            if says("reported as leaked", "consumer_suspended") { return .rejected("Google has blocked this key") }
            if says("_blocked", "service_disabled") { return .unknown("Google knows this key, but its settings block this test") }
            return status == 401 ? .rejected("Google didn't accept this key. New keys can take a minute") : odd
        }
        if id == "ANTHROPIC_API_KEY", status == 400 {
            if says("not scoped to a workspace") { return .works("Accepted by Anthropic. Requests must name a workspace") }
            if says("organization_on_hold", "claude_code_key_creator_not_member") { return .rejected("Anthropic has turned this key off") }
            return odd
        }
        if id == "CLOUDFLARE_API_TOKEN", status <= 403 {
            // Older account tokens look the same as user tokens, and this check only knows user tokens.
            return key.hasPrefix("cfut_") ? no : .unknown("Cloudflare doesn't know this as a user token. Account tokens can't be tested here")
        }
        if status == 402 || says("insufficient_quota", "insufficient_credits", "quota_exceeded") { return .unknown("\(who) says this account is out of credit") }
        guard status == 401 || status == 403 else { return odd }

        if says("invalid_api_key", "invalid_token", "invalidtoken", "expired", "revoked", "deactivated") { return no }
        if says("ip not authorized", "ip address", "not supported", "unsupported_country") { return .unknown("\(who) doesn't allow requests from this network") }
        if says("missing scope", "missing_scope", "insufficient_scope", "insufficient permission", "insufficient_permission", "missing_permission",
                "permission_error", "restricted_resource", "resource not accessible", "does not have the required permission", "more_permissions_required") { return limited }
        // Services answer 401 for a bad key. Most use 403 for other reasons too, such as a blocked network.
        if status == 401 || id == "VERCEL_TOKEN" { return no }
        return id == "STRIPE_API_KEY" ? limited : .unknown("\(who) refused this test, but the key may still work")
    }

    private static func slack(_ error: String?, no: TestResult, limited: TestResult, odd: TestResult) -> TestResult {
        switch error {
        case "invalid_auth", "token_expired", "token_revoked", "account_inactive", "not_authed": return no
        case "missing_scope", "no_permission": return limited
        case "ratelimited": return .unknown("Slack is busy or limiting requests. Try again in a minute")
        case "not_allowed_token_type": return .unknown("This kind of Slack token can't be tested here")
        default: return odd
        }
    }

    /// Every text value in an answer, plus flags that are true.
    private static func strings(in json: Any?) -> [String] {
        switch json {
        case let s as String: return [s]
        case let a as [Any]: return a.flatMap(strings)
        case let d as [String: Any]: return d.flatMap { k, v in (v as? Bool) == true ? [k] : strings(in: v) }
        default: return []
        }
    }
}
