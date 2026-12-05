import Foundation
import SSMConnectDomain
import Observation

@MainActor @Observable public final class RemoteDevelopmentStateMachine {
    package private(set) var profile: ConnectionProfile
    package private(set) var isOpening = false
    package private(set) var errorMessage: String?
    package private(set) var editorLaunched = false
    package private(set) var leaseMessage: String?
    package private(set) var isRenewingLease = false
    package private(set) var recoveryMessage: String?
    package private(set) var pendingReplacement: EditorReplacement?
    package private(set) var isRecovering = false
    private let platform: WorkflowPlatform
    private let auth: AuthProviding
    private let ec2: EC2Providing
    private let ssm: SSMProviding
    private let keyGenerator: SSHKeyGenerating
    private let root: URL
    private let setup: RemoteSSHSetup
    private let helperPath: () -> String
    private let pluginPath: () -> String?
    private let sshAvailable: () -> Bool
    private let editorPath: () -> String?
    private let editorPreflight: (String) async throws -> Void
    private let ownerIdentity: () -> (pid: Int32, launchDate: Date, bundleID: String)?
    private let leaseOwnerIsActive: (RemoteSSHLease) -> Bool
    private let now: () -> Date
    private let renewalSleep: @Sendable (Duration) async throws -> Void
    private let writeLease: (Data, URL) throws -> Void
    private let launchEditor: (String, [String]) async throws -> Void
    private let recoveryStore: EditorRecoveryStore
    private let recoverySleep: @Sendable (Duration) async throws -> Void
    private let recoveryBudget: Duration
    private var task: Task<Void, Never>?
    private var continuationTask: Task<Void, Never>?
    private var renewalTask: Task<Void, Never>?
    private var renewalGeneration = 0
    private var preparationGeneration = 0
    private var recoveryMonitor: Task<Void, Never>?
    private var lastRecoveryRequest: UUID?
    private var recoverySuspended = false
    private var keys: [UUID: SSHKeyMaterial] = [:]
    private var leases: [UUID: URL] = [:]
    private var grantedLeases: [UUID: RemoteSSHLease] = [:]
    private var leaseExpiries: [UUID: Date] = [:]

    package init(platform: WorkflowPlatform, profile: ConnectionProfile, root: URL, configURL: URL,
         auth: AuthProviding, ec2: EC2Providing, ssm: SSMProviding, keyGenerator: SSHKeyGenerating,
         helperPath: @escaping () -> String, pluginPath: @escaping () -> String?,
         editorPath: @escaping () -> String?, editorPreflight: @escaping (String) async throws -> Void,
         ownerIdentity: @escaping () -> (pid: Int32, launchDate: Date, bundleID: String)?,
         now: @escaping () -> Date = { Date() },
         renewalSleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
         writeLease: @escaping (Data, URL) throws -> Void = { try BrowserPrivateFiles.write($0, to: $1) },
         launchEditor: @escaping (String, [String]) async throws -> Void, resumeStore: (any KeyValueStoring)? = nil,
         recoverySleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
         recoveryBudget: Duration = .seconds(30 * 60),
         leaseOwnerIsActive: @escaping (RemoteSSHLease) -> Bool, sshAvailable: @escaping () -> Bool) {
        self.platform = platform
        self.sshAvailable = sshAvailable
        self.profile = profile
        self.root = root
        self.setup = RemoteSSHSetup(root: root, configURL: configURL)
        self.auth = auth
        self.ec2 = ec2
        self.ssm = ssm
        self.keyGenerator = keyGenerator
        self.helperPath = helperPath
        self.pluginPath = pluginPath
        self.editorPath = editorPath
        self.editorPreflight = editorPreflight
        self.ownerIdentity = ownerIdentity
        self.leaseOwnerIsActive = leaseOwnerIsActive
        self.now = now
        self.renewalSleep = renewalSleep
        self.writeLease = writeLease
        self.launchEditor = launchEditor
        self.recoveryStore = EditorRecoveryStore(store: resumeStore ?? InMemoryKeyValueStore())
        self.recoverySleep = recoverySleep
        self.recoveryBudget = recoveryBudget
        AppQuitHandler.shared.register { [weak self] in self?.terminateForQuit() }
        AppLaunchHandler.shared.register { [weak self] explicit in self?.onLaunch(explicit: explicit) }
    }

