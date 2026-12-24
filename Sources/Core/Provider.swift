import SwiftUI

struct Provider: Identifiable, Hashable {
    let id: String          // env name
    let title: String
    let symbol: String
    let colors: [Color]
    let prefixes: [String]  // how this service's keys start. Empty when there's no reliable rule
    let minLength: Int
    var hints: [String] = []        // common starts that some valid keys don't have. Used for guessing, never to complain
    var pattern: String?            // a whole-value format, accepted as well as `prefixes`
    var formatNote: String?         // shown when the format doesn't match
    private var unchecked = false   // recognized by a word in a made-up name
    var service: String?            // whose key this is, e.g. "openai". Finds the logo in BrandIcons

    init(id: String, title: String, symbol: String, colors: [Color], prefixes: [String], minLength: Int, service: String? = nil) {
        self.service = service; self.id = id; self.title = title; self.symbol = symbol; self.colors = colors; self.prefixes = prefixes; self.minLength = minLength
    }

    private init(_ id: String, _ service: String?, _ title: String, _ symbol: String, _ a: UInt32, _ b: UInt32, _ prefixes: [String] = [],
                 min: Int = 0, hints: [String] = [], pattern: String? = nil, note: String? = nil) {
        self.service = service
        self.id = id; self.title = title; self.symbol = symbol; colors = [Color(hex: a), Color(hex: b)]
        self.prefixes = prefixes; minLength = min; self.hints = hints; self.pattern = pattern; formatNote = note
    }

