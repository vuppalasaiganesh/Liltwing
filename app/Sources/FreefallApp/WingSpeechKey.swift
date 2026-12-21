import FreefallClient
import FreefallCore
import SwiftUI

/// Names people know for the Keychain accounts, used in every key picker.
enum KeyNames {
    static let groq = "GROQ_API_KEY"
    static var all: [String] { BrainLaunch.keyAccounts.contains(groq) ? BrainLaunch.keyAccounts : BrainLaunch.keyAccounts + [groq] }

    static func label(_ account: String) -> String {
        switch account {
        case "OPENAI_API_KEY": return "OpenAI"
        case "ANTHROPIC_API_KEY": return "Anthropic (Claude)"
        case "GEMINI_API_KEY": return "Gemini (Google)"
        case "OPENROUTER_API_KEY": return "OpenRouter"
        case "DEEPSEEK_API_KEY": return "DeepSeek"
        case groq: return "Groq"
        default: return account.replacingOccurrences(of: "_API_KEY", with: "").capitalized
        }
    }

    /// What the key is used for, shown on hover.
    static func use(_ account: String) -> String {
        account == groq
            ? "Groq runs Qwen 3.8, a vision model, very fast, with a free plan. It can plan when you pick Groq as the model, and turns your voice into text after “Hey Wing”."
            : "Used for planning when you pick this model, and for hands-free speech when it matches."
    }

    static func whereToGet(_ account: String) -> String {
        return BrainLaunch.providers.first { $0.keyAccount == account }?.keyHint ?? ""
    }
}

extension WingTranscriber {
    /// What each speech choice does, in plain words (hover text and notes).
    var explanation: String {
        switch self {
        case .auto: return "Wing picks for you: the service that matches your model's key, then any saved key, then this Mac."
        case .gemini: return "Your Gemini key turns speech into text. Accurate, a few seconds per request."
        case .openai: return "OpenAI Whisper with your OpenAI key."
        case .groq: return "Groq Whisper: very fast, with a free plan. Needs a Groq key."
        case .device: return "Apple's recognizer on this Mac. No key and nothing leaves the Mac, but less accurate."
        }
    }
}

/// A one-line key box for the speech service picked for "Hey Wing", shown
/// only when that service has no key yet.
struct WingSpeechKeyField: View {
    let service: WingTranscriber
    var onSaved: () -> Void = {}
    @ViewState private var value = ""
    @ViewState private var saved = false

    var account: String? { service.accounts.first }

    var body: some View {
        if let account, !saved, !service.accounts.contains(where: { KeychainStore.has(account: $0) }) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    SecureField("Paste your \(service.label) key", text: $value)
                        .help("Saved in your login Keychain. Wing never shows it again.")
                    Button("Save") {
                        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        value = ""
                        if !key.isEmpty, KeychainStore.save(key, account: account) { saved = true; onSaved() }
                    }
                    .disabled(value.trimmingCharacters(in: .whitespaces).isEmpty)
                    .help("Save the key and use \(service.label) for Hey Wing")
                }
                Text("No \(service.label) key yet. Get one at \(KeyNames.whereToGet(account)). Until then Wing uses this Mac's recognizer.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