    package var isActive: Bool { leases[profile.id] != nil }
    package var leaseExpiry: Date? { leaseExpiries[profile.id] }
    package var setupInstalled: Bool { setup.isInstalled }
    package var setupConfigPath: String { setup.configURL.path }

    public func apply(profile: ConnectionProfile) {
        guard self.profile != profile else { return }
        let sameWorkstation = self.profile.hasSameWorkstation(as: profile)
        task?.cancel()
        preparationGeneration += 1
        task = nil
        isOpening = false
        isRecovering = false
        cancelContinuation()
        recoveryMonitor?.cancel()
        recoveryMonitor = nil
        pendingReplacement = nil
        recoveryMessage = nil
        recoverySuspended = !sameWorkstation
        self.profile = profile
        errorMessage = nil
        editorLaunched = false
        leaseMessage = nil
        if leases[profile.id] != nil, profile.remoteDevelopment?.enabled == true {
            do {
                let lease = try readOwnedLease()
                guard try lease.canReuse(profile: profile, instanceID: lease.instanceID, user: lease.user, now: now()),
                      configuredUser(lease.profile) == configuredUser(profile) else { throw RemoteSSHError.targetChanged }
                scheduleContinuation()
                startRecoveryMonitor()
            } catch {
                leaseMessage = "Editor access was not renewed: \(error.localizedDescription)"
            }
        }
    }

    package func installSetup(consent: Bool) throws { try setup.install(consent: consent) }

    package func restoreSetup() throws {
        guard setup.isInstalled else { throw RemoteSSHError.configurationConflict }
        try recoveryStore.forgetAll()
        stopAll()
        try setup.restore()
    }

    public func onLaunch(explicit: Bool) {
        guard explicit, !isActive, task == nil, profile.remoteDevelopment?.enabled == true else { return }
        do {
            guard let intent = try recoveryStore.intent(for: profile.id) else { return }
            guard intent.profile.hasSameWorkstation(as: profile) else { throw RemoteSSHError.targetChanged }
            beginPreparation(recovering: true)
        } catch { errorMessage = error.localizedDescription }
    }

    package func open() { beginPreparation(recovering: false) }

    package func reconnectExistingWorkspace() {
        do {
            guard try recoveryStore.intent(for: profile.id) != nil else { throw RemoteSSHError.invalidRecoveryState }
            beginPreparation(recovering: true)
        } catch { errorMessage = error.localizedDescription }
    }

    package func approveReplacement(_ id: UUID) {
        guard let candidate = pendingReplacement, candidate.id == id,
              candidate.profile.hasSameWorkstation(as: profile) else {
            errorMessage = RemoteSSHError.targetChanged.localizedDescription
            return
        }
        beginPreparation(recovering: true, approvedInstanceID: candidate.instanceID)
    }

    package func cancelRecovery() {
        recoverySuspended = true
        preparationGeneration += 1
        task?.cancel()
        task = nil
        pendingReplacement = nil
        isOpening = false
        isRecovering = false
        recoveryMessage = "Editor recovery cancelled. Use Reconnect Existing Workspace to retry."
    }

