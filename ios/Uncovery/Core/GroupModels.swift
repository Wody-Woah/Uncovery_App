import Foundation

nonisolated struct ChatGroup: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let description: String?
    let isPublic: Bool?
    let createdBy: String?
    let inviteCode: String?

    enum CodingKeys: String, CodingKey {
        case id, name, description
        case isPublic = "is_public"
        case createdBy = "created_by"
        case inviteCode = "invite_code"
    }

    var community: Bool { isPublic == true }
}

nonisolated struct GroupMessage: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let groupId: String
    let userId: String?
    var content: String
    let createdAt: String
    var updatedAt: String?
    let isSystem: Bool
    let month: Int?
    let day: Int?

    enum CodingKeys: String, CodingKey {
        case id, content, month, day
        case groupId = "group_id"
        case userId = "user_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case isSystem = "is_system"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        groupId = try c.decode(String.self, forKey: .groupId)
        userId = try c.decodeIfPresent(String.self, forKey: .userId)
        content = try c.decode(String.self, forKey: .content)
        createdAt = try c.decode(String.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
        // Column arrives with migration 0002; older rows and databases have no system messages.
        isSystem = (try c.decodeIfPresent(Bool.self, forKey: .isSystem)) ?? false
        month = try c.decodeIfPresent(Int.self, forKey: .month)
        day = try c.decodeIfPresent(Int.self, forKey: .day)
    }

    var date: Date { ISODate.parse(createdAt) ?? .distantPast }

    /// Replies are sent as a first line "> Name: quoted text", same as the web app.
    var quoted: String? {
        let first = content.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        return first.hasPrefix("> ") ? String(first.dropFirst(2)) : nil
    }

    var body: String {
        guard quoted != nil else { return content }
        let parts = content.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        return parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }
}

nonisolated struct MiniProfile: Decodable, Sendable, Hashable {
    let id: String
    let displayName: String?
    let avatarUrl: String?

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
    }

    var name: String { displayName ?? "Member" }
    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
}

nonisolated struct MemberRow: Decodable, Sendable { let user_id: String; let role: String? }
nonisolated struct GroupIdRow: Decodable, Sendable { let group_id: String }
/// For `.select()` after a delete, to learn whether RLS let any row go.
nonisolated struct IdOnly: Decodable, Sendable {
    let id: String?
    let user_id: String?
}
nonisolated struct GroupMemberPair: Decodable, Sendable { let group_id: String; let user_id: String }
nonisolated struct ReactionRow: Decodable, Sendable { let message_id: String; let user_id: String; let emoji: String }
nonisolated struct BlockedRow: Decodable, Sendable { let blocked_id: String }
nonisolated struct ReceiptRow: Decodable, Sendable { let group_id: String; let last_read_at: String }
nonisolated struct QuestionRow: Decodable, Sendable { let title: String?; let reflection_question: String? }

nonisolated struct AuthorUpdate: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let title: String
    let body: String?
    let publishedAt: String?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, body
        case publishedAt = "published_at"
        case createdAt = "created_at"
    }
}

let genericQuestion = "What in today\u{2019}s reading do you want to carry with you, and where will you need it?"
let reactionEmojis = ["🙏", "❤️", "👍", "🕊️", "✝️", "💙", "🔥", "🫶", "🙌", "💪", "😊", "😢", "🌿"]
let quickReactions = ["🙏", "❤️", "👍", "💪"]
let reportReasons = ["Harassment", "Spam", "Inappropriate content", "Harmful language", "Other"]
let contactEmail = "george@rootawakeningfarm.org"

let communityRules = """
Groups are for anyone on the recovery journey. All are welcome here.

To keep this a safe space for everyone:
• Treat every member with kindness and respect
• No harassment, threats, or harmful content
• No sharing of personal contact information
• Keep conversations rooted in support and encouragement
• Lift one another up — we are all on this journey together

We have zero tolerance for objectionable content or abusive behavior. Members who do not follow these guidelines may be removed at any time, and reports are reviewed within 24 hours.

You can report any message by pressing and holding it, and block anyone from their name. Questions or concerns? Email \(contactEmail).
"""

/// Whether this person has agreed to the community guidelines on this device. Asked once before
/// they see or post in any group (App Review guideline 1.2).
enum CommunityAgreement {
    private static func key(_ uid: String) -> String { "community_rules_agreed_\(uid)" }
    static func agreed(_ uid: String) -> Bool { !uid.isEmpty && UserDefaults.standard.bool(forKey: key(uid)) }
    static func agree(_ uid: String) { UserDefaults.standard.set(true, forKey: key(uid)) }
}

/// Postgres and Realtime send timestamps with microseconds and sometimes without a zone.
nonisolated enum ISODate {
    static func parse(_ raw: String) -> Date? {
        var s = raw.replacingOccurrences(of: " ", with: "T")
        if let dot = s.firstIndex(of: ".") {
            let rest = s[s.index(after: dot)...]
            let end = rest.firstIndex(where: { !$0.isNumber }) ?? s.endIndex
            s.removeSubrange(dot..<end)
        }
        if s.range(of: #"[+-]\d{2}$"#, options: .regularExpression) != nil { s += ":00" }
        if !s.hasSuffix("Z") && s.range(of: #"[+-]\d{2}:?\d{2}$"#, options: .regularExpression) == nil { s += "Z" }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    static func now() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: .now)
    }

    /// "now", "5m", "3h", "Yesterday", "Tue", "Dec 3" (group list).
    static func short(_ raw: String) -> String {
        guard let d = parse(raw) else { return "" }
        let mins = Int(Date.now.timeIntervalSince(d) / 60)
        if mins < 1 { return "now" }
        if mins < 60 { return "\(mins)m" }
        if mins < 60 * 24 { return "\(mins / 60)h" }
        if Calendar.current.isDateInYesterday(d) { return "Yesterday" }
        if mins < 60 * 24 * 7 { return d.formatted(.dateTime.weekday(.abbreviated)) }
        return d.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "9:41 AM" today, otherwise "Dec 3 · 9:41 AM" (chat bubbles).
    static func bubble(_ raw: String) -> String {
        guard let d = parse(raw) else { return "" }
        let time = d.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(d) ? time : "\(d.formatted(.dateTime.month(.abbreviated).day())) · \(time)"
    }
}

/// Stable color per group name, same palette and hash as the web list.
func groupColor(_ name: String) -> UInt32 {
    let colors: [UInt32] = [0x4F86C6, 0xE07B54, 0x5AAB7E, 0x9B6BBF, 0xD4A843, 0x4EADB5, 0xC95F7A, 0x7A8FBF]
    var hash: Int32 = 0
    for u in name.utf16 { hash = Int32(truncatingIfNeeded: Int(u) &+ (Int(hash) << 5) &- Int(hash)) }
    return colors[Int(abs(Int(hash))) % colors.count]
}

func groupInitials(_ name: String) -> String {
    let words = name.split(whereSeparator: \.isWhitespace)
    if words.count >= 2 { return "\(words[0].prefix(1))\(words[1].prefix(1))".uppercased() }
    return String(name.prefix(2)).uppercased()
}
