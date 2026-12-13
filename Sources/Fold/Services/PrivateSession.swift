import Foundation
import LocalAuthentication

@MainActor
protocol UserAuthenticator: AnyObject {
    func verify(reason: String) async -> Bool
    func cancel()
}

@MainActor
final class MacAuthenticator: UserAuthenticator {
    private var context: LAContext?

    func verify(reason: String) async -> Bool {
        let current = LAContext()
        context = current
        defer { if context === current { context = nil } }
        guard current.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return (try? await current.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true
    }

    func cancel() {
        context?.invalidate()
        context = nil
    }
}

private final class SessionEpoch {
    var valid = true
}

/// A grant is short-lived, usable once, and tied to the exact selection that requested authentication.
final class PrivateGrant {
    private let id: UUID
    private let storageID: UUID
    private let epoch: SessionEpoch
    private let now: () -> TimeInterval
    private let sessionDeadline: TimeInterval
    private let expires: TimeInterval
    private var used = false
    var revoked: Bool { !epoch.valid || now() >= sessionDeadline }

    fileprivate init(clip: Clip, epoch: SessionEpoch, now: @escaping () -> TimeInterval, sessionDeadline: TimeInterval) {
        id = clip.id
        storageID = clip.storageID
        self.epoch = epoch
        self.now = now
        self.sessionDeadline = sessionDeadline
        expires = now() + 5
    }

    func permits(_ clip: Clip) -> Bool {
        guard !used, !revoked, now() < expires, clip.id == id, clip.storageID == storageID else { return false }
        used = true
        return true
    }
}

@MainActor
final class PrivateSession {
    private let authenticator: UserAuthenticator
    private let now: () -> TimeInterval
    private var epoch = SessionEpoch()
    private var deadline: TimeInterval = 0
    private(set) var authenticating = false

    init(authenticator: UserAuthenticator, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.authenticator = authenticator
        self.now = now
    }

    var remaining: TimeInterval { max(0, deadline - now()) }

    func grant(for clip: Clip, duration: TimeInterval, reason: String) async -> PrivateGrant? {
        guard clip.isPrivate, !authenticating else { return nil }
        if remaining <= 0 || duration <= 0 {
            epoch.valid = false
            epoch = SessionEpoch()
            let request = epoch
            authenticating = true
            let accepted = await authenticator.verify(reason: reason)
            guard request === epoch else { return nil }
            authenticating = false
            guard accepted else { return nil }
            deadline = now() + max(0, duration)
        }
        return PrivateGrant(clip: clip, epoch: epoch, now: now, sessionDeadline: duration > 0 ? deadline : .infinity)
    }

    func lock() {
        epoch.valid = false
        epoch = SessionEpoch()
        deadline = 0
        authenticating = false
        authenticator.cancel()
    }
}
