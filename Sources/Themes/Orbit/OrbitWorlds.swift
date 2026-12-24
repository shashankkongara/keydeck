import SwiftUI
import simd

/// What a service's world is made of. The same service always gets the same world.
struct WorldSpec: Equatable {
    enum Kind: Int { case giant = 0, iceGiant, moon, ice, lava, desert, ocean, ringed }
    var kind: Kind
    var colors: [UInt32]          // meaning depends on the kind, see surface() in OrbitShaders
    var air: UInt32
    var airStrength: Float
    var size: Float               // relative to other worlds
    var tilt: Float               // of the axis, radians
    var seed: Float
    var ring: SIMD4<Float> = .zero

    static func of(_ name: String) -> WorldSpec {
        let p = Provider.of(name), h = hash(name)
        guard let s = p.service else { return other(h, Float(h % 97) / 9.7) }
        if let hit = cache[name] { return hit }
        var w = service(s) ?? other(hash(s), Float(hash(s) % 97) / 9.7)
        if s == "telegram" {      // a family of ice moons
            if name.contains("HASH") { w = make(.ice, seed: 8.6, colors: [0x7FA6BE, 0xD9E8EF, 0x3F6E8E, 0xF4F8FA], air: 0x9FD0EA, 0.30, 0.78, 0.30) }
            else if name.contains("BOT") { w = make(.ice, seed: 4.2, colors: [0x6FA9D0, 0xBFE0F2, 0x1F5C86, 0xEAF6FC], air: 0x9FD0EA, 0.40, 0.76, 0.22) }
        } else if name != Provider.known.first(where: { $0.service == s })?.id {      // the same kind of world, but its own one
            w.seed += Float(h % 53) / 7 + 0.4; w.tilt += Float(h % 13) / 60; w.size *= 0.94
            if w.kind == .ringed { w.ring.w = w.seed }
        }
        cache[name] = w; return w
    }
    nonisolated(unsafe) private static var cache: [String: WorldSpec] = [:]      // main thread only