    static let known: [Provider] = [
        .init("ANTHROPIC_API_KEY", "claude", "Claude", "sparkle", 0xF0A070, 0xC8553D, ["sk-ant-"], min: 60),
        .init("GEMINI_API_KEY", "gemini", "Gemini", "diamond.fill", 0x6FA8FF, 0x3D5BE0, ["AIza", "AQ."], min: 30),
        .init("INSTAGRAM_ACCESS_TOKEN", "instagram", "Instagram", "camera.fill", 0xF9A03F, 0xD6336C, ["EA", "IG"], min: 60),
        .init("OPENAI_API_KEY", "openai", "OpenAI", "circle.hexagongrid.fill", 0x4FD1A5, 0x15805F, ["sk-proj-", "sk-svcacct-", "sk-admin-", "sk-"], min: 30),
        .init("GITHUB_TOKEN", "github", "GitHub", "chevron.left.forwardslash.chevron.right", 0x9AA5B8, 0x4A5468,
              ["ghp_", "github_pat_", "gho_", "ghu_", "ghs_"], min: 30, pattern: "[0-9a-f]{40}"),
        .init("TELEGRAM_API_ID", "telegram", "Telegram API ID", "paperplane.fill", 0x7FD4F7, 0x2596D1, pattern: "[0-9]{3,15}", note: "Should be only digits"),
        .init("TELEGRAM_API_HASH", "telegram", "Telegram API hash", "paperplane.circle.fill", 0x56B8E6, 0x17608F, pattern: "[0-9a-fA-F]{32}",
              note: "Should be 32 characters, 0 to 9 and a to f"),
        .init("STRIPE_API_KEY", "stripe", "Stripe", "creditcard.fill", 0x9A93FF, 0x5046D8,
              ["sk_live_", "sk_test_", "sk_org_", "rk_live_", "rk_test_", "pk_live_", "pk_test_", "sk_", "rk_", "pk_"], min: 20),
        .init("HF_TOKEN", "huggingface", "Hugging Face", "face.smiling.inverse", 0xFFDC5E, 0xE8930C, ["hf_"], min: 20, pattern: "api_.+"),
        .init("REPLICATE_API_TOKEN", "replicate", "Replicate", "square.stack.3d.up.fill", 0xFF8A7A, 0xB3261E, min: 20, hints: ["r8_"]),
        .init("ELEVENLABS_API_KEY", "elevenlabs", "ElevenLabs", "waveform", 0xD9D4C7, 0x6E675A, min: 20, hints: ["sk_"]),
        .init("GROQ_API_KEY", "groq", "Groq", "bolt.fill", 0xFF9466, 0xE23D1B, ["gsk_"], min: 30),
        .init("MISTRAL_API_KEY", "mistral", "Mistral", "wind", 0xFFC24A, 0xF0560F, min: 20),
        .init("PERPLEXITY_API_KEY", "perplexity", "Perplexity", "text.magnifyingglass", 0x5FD6DE, 0x1B7480, ["pplx-"], min: 30),
        .init("DEEPSEEK_API_KEY", "deepseek", "DeepSeek", "water.waves", 0x7C93FF, 0x2B3FBF, ["sk-"], min: 20),
        .init("AWS_ACCESS_KEY_ID", "aws", "AWS access", "cloud.fill", 0xFFBE5C, 0xC76A00, ["AKIA", "ASIA"], min: 16),
        .init("AWS_SECRET_ACCESS_KEY", "aws", "AWS secret", "lock.icloud.fill", 0xE8A13A, 0x7A4A12, min: 30),
        .init("SLACK_BOT_TOKEN", "slack", "Slack", "number", 0xF277A8, 0x7A2A7C, ["xoxb-", "xoxp-", "xapp-", "xwfp-", "xox"], min: 20),
        .init("DISCORD_BOT_TOKEN", "discord", "Discord", "gamecontroller.fill", 0x8C9BFF, 0x4752C4, min: 40),
        .init("NOTION_API_KEY", "notion", "Notion", "doc.text.fill", 0xE6E3DC, 0x8B857A, min: 30, hints: ["ntn_", "secret_"]),
        .init("VERCEL_TOKEN", "vercel", "Vercel", "triangle.fill", 0xC9D2E3, 0x5B6B8C, min: 20, hints: ["vcp_"]),
        .init("CLOUDFLARE_API_TOKEN", "cloudflare", "Cloudflare", "shield.lefthalf.filled", 0xFFA94D, 0xD9480F, min: 30, hints: ["cfut_", "cfat_"]),
        // Models
        .init("XAI_API_KEY", "grok", "Grok", "slash.circle.fill", 0xB9BEC9, 0x3B3F4A, hints: ["xai-"]),
        .init("COHERE_API_KEY", "cohere", "Cohere", "circle.hexagonpath.fill", 0xFF8A6B, 0x39594D),
        .init("TOGETHER_API_KEY", "together", "Together AI", "circle.grid.2x2.fill", 0xEF6FD0, 0xD13A08),
        .init("FIREWORKS_API_KEY", "fireworks", "Fireworks AI", "sparkles", 0x9A6BFF, 0x4A14B8, hints: ["fw_"]),
        .init("OPENROUTER_API_KEY", "openrouter", "OpenRouter", "arrow.triangle.branch", 0xC8F53C, 0x5E7D00, hints: ["sk-or-v1-"]),
        .init("CEREBRAS_API_KEY", "cerebras", "Cerebras", "cpu.fill", 0xFF8A5C, 0xC43D14),
        .init("DASHSCOPE_API_KEY", "qwen", "Qwen", "hexagon.fill", 0x6C7BFF, 0x1B22D6),
        .init("MOONSHOT_API_KEY", "moonshot", "Moonshot AI", "moon.fill", 0x8FA3C4, 0x1D2230),
        .init("MINIMAX_API_KEY", "minimax", "MiniMax", "waveform.path", 0xFF6A5C, 0xD81E6C),
        .init("ZAI_API_KEY", "zai", "Z.ai", "z.square.fill", 0x8E96A8, 0x2D2D2D),
        .init("NVIDIA_API_KEY", "nvidia", "NVIDIA", "eye.fill", 0xA6DB2B, 0x4E7A00, hints: ["nvapi-"]),
        .init("AZURE_OPENAI_API_KEY", "azure", "Azure OpenAI", "cloud.fill", 0x50C8F0, 0x0A5AA8),
        .init("AWS_BEARER_TOKEN_BEDROCK", "bedrock", "Amazon Bedrock", "brain", 0x7FC4F5, 0x5246E0),
        .init("GOOGLE_API_KEY", "google", "Google", "g.circle.fill", 0x6AA1FA, 0x2F6FDB, hints: ["AIza", "AQ."]),
        .init("GOOGLE_VERTEX_API_KEY", "vertexai", "Vertex AI", "chart.dots.scatter", 0x8AB4F8, 0x2A5FC4, hints: ["AIza", "AQ."]),
        .init("OLLAMA_API_KEY", "ollama", "Ollama", "hare.fill", 0xD6D6D6, 0x555555),
        .init("SAMBANOVA_API_KEY", "sambanova", "SambaNova", "s.circle.fill", 0xA98BEB, 0x4A2A8C),
        .init("DEEPINFRA_API_KEY", "deepinfra", "DeepInfra", "point.3.connected.trianglepath.dotted", 0x9AA2FF, 0x3B44B5),
        .init("VOYAGE_API_KEY", "voyage", "Voyage AI", "sailboat.fill", 0x5FA8A0, 0x012E33),
        .init("JINA_API_KEY", "jina", "Jina AI", "j.circle.fill", 0xEB6161, 0x009191),
        // Image, video and voice
        .init("STABILITY_API_KEY", "stability", "Stability AI", "s.square.fill", 0xB79CF5, 0x6B4FC9),
        .init("BFL_API_KEY", "bfl", "Black Forest Labs", "tree.fill", 0x7FA38C, 0x1C3A2B),
        .init("FAL_KEY", "fal", "fal", "photo.fill", 0xF593CF, 0xC4327F),
        .init("RUNWAYML_API_SECRET", "runway", "Runway", "film.fill", 0xC4C0B6, 0x33322E),
        .init("LUMAAI_API_KEY", "luma", "Luma AI", "cube.fill", 0x3FE0F5, 0x4A2FD0),
        .init("DEEPGRAM_API_KEY", "deepgram", "Deepgram", "mic.fill", 0xE873FF, 0x8A1FB0),
        .init("ASSEMBLYAI_API_KEY", "assemblyai", "AssemblyAI", "captions.bubble.fill", 0x6F86F7, 0x2236B8),
        .init("CARTESIA_API_KEY", "cartesia", "Cartesia", "speaker.wave.2.fill", 0x5CC478, 0x1B6B32, hints: ["sk_car_"]),
        // Agents, search and data
        .init("LANGSMITH_API_KEY", "langsmith", "LangSmith", "link", 0x8CCBFF, 0x1D5C92, hints: ["lsv2_"]),
        .init("LLAMA_CLOUD_API_KEY", "llamaindex", "LlamaIndex", "doc.on.doc.fill", 0xF7A8E0, 0x38B0E0),
        .init("PINECONE_API_KEY", "pinecone", "Pinecone", "cone.fill", 0x7D8FA8, 0x201D1E, hints: ["pcsk_"]),
        .init("WEAVIATE_API_KEY", "weaviate", "Weaviate", "square.3.layers.3d", 0x9BF5A0, 0x1F7A4D),
        .init("QDRANT_API_KEY", "qdrant", "Qdrant", "cube.transparent.fill", 0xF2698A, 0xA3123A),
        .init("TAVILY_API_KEY", "tavily", "Tavily", "magnifyingglass", 0x9DB4E8, 0x3A4A78, hints: ["tvly-"]),
        .init("EXA_API_KEY", "exa", "Exa", "magnifyingglass.circle.fill", 0x6B82FF, 0x1414E6),
        .init("FIRECRAWL_API_KEY", "firecrawl", "Firecrawl", "flame.fill", 0xFF8A4C, 0xE03A00, hints: ["fc-"]),
        .init("SERPER_API_KEY", "serper", "Serper", "list.bullet.rectangle.fill", 0xA5D8F7, 0x2F86C1),
        .init("BROWSERBASE_API_KEY", "browserbase", "Browserbase", "globe", 0xFF7350, 0xD13600, hints: ["bb_live_"]),
        .init("E2B_API_KEY", "e2b", "E2B", "shippingbox.fill", 0xFFB066, 0xB85A00),
        .init("WANDB_API_KEY", "wandb", "Weights & Biases", "chart.line.uptrend.xyaxis", 0xFFD25E, 0xC98A00),
        .init("LANGFUSE_SECRET_KEY", "langfuse", "Langfuse", "point.topleft.down.curvedto.point.bottomright.up", 0x7FB6FF, 0xD94A55, hints: ["sk-lf-", "pk-lf-"]),
        .init("BRAVE_API_KEY", "brave", "Brave Search", "shield.fill", 0xFF7F50, 0xC9280A),
        // Developer services
        .init("GITLAB_TOKEN", "gitlab", "GitLab", "chevron.left.slash.chevron.right", 0xFCA326, 0xD43A1A, hints: ["glpat-"]),
        .init("NETLIFY_AUTH_TOKEN", "netlify", "Netlify", "network", 0x4DE0DC, 0x0C6F70),
        .init("SUPABASE_SERVICE_ROLE_KEY", "supabase", "Supabase", "bolt.horizontal.fill", 0x5FE0A8, 0x1B7A50, hints: ["sbp_", "sb_secret_", "sb_publishable_"]),
        .init("FIREBASE_TOKEN", "firebase", "Firebase", "flame", 0xFFC400, 0xDD2C00, hints: ["AIza"]),
        .init("TWILIO_AUTH_TOKEN", "twilio", "Twilio", "phone.fill", 0xFF7286, 0xC2122B),
        .init("SENDGRID_API_KEY", "sendgrid", "SendGrid", "envelope.fill", 0x51C8EA, 0x1A6FA8, hints: ["SG."]),
        .init("RESEND_API_KEY", "resend", "Resend", "paperplane", 0xBFC4CE, 0x2A2D33),
        .init("TELEGRAM_BOT_TOKEN", "telegram", "Telegram bot", "paperplane.fill", 0x9BDFF8, 0x2A86B8),
        .init("LINEAR_API_KEY", "linear", "Linear", "checklist", 0x9AA3F0, 0x4B57C0, hints: ["lin_api_"]),
        .init("FIGMA_ACCESS_TOKEN", "figma", "Figma", "paintbrush.pointed.fill", 0xFF8A70, 0x8A3FE0),
        .init("META_ACCESS_TOKEN", "meta", "Meta", "infinity", 0x4FA3FF, 0x0457C7, hints: ["EA"]),
        .init("YOUTUBE_API_KEY", "youtube", "YouTube", "play.rectangle.fill", 0xFF6B6B, 0xC4001A, hints: ["AIza"]),
        .init("X_BEARER_TOKEN", "x", "X", "xmark", 0xA9B0BA, 0x1B1E23),
        .init("SPOTIFY_CLIENT_SECRET", "spotify", "Spotify", "music.note", 0x5BE88A, 0x128A3E),
        .init("DOCKERHUB_TOKEN", "docker", "Docker", "shippingbox", 0x93A0FF, 0x3A49D6, hints: ["dckr_pat_", "dckr_oat_"]),
        .init("NPM_TOKEN", "npm", "npm", "cube.box.fill", 0xF07070, 0xA81E20, hints: ["npm_"]),
        .init("SENTRY_AUTH_TOKEN", "sentry", "Sentry", "ladybug.fill", 0xA58BD6, 0x362D59, hints: ["sntrys_", "sntryu_"]),
        .init("POSTHOG_API_KEY", "posthog", "PostHog", "chart.bar.fill", 0xFFB84D, 0x1D4AFF, hints: ["phc_", "phx_", "phs_"]),
        .init("PYPI_TOKEN", "pypi", "PyPI", "cube", 0x6FAFE0, 0x2A5A86, hints: ["pypi-"]),
        .init("UPSTASH_REDIS_REST_TOKEN", "upstash", "Upstash", "bolt.circle.fill", 0x52EBC0, 0x00805E),
        .init("AIRTABLE_API_KEY", "airtable", "Airtable", "tablecells.fill", 0xFFC94D, 0x1893C9),
        .init("GOOGLE_MAPS_API_KEY", "googlemaps", "Google Maps", "map.fill", 0x6FCF8A, 0x1F74D8, hints: ["AIza"]),
    ]

