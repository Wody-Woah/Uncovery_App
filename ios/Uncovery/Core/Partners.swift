import Foundation
import Supabase

/// Accountability partners from both sides: the people I chose, the people who chose me, and the
/// alerts they send. Alerts carry a fixed meaning (support or safety); nobody's own words are sent.
enum Partners {
    /// The people this person chose (up to three).
    static func mine(_ uid: String) async -> [MiniProfile] {
        struct P: Decodable { let partner_id: String }
        let ids = ((try? await supabase.from("profile_partners").select("partner_id").eq("user_id", value: uid)
            .execute().value as [P]) ?? []).map(\.partner_id)
        return await profiles(ids)
    }

    /// The people who chose this person as a partner.
    static func choseMe(_ uid: String) async -> [MiniProfile] {
        struct P: Decodable { let user_id: String }
        let ids = ((try? await supabase.from("profile_partners").select("user_id").eq("partner_id", value: uid)
            .execute().value as [P]) ?? []).map(\.user_id)
        return await profiles(ids)
    }

    /// Records an alert to every partner. nil when it failed; otherwise how many were told.
    static func tell(_ uid: String, kind: String, to partners: [MiniProfile]) async -> Int? {
        guard !partners.isEmpty else { return 0 }
        let rows = partners.map { ["user_id": uid, "partner_id": $0.id, "kind": kind] }
        do {
            try await supabase.from("partner_alerts").insert(rows).execute()
            return partners.count
        } catch {
            // The server allows 5 alerts an hour; past that they were already told just now.
            return "\(error)".contains("were just told") ? partners.count : nil
        }
    }

    /// tel: and sms: links built only from digits (and a leading +), with the message body encoded
    /// so a name can't add parameters.
    static func callURL(_ phone: String) -> URL? {
        let p = cleanPhone(phone)
        return p.count >= 7 ? URL(string: "tel:\(p)") : nil
    }

    static func textURL(_ phone: String, body: String) -> URL? {
        let p = cleanPhone(phone)
        guard p.count >= 7 else { return nil }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: " .,!?'\u{2019}-")
        let b = (body.addingPercentEncoding(withAllowedCharacters: allowed) ?? "").replacingOccurrences(of: " ", with: "%20")
        return URL(string: "sms:\(p)&body=\(b)")
    }

    /// Stops being someone's partner. False when the server kept the row.
    static func stepDown(_ uid: String, from personId: String) async -> Bool {
        let gone: [IdOnly] = (try? await supabase.from("profile_partners").delete()
            .eq("user_id", value: personId).eq("partner_id", value: uid)
            .select("user_id").execute().value) ?? []
        return !gone.isEmpty
    }

    // MARK: Phone (optional, shared only with the partners this person chose)

    private struct Contact: Decodable { let user_id: String; let phone: String }

    static func myPhone(_ uid: String) async -> String {
        let rows: [Contact] = (try? await supabase.from("partner_contacts").select("user_id, phone")
            .eq("user_id", value: uid).execute().value) ?? []
        return rows.first?.phone ?? ""
    }

    /// Saves the number, or removes it when blank. False when the server refused.
    static func savePhone(_ uid: String, _ raw: String) async -> Bool {
        let phone = cleanPhone(raw)
        do {
            if phone.isEmpty {
                try await supabase.from("partner_contacts").delete().eq("user_id", value: uid).execute()
            } else {
                try await supabase.from("partner_contacts")
                    .upsert(["user_id": uid, "phone": phone, "updated_at": ISO8601DateFormatter().string(from: .now)], onConflict: "user_id")
                    .execute()
            }
            return true
        } catch {
            return false
        }
    }

    /// Numbers of these people that this person may see (only those who chose them as a partner).
    static func phones(of ids: [String]) async -> [String: String] {
        guard !ids.isEmpty else { return [:] }
        let rows: [Contact] = (try? await supabase.from("partner_contacts").select("user_id, phone")
            .in("user_id", values: ids).execute().value) ?? []
        return Dictionary(rows.map { ($0.user_id, $0.phone) }, uniquingKeysWith: { a, _ in a })
    }

    /// Digits, keeping a leading +.
    static func cleanPhone(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespaces)
        let digits = t.filter(\.isNumber)
        return digits.isEmpty ? "" : (t.hasPrefix("+") ? "+" : "") + digits
    }

    static func profiles(_ ids: [String]) async -> [MiniProfile] {
        guard !ids.isEmpty else { return [] }
        let found: [MiniProfile] = (try? await supabase.from("public_profiles").select("id, display_name, avatar_url")
            .in("id", values: ids).execute().value) ?? []
        // Someone whose profile can't be read still counts; they show as "Member".
        return ids.map { id in found.first { $0.id == id } ?? MiniProfile(id: id, displayName: nil, avatarUrl: nil) }
    }
}