    /// Worlds chosen to suit well-known services: a moon for Moonshot, wind-blown dunes for Mistral, a forest for Black Forest Labs.
    private static func service(_ s: String) -> WorldSpec? {
        func w(_ k: Kind, _ seed: Float, _ c: [UInt32], _ air: UInt32, _ strength: Float, _ size: Float, _ tilt: Float) -> WorldSpec { make(k, seed: seed, colors: c, air: air, strength, size, tilt) }
        switch s {
        case "claude": return w(.lava, 3.1, [0x2B1A15, 0x9A5138, 0xE0531F, 0xFFB46A], 0xF2925E, 0.55, 1.0, 0.20)
        case "gemini": return w(.iceGiant, 6.4, [0x2B55B8, 0x5F95E6, 0xE4EEFC, 0x173577], 0x79A9FF, 0.95, 1.16, 0.45)
        case "instagram": return w(.giant, 2.2, [0xB4553F, 0xEBC08E, 0xA23F5C, 0xC23A3A], 0xF3A878, 0.55, 1.36, 0.16)
        case "openai": return w(.ocean, 1.7, [0x062B33, 0x15766F, 0x4E7A4A, 0x8F8A5C], 0x7ED8C4, 0.95, 0.98, 0.38)
        case "github": return w(.moon, 4.0, [0xA7A9AD, 0x54575E, 0xDADCDF, 0], 0, 0, 0.80, 0.08)
        case "stripe": return w(.ringed, 5.3, [0x8E93B4, 0xD9D3C6, 0xB8AEA0, 0xE8DCC4], 0xC9CBE8, 0.45, 0.92, 0.46)
        case "telegram": return w(.ice, 1.9, [0xB9C4C6, 0xEFEDE6, 0x8A5540, 0xDDB99A], 0xBBD8E6, 0.22, 0.74, 0.12)
        // Models
        case "huggingface": return w(.giant, 3.7, [0xC98A2B, 0xF6DE9A, 0xE2A93A, 0xB5622A], 0xF5D58A, 0.55, 1.26, 0.14)
        case "replicate": return w(.desert, 2.6, [0x7E2F22, 0xC46A4C, 0x4C1F1A, 0xE9D9CF], 0xE09A82, 0.45, 0.88, 0.30)
        case "elevenlabs": return w(.ringed, 1.4, [0xA9A498, 0xE9E5DA, 0x8F8A7F, 0xF1EDE2], 0xE6E1D3, 0.35, 0.90, 0.36)
        case "groq": return w(.lava, 7.7, [0x1E1614, 0x5E3A30, 0xE8401C, 0xFFC07A], 0xE8764A, 0.50, 0.90, 0.16)
        case "mistral": return w(.desert, 5.1, [0xC4702A, 0xEDB35E, 0x9A4318, 0xF6E4C4], 0xF3BC74, 0.70, 0.94, 0.12)
        case "perplexity": return w(.ocean, 3.3, [0x0B3B42, 0x2B8C92, 0xB7A77E, 0xD8CDAA], 0x8FE0E2, 0.95, 0.96, 0.24)
        case "deepseek": return w(.ocean, 8.8, [0x04103A, 0x1E3FA0, 0x243A5E, 0x3E5B84], 0x7C93FF, 1.0, 1.0, 0.10)
        case "grok": return w(.moon, 6.6, [0x4A4B4F, 0x1E1F22, 0x8E9096, 0], 0, 0, 0.78, 0.34)
        case "cohere": return w(.ocean, 5.6, [0x17342D, 0x39695A, 0xC4705A, 0xE0A78E], 0xE6B4A2, 0.75, 0.96, 0.44)
        case "together": return w(.giant, 7.1, [0xB5653C, 0xF0C9B4, 0xC4689E, 0xD8482A], 0xF0B0A8, 0.55, 1.22, 0.30)
        case "fireworks": return w(.lava, 5.9, [0x1B1524, 0x4A3A5E, 0xC23C7E, 0xFFC39A], 0xA98AC8, 0.45, 0.90, 0.40)
        case "openrouter": return w(.ringed, 8.1, [0x76804A, 0xC9CF9C, 0x7C8262, 0xDDE2B8], 0xD2DC9E, 0.40, 0.92, 0.52)
        case "cerebras": return w(.lava, 1.2, [0x2A211E, 0x7A6256, 0xE8621F, 0xFFD08A], 0xE89A68, 0.40, 1.02, 0.06)
        case "qwen": return w(.iceGiant, 2.9, [0x3A3FA8, 0x7F86E0, 0xE6E8FC, 0x23266E], 0x9AA2F4, 0.90, 1.14, 0.70)
        case "moonshot": return w(.moon, 1.5, [0xC9CCD2, 0x6E7580, 0xF2F3F5, 0], 0, 0, 0.82, 0.12)
        case "minimax": return w(.giant, 9.0, [0xA83A44, 0xF0A898, 0xC2466E, 0x8A1F3C], 0xF29A96, 0.55, 1.24, 0.22)
        case "zai": return w(.ice, 5.5, [0x8C9198, 0xD8DBDF, 0x2E3238, 0xF4F5F6], 0xC4CCD6, 0.25, 0.76, 0.26)
        case "nvidia": return w(.ocean, 2.2, [0x0E2A1C, 0x2E6B4A, 0x5C8A24, 0x93AE4A], 0xB4DC7A, 0.85, 0.98, 0.28)
        case "azure": return w(.ocean, 6.1, [0x083A78, 0x2A86C8, 0xD5DDE2, 0xF2F6F8], 0x7FC8F8, 1.0, 1.0, 0.36)
        case "aws": return w(.desert, 7.4, [0x9C5F1E, 0xE0A04A, 0x5A3A1C, 0xEFE3CC], 0xF0BE78, 0.55, 0.92, 0.20)
        case "bedrock": return w(.moon, 9.3, [0x8D86A0, 0x46405C, 0xC8C2D8, 0], 0, 0, 0.86, 0.18)
        case "google": return w(.ocean, 4.4, [0x0C2F66, 0x2F74BC, 0x4C8246, 0xC2A860], 0x8ABCF8, 1.0, 1.02, 0.41)
        case "vertexai": return w(.iceGiant, 8.3, [0x5F8CD0, 0xA8C6EE, 0xF4F8FE, 0x3A62A8], 0xA8CCFA, 0.90, 1.12, 0.24)
        case "ollama": return w(.ice, 7.2, [0xD6D3CC, 0xF6F4EF, 0x8A857C, 0xFFFFFF], 0xE6E6E2, 0.25, 0.80, 0.14)
        case "sambanova": return w(.giant, 5.2, [0x6A568E, 0xCDBFDC, 0x8C6A9E, 0xC86A5A], 0xC4B2E0, 0.55, 1.24, 0.34)
        case "deepinfra": return w(.iceGiant, 4.8, [0x4E5AB0, 0x929CDC, 0xEDEFFB, 0x30387C], 0xAAB2F0, 0.85, 1.10, 0.52)
        case "voyage": return w(.ocean, 7.9, [0x031E24, 0x155A5C, 0x6E6A54, 0xA39C7C], 0x86C8C2, 0.95, 0.98, 0.50)
        case "jina": return w(.ringed, 3.0, [0x2E7E80, 0xA4D2CC, 0xB0584E, 0xE6B4A4], 0x9ED8D2, 0.50, 0.92, 0.42)
        // Image, video and voice
        case "stability": return w(.ringed, 6.7, [0x7B68A8, 0xD2C8E4, 0x9A90B0, 0xE2DAEC], 0xCABEEA, 0.45, 0.92, 0.30)
        case "bfl": return w(.ocean, 9.4, [0x0A1712, 0x1F3A2C, 0x1C3A26, 0x46583A], 0x9CB8A4, 0.75, 0.94, 0.32)
        case "fal": return w(.giant, 6.0, [0xB0588E, 0xF2CCDA, 0xD8889E, 0x8E3470], 0xF0B4D0, 0.55, 1.22, 0.12)
        case "runway": return w(.moon, 2.8, [0x9A968C, 0x3E3C36, 0xE2DED2, 0], 0, 0, 0.78, 0.26)
        case "luma": return w(.iceGiant, 1.6, [0x2F7FA8, 0x7AD0DC, 0xF0FBFD, 0x4A4AA0], 0x8AE0EC, 0.95, 1.14, 0.60)
        case "deepgram": return w(.iceGiant, 7.5, [0x6E3A8C, 0xB884CC, 0xF6EAFA, 0x482060], 0xCDA0E0, 0.80, 1.10, 0.18)
        case "assemblyai": return w(.ice, 3.4, [0x7088C8, 0xD2DCF4, 0x2C3F8E, 0xF2F5FD], 0xA8BAF0, 0.35, 0.80, 0.34)
        case "cartesia": return w(.ringed, 9.1, [0x4A8A5C, 0xBCDCBC, 0x7E9A80, 0xD6E6D0], 0xB4E0BC, 0.45, 0.92, 0.26)
        // Agents, search and data
        case "langsmith": return w(.ice, 6.2, [0x5E8EA8, 0xC6E0EA, 0x1E4A62, 0xEEF7FA], 0xA2D0E8, 0.35, 0.78, 0.40)
        case "llamaindex": return w(.giant, 4.1, [0x6A9CC0, 0xF0D0E0, 0xC48AB8, 0x4A7AB0], 0xE0C4E4, 0.55, 1.22, 0.44)
        case "pinecone": return w(.ocean, 3.9, [0x141C24, 0x31424C, 0x2E4A38, 0x7C7456], 0xA4B8BC, 0.70, 0.92, 0.20)
        case "weaviate": return w(.ocean, 1.1, [0x0E4A3C, 0x3AA078, 0x8AB04C, 0xD0CC78], 0xA8ECBC, 0.90, 0.96, 0.34)
        case "qdrant": return w(.desert, 9.7, [0x6E1C30, 0xB84A5C, 0x3E1220, 0xEED4D6], 0xE08A98, 0.50, 0.88, 0.42)
        case "tavily": return w(.desert, 1.8, [0x6C7CA0, 0xB4C0D8, 0x465070, 0xF0F2F6], 0xBCC8E4, 0.60, 0.88, 0.28)
        case "exa": return w(.iceGiant, 5.7, [0x1C2CA8, 0x4C64E0, 0xDCE2FE, 0x101866], 0x7A90FA, 0.95, 1.10, 0.32)
        case "firecrawl": return w(.lava, 8.4, [0x241512, 0x6E3422, 0xF0520E, 0xFFCE74], 0xF08448, 0.55, 0.92, 0.10)
        case "serper": return w(.ice, 9.9, [0x9CBCCC, 0xE8F2F6, 0x4C7C96, 0xFAFCFD], 0xB8DCEC, 0.30, 0.76, 0.20)
        case "browserbase": return w(.desert, 3.6, [0xB04424, 0xE88A5C, 0x742814, 0xF8E0D2], 0xF4A07C, 0.55, 0.90, 0.36)
        case "e2b": return w(.moon, 7.0, [0xC08A54, 0x6A4626, 0xF0D0A8, 0], 0, 0, 0.78, 0.10)
        case "wandb": return w(.giant, 8.9, [0xC2922E, 0xF6E6B0, 0x7C7A66, 0xD86E2C], 0xF4DC94, 0.50, 1.24, 0.40)
        case "langfuse": return w(.ringed, 2.5, [0x5A84B4, 0xCADAE8, 0xB4645E, 0xE6C0B8], 0xB4D0F0, 0.45, 0.92, 0.56)
        case "brave": return w(.desert, 6.9, [0x9E2F16, 0xE0683A, 0x5E1A10, 0xF6DCCC], 0xF08A60, 0.60, 0.90, 0.16)
        // Developer services
        case "gitlab": return w(.lava, 2.3, [0x32201A, 0x8E5A34, 0xE04A1A, 0xFFB84E], 0xF0A05A, 0.50, 0.92, 0.32)
        case "vercel": return w(.moon, 5.0, [0x6A6D74, 0x101114, 0xFFFFFF, 0], 0, 0, 0.76, 0.50)
        case "netlify": return w(.ocean, 2.7, [0x07383C, 0x22A09E, 0xE0D4A8, 0xF2ECD4], 0x86ECE6, 0.95, 0.94, 0.22)
        case "cloudflare": return w(.giant, 1.3, [0xC87432, 0xF6DDBC, 0xE09A54, 0xF2EADC], 0xF6C48E, 0.60, 1.28, 0.26)
        case "supabase": return w(.iceGiant, 3.2, [0x1E7A58, 0x5CC49A, 0xE6FAF0, 0x0F4A36], 0x7CE4B8, 0.90, 1.12, 0.38)
        case "firebase": return w(.lava, 6.5, [0x3A2414, 0xA8702C, 0xF07A10, 0xFFE088], 0xF8BC54, 0.60, 0.94, 0.24)
        case "slack": return w(.giant, 6.8, [0x5E2E5C, 0xE8D4C4, 0xB84E6A, 0x2E8A78], 0xD8A8C4, 0.50, 1.26, 0.20)
        case "discord": return w(.iceGiant, 9.6, [0x4650B4, 0x8A94EC, 0xEEF0FE, 0x2C347E], 0x9EA8F8, 0.90, 1.12, 0.12)
        case "notion": return w(.moon, 8.0, [0xE4E1DA, 0x8E8A82, 0xFFFFFF, 0], 0, 0, 0.80, 0.22)
        case "twilio": return w(.desert, 8.5, [0x9C2630, 0xDC6A64, 0x5E161E, 0xF4DEDC], 0xF09494, 0.50, 0.90, 0.46)
        case "sendgrid": return w(.iceGiant, 0.7, [0x2C78B0, 0x78C4E4, 0xF2FAFE, 0x1A4C7C], 0x96D8F4, 0.95, 1.10, 0.48)
        case "resend": return w(.ice, 0.9, [0x4C5058, 0x9CA0A8, 0x16181C, 0xE4E6EA], 0xB0B6C0, 0.25, 0.76, 0.32)
        case "linear": return w(.ringed, 7.3, [0x5C64A0, 0xB8BEDC, 0x787C98, 0xD4D8EC], 0xB4BCF0, 0.45, 0.90, 0.20)
        case "figma": return w(.giant, 3.5, [0xC04A32, 0xE8D8D0, 0x7A56B0, 0x2A9A6C], 0xD8B4D8, 0.50, 1.26, 0.36)
        case "meta": return w(.iceGiant, 8.0, [0x1450A8, 0x4A94EC, 0xE4F0FE, 0x0A3068], 0x7AB6FC, 0.95, 1.14, 0.26)
        case "youtube": return w(.desert, 4.7, [0x941A1E, 0xD8443E, 0x540E12, 0xFFF4F2], 0xF08078, 0.50, 0.94, 0.08)
        case "x": return w(.moon, 3.1, [0x33353A, 0x0E0F12, 0x7C8088, 0], 0, 0, 0.78, 0.42)
        case "spotify": return w(.ocean, 0.8, [0x06160E, 0x12482A, 0x2A9A50, 0x7CC46A], 0x7CE0A0, 0.80, 0.94, 0.30)
        case "docker": return w(.ocean, 9.8, [0x0A2C6C, 0x2A6CD0, 0xA8B4C0, 0xE0E6EC], 0x8AB4FC, 1.0, 1.0, 0.18)
        case "npm": return w(.desert, 0.6, [0x8A2424, 0xC85450, 0xE2CFC8, 0xFAF2F0], 0xE89490, 0.45, 0.86, 0.24)
        case "sentry": return w(.ringed, 4.6, [0x3E3260, 0x8A7CAC, 0x6A5C80, 0xBCAED0], 0xA898CC, 0.45, 0.90, 0.48)
        case "posthog": return w(.giant, 0.5, [0x3E5EC0, 0xF4DCA4, 0xE09A34, 0xC4452C], 0xE8CC9C, 0.50, 1.22, 0.28)
        case "pypi": return w(.ocean, 7.0, [0x12385C, 0x3A78AC, 0xD4B044, 0xF0DC8C], 0x94C4EC, 0.90, 0.94, 0.40)
        case "upstash": return w(.iceGiant, 6.9, [0x12805E, 0x58D0A8, 0xEAFCF6, 0x0A5240], 0x7CEAC4, 0.90, 1.08, 0.64)
        case "airtable": return w(.giant, 9.5, [0x2E86AC, 0xF6E2AC, 0xE4B034, 0xC83C50], 0xE4D8B8, 0.50, 1.24, 0.18)
        case "googlemaps": return w(.ocean, 5.4, [0x164C8C, 0x4A98DC, 0x5AA45A, 0xE4CC7C], 0x9ACCF8, 1.0, 0.98, 0.30)
        default: return nil
        }
    }

