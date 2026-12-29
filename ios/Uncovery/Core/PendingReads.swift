import Foundation
import Supabase

/// Reads finished with no signal, saved on the phone and sent once the app is back online, plus
/// the last read history fetched, so the streak still shows offline.
enum PendingReads {
    nonisolated struct Read: Codable, Sendable, Equatable {
        let userId: String
        let month: Int
        let day: Int
        let year: Int
        let readOn: String
        let isToday: Bool

        var row: ReadRow { ReadRow(read_on: readOn, month: month, day: day) }
    }

    private static let pendingKey = "pending_devotion_reads"
    private static func historyKey(_ uid: String) -> String { "devotion_reads_history_\(uid)" }

    static func isOffline(_ error: Error) -> Bool { (error as NSError).domain == NSURLErrorDomain }

    // MARK: Queue

    static func pending(_ uid: String) -> [Read] { all().filter { $0.userId == uid } }

    static func add(_ read: Read) {
        var list = all()
        guard !list.contains(read) else { return }
        list.append(read)
        save(list)
    }

    /// Sends what's waiting. Ones the server already has count as sent; network failures stay.
    static func flush() async {
        var left: [Read] = []
        for r in all() {
            let row: [String: AnyJSON] = [
                "user_id": .string(r.userId), "month": .integer(r.month), "day": .integer(r.day),
                "year": .integer(r.year), "read_on": .string(r.readOn),
            ]
            do {
                if r.isToday {
                    try await supabase.from("devotion_reads").upsert(row, onConflict: "user_id,month,day,year").execute()
                } else {
                    try await supabase.from("devotion_reads").insert(row).execute()
                }
            } catch {
                if isOffline(error) { left.append(r) }
            }
        }
        save(left)
    }

    private static func all() -> [Read] {
        guard let data = UserDefaults.standard.data(forKey: pendingKey) else { return [] }
        return (try? JSONDecoder().decode([Read].self, from: data)) ?? []
    }

    private static func save(_ list: [Read]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: pendingKey)
    }

    // MARK: Last fetched history

    static func saveHistory(_ rows: [ReadRow], uid: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(rows), forKey: historyKey(uid))
    }

    static func history(_ uid: String) -> [ReadRow] {
        guard let data = UserDefaults.standard.data(forKey: historyKey(uid)) else { return [] }
        return (try? JSONDecoder().decode([ReadRow].self, from: data)) ?? []
    }
}