    /// Other names people use for the same thing, with a title where the difference matters.
    private static let aliases: [String: (id: String, title: String?)] = [
        "CLAUDE_API_KEY": ("ANTHROPIC_API_KEY", nil), "ANTHROPIC_KEY": ("ANTHROPIC_API_KEY", nil), "OPENAI_KEY": ("OPENAI_API_KEY", nil),
        "GH_TOKEN": ("GITHUB_TOKEN", nil), "GITHUB_PAT": ("GITHUB_TOKEN", nil), "GITHUB_API_TOKEN": ("GITHUB_TOKEN", nil),
        "STRIPE_SECRET_KEY": ("STRIPE_API_KEY", nil), "STRIPE_PUBLISHABLE_KEY": ("STRIPE_API_KEY", "Stripe publishable"),
        "HUGGINGFACE_TOKEN": ("HF_TOKEN", nil), "HUGGINGFACE_API_KEY": ("HF_TOKEN", nil), "HUGGING_FACE_HUB_TOKEN": ("HF_TOKEN", nil),
        "REPLICATE_API_KEY": ("REPLICATE_API_TOKEN", nil), "ELEVEN_API_KEY": ("ELEVENLABS_API_KEY", nil), "XI_API_KEY": ("ELEVENLABS_API_KEY", nil),
        "PPLX_API_KEY": ("PERPLEXITY_API_KEY", nil), "SLACK_TOKEN": ("SLACK_BOT_TOKEN", nil), "SLACK_USER_TOKEN": ("SLACK_BOT_TOKEN", "Slack user"),
        "SLACK_APP_TOKEN": ("SLACK_BOT_TOKEN", "Slack app"), "DISCORD_TOKEN": ("DISCORD_BOT_TOKEN", nil), "NOTION_TOKEN": ("NOTION_API_KEY", nil),
        "VERCEL_API_TOKEN": ("VERCEL_TOKEN", nil), "GOOGLE_GENERATIVE_AI_API_KEY": ("GEMINI_API_KEY", nil), "ELEVENLABS_KEY": ("ELEVENLABS_API_KEY", nil),
        "GROK_API_KEY": ("XAI_API_KEY", nil), "CO_API_KEY": ("COHERE_API_KEY", nil), "QWEN_API_KEY": ("DASHSCOPE_API_KEY", nil), "KIMI_API_KEY": ("MOONSHOT_API_KEY", "Kimi"),
        "ZHIPU_API_KEY": ("ZAI_API_KEY", "Zhipu AI"), "ZHIPUAI_API_KEY": ("ZAI_API_KEY", "Zhipu AI"), "AZURE_OPENAI_KEY": ("AZURE_OPENAI_API_KEY", nil),
        "DEEPINFRA_TOKEN": ("DEEPINFRA_API_KEY", nil), "STABILITY_KEY": ("STABILITY_API_KEY", nil), "FAL_API_KEY": ("FAL_KEY", nil), "RUNWAY_API_KEY": ("RUNWAYML_API_SECRET", nil),
        "LUMA_API_KEY": ("LUMAAI_API_KEY", nil), "LANGCHAIN_API_KEY": ("LANGSMITH_API_KEY", nil), "LANGFUSE_PUBLIC_KEY": ("LANGFUSE_SECRET_KEY", "Langfuse public"),
        "BRAVE_SEARCH_API_KEY": ("BRAVE_API_KEY", nil), "GITLAB_PAT": ("GITLAB_TOKEN", nil), "GITLAB_API_TOKEN": ("GITLAB_TOKEN", nil), "NETLIFY_TOKEN": ("NETLIFY_AUTH_TOKEN", nil),
        "SUPABASE_KEY": ("SUPABASE_SERVICE_ROLE_KEY", nil), "SUPABASE_SECRET_KEY": ("SUPABASE_SERVICE_ROLE_KEY", nil), "SUPABASE_ACCESS_TOKEN": ("SUPABASE_SERVICE_ROLE_KEY", "Supabase account"),
        "SUPABASE_ANON_KEY": ("SUPABASE_SERVICE_ROLE_KEY", "Supabase public"), "SUPABASE_PUBLISHABLE_KEY": ("SUPABASE_SERVICE_ROLE_KEY", "Supabase public"),
        "FIREBASE_API_KEY": ("FIREBASE_TOKEN", nil), "LINEAR_TOKEN": ("LINEAR_API_KEY", nil), "FIGMA_TOKEN": ("FIGMA_ACCESS_TOKEN", nil), "FIGMA_API_KEY": ("FIGMA_ACCESS_TOKEN", nil),
        "META_MODEL_API_KEY": ("META_ACCESS_TOKEN", "Meta AI"), "X_API_KEY": ("X_BEARER_TOKEN", nil), "X_API_SECRET": ("X_BEARER_TOKEN", "X secret"), "X_ACCESS_TOKEN": ("X_BEARER_TOKEN", "X access"),
        "X_ACCESS_TOKEN_SECRET": ("X_BEARER_TOKEN", "X access secret"), "X_CLIENT_SECRET": ("X_BEARER_TOKEN", "X client secret"), "SPOTIPY_CLIENT_SECRET": ("SPOTIFY_CLIENT_SECRET", nil),
        "DOCKER_TOKEN": ("DOCKERHUB_TOKEN", nil), "DOCKER_PAT": ("DOCKERHUB_TOKEN", nil), "NPM_AUTH_TOKEN": ("NPM_TOKEN", nil), "NODE_AUTH_TOKEN": ("NPM_TOKEN", nil), "UV_PUBLISH_TOKEN": ("PYPI_TOKEN", nil),
        "PYPI_API_TOKEN": ("PYPI_TOKEN", nil), "AIRTABLE_TOKEN": ("AIRTABLE_API_KEY", nil), "MAPS_API_KEY": ("GOOGLE_MAPS_API_KEY", nil),
    ]