    private func beginPreparation(recovering: Bool, approvedInstanceID: String? = nil) {
        guard task == nil else { return }
        recoverySuspended = false
        cancelContinuation()
        leaseMessage = nil
        pendingReplacement = nil
        recoveryMessage = recovering ? "Restoring access for the original workspace; no editor window will be opened." : nil
        isOpening = true
        isRecovering = recovering
        errorMessage = nil
        editorLaunched = false
        let selected = profile
        preparationGeneration += 1
        let generation = preparationGeneration
        task = Task {
            defer {
                if self.preparationGeneration == generation {
                    self.isOpening = false
                    self.isRecovering = false
                    self.task = nil
                    if !Task.isCancelled, self.profile == selected {
                        self.scheduleContinuation()
                        self.startRecoveryMonitor()
                    }
                }
            }
            do {
                if recovering {
                    try await withStageTimeout("Existing workspace recovery", self.recoveryBudget) {
                        try await self.prepareAndLaunch(recovering: true, approvedInstanceID: approvedInstanceID)
                    }
                } else {
                    try await self.prepareAndLaunch(recovering: false)
                }
            } catch {
                if !Task.isCancelled, self.preparationGeneration == generation {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    package func awaitOpening() async { await task?.value }

    package func stop() {
        cancelRecovery()
        do { try recoveryStore.forget(profile.id) }
        catch { errorMessage = error.localizedDescription }
        stop(profileID: profile.id)
    }

    /// Quitting removes the keys at once: the process ends before Stop's delayed removal would run.
    package func terminateForQuit() { stopAll(removingKeysNow: true) }

    private func stop(profileID: UUID, removingKeyNow: Bool = false) {
        if profileID == profile.id {
            cancelContinuation()
            leaseMessage = nil
            recoveryMonitor?.cancel()
            recoveryMonitor = nil
        }
        leaseExpiries.removeValue(forKey: profileID)
        let granted = grantedLeases.removeValue(forKey: profileID)
        if let path = leases.removeValue(forKey: profileID), FileManager.default.fileExists(atPath: path.path) {
            do {
                guard let granted,
                      try JSONDecoder().decode(RemoteSSHLease.self, from: Data(contentsOf: path)) == granted else {
                    throw RemoteSSHError.configurationConflict
                }
                try FileManager.default.removeItem(at: path)
            } catch { errorMessage = error.localizedDescription }
        }
        let key = keys.removeValue(forKey: profileID)
        if removingKeyNow { key?.remove() } else { Task { try? await Task.sleep(for: .seconds(1)); key?.remove() } }
    }

    private func stopAll(removingKeysNow: Bool = false) {
        task?.cancel()
        preparationGeneration += 1
        task = nil
        isOpening = false
        isRecovering = false
        recoverySuspended = true
        recoveryMonitor?.cancel()
        recoveryMonitor = nil
        pendingReplacement = nil
        cancelContinuation()
        for id in Array(leases.keys) { stop(profileID: id, removingKeyNow: removingKeysNow) }
    }

    private func prepareAndLaunch(recovering: Bool, approvedInstanceID: String? = nil) async throws {
        let profile = profile
        // Capability preflight (AC-25): before sign-in, the editor CLI or any lease write. A
        // missing VS Code keeps the existing message below.
        guard pluginPath().map({ FileManager.default.isExecutableFile(atPath: $0) }) == true else {
            throw CapabilityError.missing(.sessionManagerPlugin)
        }
        guard sshAvailable() else { throw CapabilityError.missing(.openSSH) }
        guard profile.isConfigured, profile.remoteDevelopment?.enabled == true, setup.isInstalled,
              let editor = editorPath(), FileManager.default.isExecutableFile(atPath: editor),
              FileManager.default.isExecutableFile(atPath: helperPath()) else { throw RemoteSSHError.unavailable }
        try await editorPreflight(editor)
        try Task.checkCancellation()
        let arguments = try RemoteSSHConfiguration.arguments(alias: RemoteSSHConfiguration.alias(profile.id), folder: profile.remoteDevelopment?.folder)
        let intent = try recoveryStore.intent(for: profile.id)
        if let intent {
            guard intent.profile.hasSameWorkstation(as: profile) else { throw RemoteSSHError.targetChanged }
        }
        if recovering, intent == nil { throw RemoteSSHError.invalidRecoveryState }
        let credentials = try await (recovering ? auth.refreshIfNeeded(profile: profile) : auth.authenticate(profile: profile))
        try Task.checkCancellation()
        let instance = try await readyInstance(profile: profile, credentials: credentials, intent: intent,
                                             recovering: recovering, approvedInstanceID: approvedInstanceID)
        try Task.checkCancellation()
        let configuredUser = configuredUser(profile)
        let user = try await auth.authorized(profile: profile, credentials: credentials) { credentials in
            configuredUser.isEmpty
                ? try await platform.resolveUsername(credentials, profile.resourceRegion)
                : configuredUser
        }
        try Task.checkCancellation()
        if let intent, intent.user != user { throw RemoteSSHError.targetChanged }
        if leases[profile.id] != nil {
            let lease = try readOwnedLease(allowExpired: true)
            if lease.instanceID != instance.id {
                guard approvedInstanceID == instance.id, lease.user == user else { throw RemoteSSHError.targetChanged }
                stop(profileID: profile.id)
            } else if try !lease.canReuse(profile: profile, instanceID: instance.id, user: user, now: now()) {
                stop(profileID: profile.id)
            }
        }
        if leases[profile.id] == nil {
            let previousURL = root.appendingPathComponent(profile.id.uuidString).appendingPathComponent("lease.json")
            let previousData = try unownedLeaseData(at: previousURL, profileID: profile.id)
            let key = try await keyGenerator.generate()
            defer {
                if keys[profile.id]?.privateKeyPath != key.privateKeyPath { key.remove() }
            }
            try Task.checkCancellation()
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: key.privateKeyPath + ".pub")
            let directory = root.appendingPathComponent(profile.id.uuidString, isDirectory: true)
            let leaseURL = directory.appendingPathComponent("lease.json")
            guard let owner = ownerIdentity() else { throw RemoteSSHError.invalidLease }
            let lease = RemoteSSHLease(profile: profile, instanceID: instance.id, user: user, keyPath: key.privateKeyPath,
                pluginPath: pluginPath() ?? "", ownerPID: owner.pid,
                ownerLaunchDate: owner.launchDate, ownerBundleID: owner.bundleID, generation: UUID(), expiresAt: now().addingTimeInterval(24 * 60 * 60), ownerBuild: InstalledBuild.current)
            let contents = try RemoteSSHConfiguration.contents(lease: lease, leasePath: leaseURL.externalPath,
                helperPath: helperPath(), knownHostsPath: root.appendingPathComponent("known-hosts").externalPath)
            try withPublicationLock {
                guard try unownedLeaseData(at: leaseURL, profileID: profile.id) == previousData else {
                    throw RemoteSSHError.configurationConflict
                }
                try setup.writeHost(contents, profileID: profile.id)
                try writeLease(try JSONEncoder().encode(lease), leaseURL)
                keys[profile.id] = key
                leases[profile.id] = leaseURL
                grantedLeases[profile.id] = lease
                leaseExpiries[profile.id] = lease.expiresAt
            }
        }
        try Task.checkCancellation()
        do { try recoveryStore.remember(EditorRecoveryIntent(profile: profile, instanceID: instance.id, user: user)) }
        catch {
            if recovering { stop(profileID: profile.id) }
            throw error
        }
        if recovering {
            recoveryMessage = "Access prepared for the same workspace. Retry its existing connection; saved server data and live agents are not certified by this transport check."
        } else {
            try await launchEditor(editor, arguments)
            editorLaunched = true
        }
    }

    private func unownedLeaseData(at url: URL, profileID: UUID) throws -> Data? {
        let attributes: [FileAttributeKey: Any]
        do { attributes = try FileManager.default.attributesOfItem(atPath: url.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return nil }
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              platform.ownerOnlyFiles.isOwnerOnly(url, attributes),
              (attributes[.size] as? NSNumber)?.intValue ?? Int.max < 128 * 1024 else {
            throw RemoteSSHError.configurationConflict
        }
        let data = try Data(contentsOf: url)
        guard data.count < 128 * 1024 else { throw RemoteSSHError.configurationConflict }
        let existing = try JSONDecoder().decode(RemoteSSHLease.self, from: data)
        guard existing.profile.id == profileID, !leaseOwnerIsActive(existing) else {
            throw RemoteSSHError.configurationConflict
        }
        return data
    }

    private func withPublicationLock(_ publish: () throws -> Void) throws {
        try BrowserPrivateFiles.directory(root)
        // MainActor serializes local publishers; this persistent lock also excludes other app processes.
        try platform.ownerOnlyFiles.withExclusiveLock(root.appendingPathComponent(".editor-publication.lock"), publish)
    }

    private func readyInstance(profile: ConnectionProfile, credentials: AWSCredentials, intent: EditorRecoveryIntent?,
                               recovering: Bool, approvedInstanceID: String?) async throws -> EC2Instance {
        while true {
            try Task.checkCancellation()
            do {
                var instance = try await auth.authorized(profile: profile, credentials: credentials) { credentials in
                    try await ec2.resolveInstance(tagKey: profile.instanceTagKey, tagValue: profile.instanceTagValue,
                                                 region: profile.resourceRegion, credentials: credentials)
                }
                try Task.checkCancellation()
                if let intent, instance.id != intent.instanceID, approvedInstanceID != instance.id {
                    pendingReplacement = EditorReplacement(profile: profile, previousInstanceID: intent.instanceID,
                                                           instanceID: instance.id, user: intent.user)
                    recoveryMessage = "Review the new physical instance before the original workspace can reconnect."
                    throw RemoteSSHError.replacementApprovalRequired
                }
                guard !instance.state.isTerminal else { throw EC2Error.instanceTerminated(instanceId: instance.id) }
                if instance.state != .running {
                    guard !recovering else { throw RemoteSSHError.workstationNotReady }
                    let id = instance.id
                    instance = try await auth.authorized(profile: profile, credentials: credentials) { credentials in
                        try await ec2.startInstance(instanceId: id, region: profile.resourceRegion, credentials: credentials)
                        return try await ec2.pollUntilRunning(instanceId: id, region: profile.resourceRegion,
                            credentials: credentials, timeout: .seconds(600), interval: .seconds(5))
                    }
                }
                let instanceID = instance.id
                let ssmBudget: Duration = recovering ? .seconds(30) : .seconds(120)
                try await auth.authorized(profile: profile, credentials: credentials) { credentials in
                    try await withStageTimeout("Editor SSM readiness", ssmBudget) { [ssm] in
                        try await ssm.waitForSSMOnline(instanceId: instanceID, region: profile.resourceRegion,
                            credentials: credentials, timeout: ssmBudget, interval: .seconds(5))
                    }
                }
                return instance
            } catch {
                guard recovering, WorkstationRecoveryReadiness.isPending(error)
                    || error is StageTimeoutError || error is URLError else { throw error }
                recoveryMessage = "Waiting for the selected workstation and SSM (up to 30 minutes). No stopped workstation will be started; Cancel Recovery stops this wait."
                try await recoverySleep(.seconds(15))
            }
        }
    }

    package func processRecoveryRequests() {
        guard !recoverySuspended, task == nil, !isRenewingLease, pendingReplacement == nil,
              let url = leases[profile.id], let granted = grantedLeases[profile.id] else { return }
        do {
            guard let request = try EditorRecoveryRequest.read(from: EditorRecoveryRequest.url(for: url), files: platform.ownerOnlyFiles),
                  request.id != lastRecoveryRequest else { return }
            lastRecoveryRequest = request.id
            guard request.profileID == granted.profile.id else { throw RemoteSSHError.configurationConflict }
            if request.generation != granted.generation {
                recoveryMessage = "An earlier recovery notice was ignored; current access is unchanged. Retry the original workspace if needed."
                return
            }
            guard request.matches(granted), try readOwnedLease(allowExpired: true) == granted else {
                throw RemoteSSHError.configurationConflict
            }
            beginPreparation(recovering: true)
        } catch { errorMessage = error.localizedDescription }
    }

    private func startRecoveryMonitor() {
        guard recoveryMonitor == nil, isActive, !recoverySuspended else { return }
        recoveryMonitor = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) }
                catch is CancellationError { return }
                catch { self?.errorMessage = "Editor recovery monitoring stopped. Use Reconnect Existing Workspace."; return }
                guard let self else { return }
                self.processRecoveryRequests()
            }
        }
    }