    /// Everything else gets a world drawn from its own name.
    private static func other(_ h: UInt64, _ seed: Float) -> WorldSpec {
        let t = 0.05 + Float((h >> 8) % 50) / 100
        switch h % 11 {
        case 0: return make(.desert, seed: seed, colors: [0xA8623C, 0xD49A66, 0x7A4631, 0xEFE6DA], air: 0xE8B48A, 0.45, 0.88, t)
        case 1: return make(.giant, seed: seed, colors: [0x8C6A4C, 0xE3D2B2, 0xB98A5C, 0xA8522F], air: 0xE6CFA6, 0.5, 1.28, t)
        case 2: return make(.moon, seed: seed, colors: [0x9C8F80, 0x5A4E44, 0xD8CDBE, 0], air: 0, 0, 0.72, t)
        case 3: return make(.ocean, seed: seed, colors: [0x08204A, 0x1D5D92, 0x7C7347, 0xA38C62], air: 0x86B9F2, 0.95, 0.96, t)
        case 4: return make(.ringed, seed: seed, colors: [0xB59562, 0xEBD9AE, 0xB9A27C, 0xEFE2C4], air: 0xEBD9AE, 0.45, 0.94, 0.42)
        case 5: return make(.ice, seed: seed, colors: [0x9FB4B2, 0xE6EFEA, 0x54776F, 0xF6F8F4], air: 0xBFE2DA, 0.25, 0.76, t)
        case 6: return make(.lava, seed: seed, colors: [0x1B1A1C, 0x4C4442, 0xC83A16, 0xFF9A4A], air: 0xC96A48, 0.35, 0.84, t)
        case 7: return make(.iceGiant, seed: seed, colors: [0x5E9FA6, 0xA9D6D4, 0xF2FAF8, 0x3F7C86], air: 0xB2E6E4, 0.85, 1.12, 0.7)
        case 8: return make(.desert, seed: seed, colors: [0x8F8152, 0xCFC38E, 0x5E5A40, 0xF1EEE0], air: 0xD8D3A8, 0.6, 0.90, t)
        case 9: return make(.giant, seed: seed, colors: [0x5F7383, 0xC6D0D2, 0x8C9CA6, 0xE9E4D6], air: 0xB9CCDA, 0.6, 1.22, t)
        default: return make(.moon, seed: seed, colors: [0x7D8896, 0x3E4650, 0xC5CED8, 0], air: 0, 0, 0.70, t)
        }
    }