    /// The name `known` uses for this service, so STRIPE_SECRET_KEY is treated like STRIPE_API_KEY.
    static func canonical(_ name: String) -> String { aliases[name]?.id ?? name }

    static func of(_ name: String) -> Provider {
        lock.withLock {
            if let hit = seen[name] { return hit }
            if seen.count > 1000 { seen.removeAll() }   // names are looked up on every keystroke while one is typed
            let p = find(name); seen[name] = p
            return p
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [String: Provider] = [:]

    private static func find(_ name: String) -> Provider {
        if let p = known.first(where: { $0.id == canonical(name) }) {
            return name == p.id ? p : Provider(p, id: name, title: aliases[name]?.title ?? p.title)
        }
        if let p = custom(name) { return p }
        // The same name always gets the same colors.
        let sum = name.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        let c = spare[Int((sum ^ (sum >> 15)) % UInt32(spare.count))]
        return .init(name, nil, title(for: name), "key.fill", c.0, c.1)
    }

    private init(_ p: Provider, id: String, title: String) {
        self.id = id; self.title = title; symbol = p.symbol; colors = p.colors
        service = p.service; prefixes = p.prefixes; minLength = p.minLength; hints = p.hints; pattern = p.pattern; formatNote = p.formatNote
    }

    // MARK: Names people make up, such as MY_OPENAI_KEY or CLAUDE_KEY_WORK

    /// Words that name a service wherever they stand in a key's name.
    private static let clear: [String: String] = [
        "ANTHROPIC": "claude", "CLAUDE": "claude", "GEMINI": "gemini", "GOOGLE_GEMINI": "gemini", "GOOGLE_AI": "gemini", "GOOGLE_GENAI": "gemini", "GOOGLE_GENERATIVE_AI": "gemini", "AI_STUDIO": "gemini",
        "GOOGLE_AI_STUDIO": "gemini", "OPENAI": "openai", "OPEN_AI": "openai", "CHATGPT": "openai", "AZURE_OPENAI": "azure", "AZURE": "azure", "MISTRAL": "mistral", "MISTRALAI": "mistral", "GROQ": "groq", "XAI": "grok",
        "GROK": "grok", "XAI_GROK": "grok", "DEEPSEEK": "deepseek", "PERPLEXITY": "perplexity", "PPLX": "perplexity", "TOGETHERAI": "together", "TOGETHER_AI": "together", "FIREWORKSAI": "fireworks", "FIREWORKS_AI": "fireworks",
        "OPENROUTER": "openrouter", "OPEN_ROUTER": "openrouter", "HUGGINGFACE": "huggingface", "HUGGING_FACE": "huggingface", "CEREBRAS": "cerebras", "QWEN": "qwen", "DASHSCOPE": "qwen", "MOONSHOTAI": "moonshot", "KIMI": "moonshot",
        "ZAI": "zai", "ZHIPU": "zai", "ZHIPUAI": "zai", "NVIDIA": "nvidia", "AWS": "aws", "AWS_BEDROCK": "bedrock", "AMAZON_BEDROCK": "bedrock", "GOOGLE": "google", "VERTEXAI": "vertexai", "VERTEX_AI": "vertexai",
        "GOOGLE_VERTEX": "vertexai", "GOOGLE_VERTEX_AI": "vertexai", "OLLAMA": "ollama", "SAMBANOVA": "sambanova", "DEEPINFRA": "deepinfra", "VOYAGEAI": "voyage", "VOYAGE_AI": "voyage", "JINAAI": "jina", "JINA_AI": "jina",
        "STABILITYAI": "stability", "STABILITY_AI": "stability", "BLACK_FOREST_LABS": "bfl", "FALAI": "fal", "FAL_AI": "fal", "RUNWAYML": "runway", "LUMAAI": "luma", "LUMA_AI": "luma", "ELEVENLABS": "elevenlabs", "ELEVEN_LABS": "elevenlabs",
        "DEEPGRAM": "deepgram", "ASSEMBLYAI": "assemblyai", "ASSEMBLY_AI": "assemblyai", "CARTESIA": "cartesia", "LANGSMITH": "langsmith", "LANGCHAIN": "langsmith", "LLAMAINDEX": "llamaindex", "LLAMA_INDEX": "llamaindex", "LLAMA_CLOUD": "llamaindex",
        "LLAMACLOUD": "llamaindex", "PINECONE": "pinecone", "WEAVIATE": "weaviate", "QDRANT": "qdrant", "TAVILY": "tavily", "EXA_AI": "exa", "FIRECRAWL": "firecrawl", "SERPER": "serper", "BROWSERBASE": "browserbase", "E2B": "e2b",
        "WANDB": "wandb", "WEIGHTS_AND_BIASES": "wandb", "LANGFUSE": "langfuse", "BRAVE_SEARCH": "brave", "GITHUB": "github", "GITLAB": "gitlab", "VERCEL": "vercel", "AI_GATEWAY": "vercel", "VERCEL_AI_GATEWAY": "vercel", "NETLIFY": "netlify", "CLOUDFLARE": "cloudflare", "SUPABASE": "supabase",
        "FIREBASE": "firebase", "GOOGLE_FIREBASE": "firebase", "STRIPE": "stripe", "TWILIO": "twilio", "SENDGRID": "sendgrid", "TWILIO_SENDGRID": "sendgrid", "SLACK": "slack", "DISCORD": "discord", "TELEGRAM": "telegram",
        "NOTION": "notion", "FIGMA": "figma", "INSTAGRAM": "instagram", "FACEBOOK": "meta", "YOUTUBE": "youtube", "GOOGLE_YOUTUBE": "youtube", "TWITTER": "x", "SPOTIFY": "spotify", "DOCKER": "docker", "DOCKERHUB": "docker", "DOCKER_HUB": "docker",
        "NPM": "npm", "NPMJS": "npm", "POSTHOG": "posthog", "PYPI": "pypi", "UPSTASH": "upstash", "AIRTABLE": "airtable", "GOOGLE_MAPS": "googlemaps", "GMAPS": "googlemaps",
    ]
    /// Ordinary words that are also services. They count only in the plain form, such as MY_LINEAR_API_KEY or EXA_KEY_2.
    private static let wary: [String: String] = [
        "COHERE": "cohere", "TOGETHER": "together", "FIREWORKS": "fireworks", "REPLICATE": "replicate", "HF": "huggingface", "MOONSHOT": "moonshot", "MINIMAX": "minimax", "BEDROCK": "bedrock", "VOYAGE": "voyage", "JINA": "jina",
        "STABILITY": "stability", "BFL": "bfl", "FAL": "fal", "RUNWAY": "runway", "LUMA": "luma", "ELEVEN": "elevenlabs", "EXA": "exa", "BRAVE": "brave", "RESEND": "resend", "LINEAR": "linear", "SENTRY": "sentry",
    ]
    /// What may stand before a wary word.
    private static let owners: Set<String> = ["MY", "OUR", "WORK", "PERSONAL", "HOME", "TEAM", "COMPANY", "DEV", "TEST", "TESTING", "STAGING", "PROD", "PRODUCTION", "LOCAL", "DEMO", "OLD", "NEW", "BACKUP",
                                              "NEXT", "PUBLIC", "VITE", "REACT", "APP", "EXPO", "NUXT"]
    private static let secrets: Set<String> = ["KEY", "KEYS", "APIKEY", "TOKEN", "SECRET", "PAT"]
    /// Words that say it's something other than the service's main key, so the title should keep them.
    private static let details: Set<String> = ["ID", "SID", "URL", "URI", "HOST", "ENDPOINT", "BASE", "REGION", "ORG", "ORGANIZATION", "PROJECT", "ACCOUNT", "NAME", "MODEL", "USER", "USERNAME", "EMAIL", "PHONE", "NUMBER",
                                               "WEBHOOK", "SIGNING", "CLIENT", "PUBLIC", "PUBLISHABLE", "ANON", "ADMIN", "SESSION", "VERSION", "BUCKET", "DATABASE", "DB", "PASSWORD", "PORT", "PATH", "CHANNEL", "CHAT", "PAGE"]

    /// Matches whole words only. Two different services in one name means nobody can tell, so neither is picked.
    private static func custom(_ name: String) -> Provider? {
        var words = name.split(separator: "_").map(String.init)
        if words.count == 1 {   // myOpenaiKey
            words = name.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1_$2", options: .regularExpression).split(separator: "_").map(String.init)
        }
        guard words.count <= 12 else { return nil }
        let up = words.map { $0.uppercased() }
        var found: (service: String, at: Range<Int>)?, i = 0
        while i < up.count {
            var hit: (String, Range<Int>)?
            for n in stride(from: min(3, up.count - i), to: 0, by: -1) {
                let part = up[i..<i + n].joined(separator: "_")
                if let s = clear[part] ?? (n == 1 && plain(up, i) ? wary[part] : nil) { hit = (s, i..<i + n); break }
            }
            guard let hit else { i += 1; continue }
            if let found, found.service != hit.0 { return nil }
            if found == nil { found = hit }
            i = hit.1.upperBound
        }
        guard let found, let main = known.first(where: { $0.service == found.service }) else { return nil }
        let brand = ["aws": "AWS", "telegram": "Telegram", "azure": "Azure"][found.service] ?? main.title
        let lead = up[..<found.at.lowerBound], rest = (lead.allSatisfy(owners.contains) ? [] : lead) + up[found.at.upperBound...]
        var text = brand
        if rest.contains(where: details.contains) || !rest.isEmpty && !rest.contains(where: { secrets.contains($0) || owners.contains($0) || $0 == "API" || Int($0) != nil }) {
            text = title(for: (words[..<found.at.lowerBound] + ["\u{1}"] + words[found.at.upperBound...]).joined(separator: "_")).replacingOccurrences(of: "\u{1}", with: brand)
        }
        var p = Provider(main, id: name, title: text)
        // It may be any of the service's secrets, so its format is never judged.
        p.unchecked = true
        return p
    }

    /// Owner words, the service, then straight on to API, KEY, TOKEN or SECRET.
    private static func plain(_ up: [String], _ i: Int) -> Bool {
        guard up[..<i].allSatisfy({ owners.contains($0) }), i + 1 < up.count else { return false }
        if secrets.contains(up[i + 1]) { return true }
        return ["API", "ACCESS", "AUTH", "SECRET"].contains(up[i + 1]) && i + 2 < up.count && secrets.contains(up[i + 2])
    }

    private static let spare: [(UInt32, UInt32)] = [(0xB08CFF, 0x6B46D9), (0x7FE0C3, 0x1F8A8A), (0xF7A1C4, 0xB23A78), (0xB7DB7A, 0x4F8A2E), (0x9CC2F0, 0x3C6CA8), (0xE8C38A, 0x9A6B3A)]

    private static func title(for name: String) -> String {
        let words = name.split(separator: "_").map(String.init)
        var kept = words
        // WEATHER_API_KEY is "Weather", but MAPS_API_ID stays "Maps API ID".
        if let last = kept.last?.uppercased(), ["KEY", "TOKEN"].contains(last) {
            kept.removeLast()
            while let w = kept.last?.uppercased(), ["API", "ACCESS", "SECRET", "AUTH"].contains(w) { kept.removeLast() }
        }
        if kept.isEmpty { kept = words }
        let loud: Set<String> = ["API", "ID", "AWS", "URL", "DB", "AI", "GCP", "SSH", "JWT", "SMTP", "S3", "UI", "IP", "CDN"]
        let title = kept.map { w in
            if loud.contains(w.uppercased()) { return w.uppercased() }
            let rest = w.dropFirst()
            return w.prefix(1).uppercased() + (w == w.uppercased() ? rest.lowercased() : String(rest))
        }.joined(separator: " ")
        return title.isEmpty ? name : title
    }

    /// nil means the value looks right, or there is no known format to check.
    func problem(with value: String) -> String? {
        if value.isEmpty { return "Empty" }
        if Self.isPlaceholder(value) { return "Still the placeholder" }
        if unchecked { return nil }
        let own = Self.canonical(id)
        if let (other, start) = Self.owner(of: value), other.id != own, Self.known.contains(where: { $0.id == own }),
           !(prefixes + hints).contains(where: { $0.count >= start.count && value.hasPrefix($0) }) {   // some services share a start, like Google's
            return "Looks like \(Self.article(other.title)) \(other.title) key"
        }
        guard matchesFormat(value) else { return formatNote ?? "Doesn't look like \(Self.article(title)) \(title) key" }
        if value.count < minLength { return "Looks too short" }
        return nil
    }

    /// False only when this service's keys have a firm format and the value doesn't have it.
    func matchesFormat(_ value: String) -> Bool {
        if prefixes.isEmpty && pattern == nil { return true }
        if prefixes.contains(where: value.hasPrefix) { return true }
        return pattern.map { value.range(of: "\\A(?:\($0))\\z", options: .regularExpression) != nil } ?? false
    }

    /// Text left over from a template rather than a key.
    static func isPlaceholder(_ value: String) -> Bool {
        let v = value.lowercased()
        if v.isEmpty || v.hasPrefix("<") && v.hasSuffix(">") || v.hasPrefix("$") || v.hasPrefix("{{") || v.hasSuffix("...") || v.hasSuffix("…") { return true }
        if Set(v).isSubset(of: ["x", "*", ".", "-", "_", "•"]) || v.hasSuffix("xxxxxx") { return true }
        if ["todo", "none", "null", "secret", "key", "token"].contains(v) || v.hasSuffix("example") { return true }
        return ["your-key", "your_key", "your-api", "your_api", "your-token", "your_token", "your-secret", "your_secret", "your key", "yourkey",
                "changeme", "change-me", "change_me", "replace-me", "replace_me", "placeholder", "key-here", "key_here", "token_here"].contains(where: v.contains)
    }

    /// Starts that more than one service uses, or that are too short or common to prove anything.
    private static let shared: Set<String> = ["sk-", "sk_", "rk_", "pk_", "secret_", "xox", "EA", "IG", "AQ.", "AKIA", "ASIA"]

    /// The service this key certainly belongs to, going by its longest known start.
    static func clearOwner(of value: String) -> Provider? { owner(of: value)?.0 }

    private static func owner(of value: String) -> (Provider, start: String)? {
        var best: (Provider, String)?
        for p in known { for s in p.prefixes + p.hints where value.hasPrefix(s) && s.count > (best?.1.count ?? 0) { best = (p, s) } }
        guard let best, !shared.contains(best.1) else { return nil }
        return best
    }

    static func article(_ word: String) -> String { "AEIOUaeiou".contains(word.first ?? "x") || ["NVIDIA", "npm", "X"].contains(word) ? "an" : "a" }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