/// One person asking this partner for support (their latest unseen alerts, folded together).
struct PartnerAlert: Identifiable, Hashable {
    let from: MiniProfile
    let kind: String
    let alertIds: [String]
    /// A group both people are in, for "Send a message".
    let groupId: String?
    /// Their phone, when they shared it with their partners.
    let phone: String?
    var id: String { from.id }
}

/// What Today shows a partner: fresh alerts, and people who recently chose them.
struct PartnerInbox {
    var alerts: [PartnerAlert] = []
    var newPickers: [MiniProfile] = []

    private static let seenPickersKey = "uncovery_partner_pickers_seen"
    /// Alerts older than this are left out: by then the moment has passed.
    private static let window: TimeInterval = 3 * 24 * 3600

    static func load(_ uid: String) async -> PartnerInbox {
        struct Row: Decodable { let id: String; let user_id: String; let kind: String; let seen_at: String?; let created_at: String }
        let since = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-window))
        let rows: [Row] = (try? await supabase.from("partner_alerts").select("id, user_id, kind, seen_at, created_at")
            .eq("partner_id", value: uid).gte("created_at", value: since)
            .order("created_at", ascending: false).execute().value) ?? []
        let unseen = rows.filter { $0.seen_at == nil }

        var inbox = PartnerInbox()
        if !unseen.isEmpty {
            let senders = Array(Set(unseen.map(\.user_id)))
            let people = await Partners.profiles(senders)
            async let sharedTask = sharedGroups(uid, with: senders)
            async let phonesTask = Partners.phones(of: senders)
            let shared = await sharedTask, phones = await phonesTask
            // Newest first; a safety alert outranks a support one from the same person.
            for sender in senders.sorted(by: { a, b in
                (unseen.first { $0.user_id == a }?.created_at ?? "") > (unseen.first { $0.user_id == b }?.created_at ?? "")
            }) {
                let theirs = unseen.filter { $0.user_id == sender }
                guard let who = people.first(where: { $0.id == sender }) else { continue }
                inbox.alerts.append(PartnerAlert(from: who, kind: theirs.contains { $0.kind == "safety" } ? "safety" : "support",
                                                 alertIds: theirs.map(\.id), groupId: shared[sender], phone: phones[sender]))
            }
        }

        let seen = Set(UserDefaults.standard.stringArray(forKey: seenPickersKey) ?? [])
        inbox.newPickers = await Partners.choseMe(uid).filter { !seen.contains($0.id) }
        return inbox
    }

    /// The partner has seen these alerts (or reached out); they stop showing on Today.
    static func markSeen(_ alert: PartnerAlert) async {
        let now = ISO8601DateFormatter().string(from: .now)
        _ = try? await supabase.from("partner_alerts").update(["seen_at": now]).in("id", values: alert.alertIds).execute()
    }

    /// "Chose you as a partner" notes are shown once per person, on this device.
    static func acknowledge(_ pickers: [MiniProfile]) {
        let seen = Set(UserDefaults.standard.stringArray(forKey: seenPickersKey) ?? []).union(pickers.map(\.id))
        UserDefaults.standard.set(Array(seen), forKey: seenPickersKey)
    }

    /// For each sender, one group we're both in.
    private static func sharedGroups(_ uid: String, with senders: [String]) async -> [String: String] {
        let mine = ((try? await supabase.from("group_members").select("group_id").eq("user_id", value: uid)
            .execute().value as [GroupIdRow]) ?? []).map(\.group_id)
        guard !mine.isEmpty else { return [:] }
        let pairs: [GroupMemberPair] = (try? await supabase.from("group_members").select("group_id, user_id")
            .in("group_id", values: mine).in("user_id", values: senders).execute().value) ?? []
        var out: [String: String] = [:]
        for p in pairs where out[p.user_id] == nil { out[p.user_id] = p.group_id }
        return out
    }
}
