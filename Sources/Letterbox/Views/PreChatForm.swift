import SwiftUI

/// What the business asks before a chat starts (Settings > In-app chat >
/// Pre-chat form): name, email and phone, and its own questions. Anything
/// answered before, or known from `identify`, isn't asked again.
struct PreChatValues {
    var name = ""
    var email = ""
    var phone = ""
    var answers: [String: String] = [:]
    var checks: [String: Bool] = [:]

    enum Missing: Error {
        case field(String)
        case question(String)

        @MainActor func message(_ store: ChatStore) -> String {
            switch self {
            case .field(let key): return "\(store.s(key)) *"
            case .question(let label): return "\(label) *"
            }
        }
    }

    /// The details to start the chat with, or what's still missing.
    func details(_ preChat: PreChat, visitor: VisitorInfo) -> Result<[String: Any], Missing> {
        var details: [String: Any] = [:]
        for field in PreChatForm.fields(preChat, visitor: visitor) {
            switch field {
            case .name, .email, .phone:
                let value = self[field].trimmingCharacters(in: .whitespacesAndNewlines)
                if value.isEmpty {
                    if field.required(preChat) { return .failure(.field(field.labelKey)) }
                } else {
                    details[field.key] = value
                }
            case .question(let question):
                var answers = details["answers"] as? [String: Any] ?? [:]
                if question.type == "checkbox" {
                    let checked = checks[question.id] ?? false
                    if question.required && !checked { return .failure(.question(question.label)) }
                    answers[question.id] = checked
                } else {
                    let value = (self.answers[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if value.isEmpty {
                        if question.required { return .failure(.question(question.label)) }
                        continue
                    }
                    answers[question.id] = question.type == "number" ? (Double(value.replacingOccurrences(of: ",", with: ".")) ?? value) as Any : value
                }
                details["answers"] = answers
            }
        }
        return .success(details)
    }

    subscript(field: PreChatForm.Field) -> String {
        switch field {
        case .name: return name
        case .email: return email
        case .phone: return phone
        case .question(let q): return answers[q.id] ?? ""
        }
    }
}

struct PreChatForm: View {
    let preChat: PreChat
    let visitor: VisitorInfo
    @ObservedObject var store: ChatStore
    @Binding var values: PreChatValues

    enum Field: Hashable, Identifiable {
        case name, email, phone
        case question(PreChatQuestion)

        var id: String {
            switch self {
            case .name: return "name"
            case .email: return "email"
            case .phone: return "phone"
            case .question(let q): return "q:\(q.id)"
            }
        }

        var key: String { id }

        var labelKey: String {
            switch self {
            case .name: return "fieldName"
            case .email: return "fieldEmail"
            case .phone: return "fieldPhone"
            case .question: return ""
            }
        }

        func required(_ preChat: PreChat) -> Bool {
            switch self {
            case .name: return preChat.name == "required"
            case .email: return preChat.email == "required"
            case .phone: return preChat.phone == "required"
            case .question(let q): return q.required
            }
        }
    }

    static func fields(_ preChat: PreChat, visitor: VisitorInfo) -> [Field] {
        guard preChat.enabled else { return [] }
        var fields: [Field] = []
        if preChat.name != "off" && (visitor.name ?? "").isEmpty { fields.append(.name) }
        if preChat.email != "off" && (visitor.email ?? "").isEmpty { fields.append(.email) }
        if preChat.phone != "off" && (visitor.phone ?? "").isEmpty { fields.append(.phone) }
        for question in preChat.questions ?? [] where !visitor.answered.contains(question.id) {
            fields.append(.question(question))
        }
        return fields
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !preChat.message.isEmpty {
                Text(preChat.message)
                    .font(.chat(.subheadline))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            ForEach(Self.fields(preChat, visitor: visitor)) { field in
                input(field)
            }
        }
        .padding(14)
        .background(ChatColors.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder
    private func input(_ field: Field) -> some View {
        let suffix = field.required(preChat) ? "" : " (\(store.s("optional")))"
        switch field {
        case .name:
            box(TextField(store.s("fieldName") + suffix, text: $values.name)
                .textContentType(.name))
        case .email:
            box(TextField(store.s("fieldEmail") + suffix, text: $values.email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled())
        case .phone:
            box(TextField(store.s("fieldPhone") + suffix, text: $values.phone)
                .textContentType(.telephoneNumber)
                .keyboardType(.phonePad))
        case .question(let question):
            let label = question.label + suffix
            let text = Binding(get: { values.answers[question.id] ?? "" }, set: { values.answers[question.id] = $0 })
            switch question.type {
            case "checkbox":
                Toggle(label, isOn: Binding(get: { values.checks[question.id] ?? false }, set: { values.checks[question.id] = $0 }))
                    .font(.chat(.subheadline))
            case "select":
                Picker(label, selection: text) {
                    Text(label).tag("")
                    ForEach(question.options ?? [], id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
            case "number":
                box(TextField(label, text: text).keyboardType(.decimalPad))
            case "textarea":
                box(TextField(label, text: text, axis: .vertical).lineLimit(2...4))
            default:
                box(TextField(label, text: text))
            }
        }
    }

    private func box(_ content: some View) -> some View {
        content
            .font(.chat(.body))
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
