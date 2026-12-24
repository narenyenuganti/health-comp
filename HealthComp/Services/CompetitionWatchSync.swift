import Foundation
import WatchConnectivity

private actor CompetitionWatchSyncTransfer {
    private var lastComplicationTransfer: Date?

    func send(_ snapshot: CompetitionWidgetSnapshot?, material: Bool) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let now = Date.now
        let payload = CompetitionWatchPayload(
            snapshot: snapshot,
            sentAt: now.timeIntervalSince1970,
            faces: snapshot.map { _ in faces().keys.sorted() }
        ).dictionary
        try? session.updateApplicationContext(payload)
        if snapshot == nil {
            session.outstandingFileTransfers.forEach { $0.cancel() }
            if let marksURL { try? FileManager.default.removeItem(at: marksURL) }
        }
        if material,
           session.isComplicationEnabled,
           session.remainingComplicationUserInfoTransfers > 0,
           CompetitionWatchSync.spendsComplicationTransfer(
               isClear: snapshot == nil,
               last: lastComplicationTransfer,
               now: now
           ) {
            session.transferCurrentComplicationUserInfo(payload)
            lastComplicationTransfer = snapshot == nil ? nil : now
        }
    }

    func resend() {
        guard let url = CompetitionWidgetSnapshot.fileURL() else { return }
        if !FileManager.default.fileExists(atPath: url.path) {
            send(nil, material: true)
        } else if let snapshot = CompetitionWidgetSnapshot.load(from: url) {
            send(snapshot, material: false)
            sendFaces()
        }
    }

    func finished(_ name: String, changed: Date) {
        guard let marksURL else { return }
        let current = faces()
        var delivered = marks().filter { current[$0.key] != nil }
        delivered[name] = changed
        try? FileManager.default.createDirectory(
            at: marksURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(delivered).write(to: marksURL, options: .atomic)
    }

    private func sendFaces() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isWatchAppInstalled,
              let directory = CompetitionFaceFiles.directory()
        else { return }
        let delivered = marks()
        let queued = session.outstandingFileTransfers.compactMap { CompetitionFaceFiles.delivery($0.file.metadata) }
        for (name, changed) in faces() where delivered[name] != changed {
            guard !queued.contains(where: { $0.name == name && $0.changed == changed }) else { continue }
            session.transferFile(
                directory.appendingPathComponent(name),
                metadata: [CompetitionFaceFiles.transferKey: name, CompetitionFaceFiles.changedKey: changed]
            )
        }
    }

    private var marksURL: URL? {
        WCSession.default.watchDirectoryURL?.appendingPathComponent("Faces.json")
    }

    private func marks() -> [String: Date] {
        marksURL.flatMap { try? JSONDecoder().decode([String: Date].self, from: Data(contentsOf: $0)) } ?? [:]
    }

    private func faces() -> [String: Date] {
        guard let directory = CompetitionFaceFiles.directory(),
              let files = try? FileManager.default.contentsOfDirectory(
                  at: directory, includingPropertiesForKeys: [.contentModificationDateKey]
              )
        else { return [:] }
        return Dictionary(uniqueKeysWithValues: files.compactMap { url in
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                .map { (url.lastPathComponent, $0) }
        })
    }
}

final class CompetitionWatchSync: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = CompetitionWatchSync()
    static let complicationTransferSpacing: TimeInterval = 30 * 60

    private let transfer = CompetitionWatchSyncTransfer()

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func mirror(_ snapshot: CompetitionWidgetSnapshot?, material: Bool) {
        guard WCSession.isSupported() else { return }
        Task { await transfer.send(snapshot, material: material) }
    }

    static func spendsComplicationTransfer(isClear: Bool, last: Date?, now: Date) -> Bool {
        isClear || last.map { now.timeIntervalSince($0) >= complicationTransferSpacing } ?? true
    }

    func resend() {
        guard WCSession.isSupported() else { return }
        Task { await transfer.resend() }
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard error == nil, let sent = CompetitionFaceFiles.delivery(fileTransfer.file.metadata) else { return }
        Task { await transfer.finished(sent.name, changed: sent.changed) }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        resend()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        resend()
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