    private static func make(_ k: Kind, seed: Float, colors: [UInt32], air: UInt32, _ strength: Float, _ size: Float, _ tilt: Float) -> WorldSpec {
        WorldSpec(kind: k, colors: colors, air: air, airStrength: strength, size: size, tilt: tilt, seed: seed,
                  ring: k == .ringed ? SIMD4(1.32, 2.24, 0.95, seed) : .zero)
    }

    private static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return h ^ (h >> 31)
    }

    /// How far drawing reaches from the centre, in world radii.
    var reach: Float { kind == .ringed ? 2.34 : 1.26 }

    var plainName: String {
        switch kind {
        case .giant: "Banded gas giant"
        case .iceGiant: "Ice giant"
        case .moon: "Cratered moon"
        case .ice: "Ice moon"
        case .lava: "Lava world"
        case .desert: "Desert world"
        case .ocean: "Ocean world"
        case .ringed: "Ringed giant"
        }
    }
}

func linear(_ hex: UInt32) -> SIMD4<Float> {
    func f(_ s: UInt32) -> Float { let c = Float(hex >> s & 255) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return SIMD4(f(16), f(8), f(0), 0)
}

/// What is known about a key, in plain words.
struct OrbitKeyStatus: Equatable {
    enum Tone { case good, plain, warning }
    let tone: Tone, symbol: String, short: String, detail: String
    let badFormat: Bool

    init(_ e: KeyEntry, _ info: KeyInfo?) {
        let p = Provider.of(e.name), title = p.shownTitle
        if let problem = p.problem(with: e.value) {
            tone = .warning; symbol = "exclamationmark.triangle.fill"; short = "Format looks wrong"; badFormat = true
            if e.value.isEmpty { detail = "There's no key here. Replace it with one from \(title)." }
            else if problem.hasPrefix("Doesn't"), (1...3).contains(p.plainStarts.count) {
                detail = "\(title) keys start with \(p.plainStarts.joined(separator: " or ")). This one doesn't, so it may be the wrong text. Copy it again from \(title), then replace it."
            } else if problem == "Looks too short" { detail = "It's shorter than \(Provider.article(title)) \(title) key should be. Copy the whole key again, then replace it." }
            else { detail = "\(problem). Copy the key from \(title), then replace it." }
            return
        }
        badFormat = false
        let when = info?.testedAt.map { ", " + $0.ago } ?? ""
        switch info?.lastTest {
        case .works(let m): tone = .good; symbol = "checkmark"; short = "Works"; detail = m + when
        case .rejected(let m): tone = .warning; symbol = "xmark.octagon.fill"; short = "Refused"; detail = m + when
        case .unknown(let m): tone = .plain; symbol = "questionmark"; short = "Couldn't check"; detail = m + when
        case nil:
            tone = .plain; symbol = "circle"
            if !p.hasFormat { short = "Saved"; detail = "There's no known format to check for this one." }
            else { short = "Looks right"; detail = "The format matches. It hasn't been tested." }
        }
    }
}

extension Provider {
    var shownTitle: String { title }
    /// The shortest starts that cover the rest, so "sk-proj-" and "sk-" become "sk-".
    var plainStarts: [String] { prefixes.filter { p in !prefixes.contains { $0 != p && p.hasPrefix($0) } } }
    /// True when there's a firm format to compare a key with.
    var hasFormat: Bool { Provider.known.contains { $0.id == Provider.canonical(id) } && (!prefixes.isEmpty || pattern != nil) }
}

extension Date {
    var ago: String {
        let s = max(0, -sane.timeIntervalSinceNow)
        func n(_ v: Double, _ unit: String) -> String { let i = Int(v); return "\(i) \(unit)\(i == 1 ? "" : "s") ago" }
        if s < 60 { return "just now" }
        if s < 3600 { return n(s / 60, "minute") }
        if s < 86_400 { return n(s / 3600, "hour") }
        if s < 86_400 * 60 { return n(s / 86_400, "day") }
        if s < 86_400 * 365 { return n(s / (86_400 * 30.4), "month") }
        return n(s / (86_400 * 365), "year")
    }
}