    package func renewAccess() {
        beginRenewal()
    }

    package func checkLeaseContinuation() {
        guard let expiry = leaseExpiry else { return }
        guard expiry.timeIntervalSince(now()) <= 300 else { scheduleContinuation(); return }
        beginRenewal()
    }

    package func awaitLeaseRenewal() async { await renewalTask?.value }

    private func configuredUser(_ profile: ConnectionProfile) -> String {
        profile.webForwards?.sshUser?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func cancelContinuation() {
        renewalGeneration += 1
        continuationTask?.cancel()
        continuationTask = nil
        renewalTask?.cancel()
        renewalTask = nil
        isRenewingLease = false
    }

    private func scheduleContinuation() {
        continuationTask?.cancel()
        guard let expiry = leaseExpiry else { return }
        let delay = max(0, expiry.timeIntervalSince(now()) - 300)
        let sleep = renewalSleep
        let selected = profile
        let generation = renewalGeneration
        continuationTask = Task { [weak self] in
            do {
                try await sleep(.seconds(delay))
                try Task.checkCancellation()
                guard let self, self.profile == selected, self.renewalGeneration == generation else { return }
                self.checkLeaseContinuation()
            } catch is CancellationError { return }
            catch { self?.leaseMessage = "Editor lease renewal could not be scheduled. Use Renew Editor Access." }
        }
    }

    private func beginRenewal() {
        guard renewalTask == nil, task == nil, leases[profile.id] != nil else { return }
        continuationTask?.cancel()
        continuationTask = nil
        renewalGeneration += 1
        let generation = renewalGeneration
        let selected = profile
        isRenewingLease = true
        leaseMessage = "Renewing editor access; existing windows and channels are unchanged."
        renewalTask = Task {
            defer {
                if self.renewalGeneration == generation {
                    self.isRenewingLease = false
                    self.renewalTask = nil
                }
            }
            for attempt in 0..<3 {
                do {
                    try Task.checkCancellation()
                    let extended = try await self.renewLease(profile: selected)
                    try Task.checkCancellation()
                    guard generation == self.renewalGeneration else { return }
                    self.leaseMessage = extended ? nil
                        : "The existing editor lease deadline is already later. It was not shortened; automatic renewal remains scheduled."
                    self.scheduleContinuation()
                    return
                } catch {
                    guard generation == self.renewalGeneration, !Task.isCancelled else { return }
                    let signInRequired = platform.isRejectedAuthorization(error)
                        || (self.auth as? AuthorizationSession)?.status == .signInRequired
                    if signInRequired { (self.auth as? AuthorizationSession)?.requireSignIn() }
                    let transient = !signInRequired && (error is URLError || error is StageTimeoutError)
                    if transient, attempt < 2, let expiry = self.leaseExpiry,
                       expiry.timeIntervalSince(self.now()) > Double((attempt + 1) * 30 + 60) {
                        self.leaseMessage = "Editor lease renewal is temporarily unavailable; a bounded retry is pending."
                        do { try await self.renewalSleep(.seconds((attempt + 1) * 30)) }
                        catch is CancellationError { return }
                        catch {
                            self.leaseMessage = "Editor lease retry could not be scheduled. Use Renew Editor Access."
                            return
                        }
                        continue
                    }
                    if signInRequired {
                        self.leaseMessage = "Sign In Required to renew editor access. Sign in with SSO, then use Renew Editor Access; the current lease deadline is unchanged."
                    } else if transient {
                        self.leaseMessage = "Editor lease renewal failed after bounded attempts. Check your network and use Renew Editor Access; the current deadline is unchanged."
                    } else {
                        self.leaseMessage = "Editor lease was not extended: \(error.localizedDescription) Use Renew Editor Access after resolving the error."
                    }
                    return
                }
            }
        }
    }

    private func readOwnedLease(allowExpired: Bool = false) throws -> RemoteSSHLease {
        guard let url = leases[profile.id], let owner = ownerIdentity(),
              let granted = grantedLeases[profile.id] else { throw RemoteSSHError.invalidLease }
        let data = try Data(contentsOf: url)
        guard data.count < 128 * 1024 else { throw RemoteSSHError.invalidLease }
        let lease = try JSONDecoder().decode(RemoteSSHLease.self, from: data)
        guard lease == granted else { throw RemoteSSHError.configurationConflict }
        guard lease.ownerPID == owner.pid, lease.ownerLaunchDate == owner.launchDate,
              lease.ownerBundleID == owner.bundleID else { throw RemoteSSHError.invalidLease }
        try lease.validate(path: url.path, ownerActive: allowExpired || lease.expiresAt > now(), files: platform.ownerOnlyFiles)
        return lease
    }

    private func renewLease(profile: ConnectionProfile) async throws -> Bool {
        guard self.profile == profile, profile.remoteDevelopment?.enabled == true,
              let url = leases[profile.id] else { throw RemoteSSHError.invalidLease }
        guard setup.isInstalled else { throw RemoteSSHError.configurationConflict }
        let original = try readOwnedLease()
        guard try original.canReuse(profile: profile, instanceID: original.instanceID, user: original.user, now: now()),
              configuredUser(original.profile) == configuredUser(profile) else { throw RemoteSSHError.targetChanged }
        let originalData = try Data(contentsOf: url)
        let auth = auth
        let ec2 = ec2
        let ssm = ssm
        let resolveUsername = platform.resolveUsername
        let date = now()
        let budget = min(60, original.expiresAt.timeIntervalSince(date))
        guard budget > 0 else { throw RemoteSSHError.invalidLease }
        try await withStageTimeout("Editor lease renewal", .seconds(budget)) {
            let credentials = try await auth.refreshIfNeeded(profile: profile)
            guard credentials.expiration > date else { throw AuthError.signInRequired }
            try Task.checkCancellation()
            let instance = try await ec2.resolveInstance(tagKey: profile.instanceTagKey, tagValue: profile.instanceTagValue,
                                                        region: profile.resourceRegion, credentials: credentials)
            guard instance.id == original.instanceID, instance.state == .running else { throw RemoteSSHError.targetChanged }
            try Task.checkCancellation()
            try await ssm.waitForSSMOnline(instanceId: instance.id, region: profile.resourceRegion, credentials: credentials,
                                         timeout: .seconds(30), interval: .seconds(5))
            let configured = profile.webForwards?.sshUser?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let user = configured.isEmpty
                ? try await resolveUsername(credentials, profile.resourceRegion)
                : configured
            guard user == original.user else { throw RemoteSSHError.targetChanged }
        }
        try Task.checkCancellation()
        guard self.profile == profile, leases[profile.id] == url, setup.isInstalled,
              try Data(contentsOf: url) == originalData else { throw RemoteSSHError.configurationConflict }
        let current = try readOwnedLease()
        guard current.continues(original, ownerActive: true, now: now()) else { throw RemoteSSHError.invalidLease }
        let expiry = now().addingTimeInterval(24 * 60 * 60)
        guard expiry > current.expiresAt else { return false }
        let renewed = current.extending(until: expiry)
        try writeLease(try JSONEncoder().encode(renewed), url)
        grantedLeases[profile.id] = renewed
        leaseExpiries[profile.id] = renewed.expiresAt
        return true
    }
}
