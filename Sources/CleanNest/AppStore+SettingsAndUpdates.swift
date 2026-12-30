import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
@preconcurrency import UserNotifications
import CleanNestCore
import CleanNestMutation


extension GitHubReleaseInfo {
    var updateDisplayVersion: String {
        resolvedBuild.map { CNL10n.format("%@（构建 %@）", tagName, $0) } ?? tagName
    }

    var updatePromptID: String {
        resolvedBuild.map { tagName + "#" + $0 } ?? tagName
    }
}

@MainActor
extension AppStore {
    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func setAppearancePreference(_ preference: AppAppearancePreference) {
        appearancePreference = preference
        if !demoMode {
            settings.set(preference.rawValue, forKey: "appearancePreference")
        }
    }

    func openFullDiskAccessSettings() {
        let now = Date()
        guard !waitingForFullDiskAccessReturn,
              now.timeIntervalSince(lastFullDiskAccessSettingsOpenAttempt) >= 1.5,
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") else { return }

        lastFullDiskAccessSettingsOpenAttempt = now
        waitingForFullDiskAccessReturn = true
        didResignAfterOpeningFullDiskAccessSettings = false
        guard NSWorkspace.shared.open(url) else {
            waitingForFullDiskAccessReturn = false
            lastTechnicalDetail = "未能打开 macOS 的完全磁盘访问设置。请手动打开“系统设置 > 隐私与安全性 > 完全磁盘访问”。"
            return
        }
        // Opening System Settings only starts a user-controlled flow. The
        // access state changes solely after a later probe succeeds.
    }

    var menuBarAvailableUpdateRelease: GitHubReleaseInfo? {
        if case .updateAvailable(_, let release) = appUpdateState {
            guard skippedAppUpdateVersionTag != release.updatePromptID else { return nil }
            return release
        }
        return nil
    }

    var currentUpdatePresentationSurface: AppUpdatePresentationSurface {
        if isMainWindowVisible {
            return .mainWindow
        }
        let hasVisibleDesktopCards = desktopWidgetsEnabled
            && (desktopWidgetShowMemoryCard || desktopWidgetShowStorageCard || desktopWidgetShowGuardCard)
        if hasVisibleDesktopCards {
            return .desktopWidgets
        }
        return .menuBarOnly
    }

    var resolvedUpdateRelaunchMode: AppUpdateRelaunchMode {
        CleanNestLaunchContext.menuBarOnly || !isMainWindowVisible ? .menubarOnly : .window
    }

    func openUpdateCheckerFromMenuBar(startDownloadIfIdle: Bool = false) {
        showingUpdateChecker = true
        if startDownloadIfIdle,
           case .updateAvailable(_, let release) = appUpdateState,
           release.installerPackage != nil,
           case .idle = appUpdateDownloadState {
            downloadAndPrepareUpdate()
        }
    }

    func presentUpdateChecker() {
        showingUpdateChecker = true
        // Reopening the window is not a new network request. Existing Release and
        // verified-package state stays visible until the user explicitly checks.
        guard case .idle = appUpdateState else { return }
        Task { await checkForUpdates() }
    }

    func remindLaterForAvailableUpdate(now: Date = Date()) {
        if case .updateAvailable(_, let release) = appUpdateState {
            let until = now.addingTimeInterval(AppUpdatePromptPolicy.remindLaterInterval)
            appUpdateRemindLaterUntil = until
            appUpdateRemindLaterVersionTag = release.updatePromptID
            if !demoMode {
                settings.set(until, forKey: "appUpdateRemindLaterUntil")
                settings.set(release.updatePromptID, forKey: "appUpdateRemindLaterVersionTag")
            }
        }
        pendingDeferredUpdatePromptRelease = nil
        showingUpdateChecker = false
    }

    func skipAvailableUpdateVersion() {
        if case .updateAvailable(_, let release) = appUpdateState {
            skippedAppUpdateVersionTag = release.updatePromptID
            if !demoMode {
                settings.set(release.updatePromptID, forKey: "skippedAppUpdateVersionTag")
            }
        }
        pendingDeferredUpdatePromptRelease = nil
        showingUpdateChecker = false
    }

    func markAutomaticUpdatePromptPresented(for release: GitHubReleaseInfo) {
        guard !demoMode else { return }
        settings.set(release.updatePromptID, forKey: "lastAutomaticUpdatePromptTag")
    }

    func evaluateAutomaticUpdatePrompt(for release: GitHubReleaseInfo, now: Date = Date()) {
        let decision = AppUpdatePromptPolicy.decision(
            releasePromptID: release.updatePromptID,
            surface: currentUpdatePresentationSurface,
            hasActiveWriteOperation: hasActiveDestructiveOrWriteOperation,
            skippedVersionID: skippedAppUpdateVersionTag,
            remindLaterUntil: appUpdateRemindLaterUntil,
            remindLaterVersionID: appUpdateRemindLaterVersionTag,
            alreadyPromptedVersionID: settings.string(forKey: "lastAutomaticUpdatePromptTag"),
            now: now
        )
        switch decision {
        case .presentWindow:
            pendingDeferredUpdatePromptRelease = nil
            showingUpdateChecker = true
        case .deferUntilIdle:
            pendingDeferredUpdatePromptRelease = release
        case .presentMenuBarBannerAndNotification:
            // Do not record lastAutomaticUpdatePromptTag before the user actually
            // sees the prompt window; keep the menu bar banner and deliver a system
            // notification so the update is never silently swallowed.
            pendingDeferredUpdatePromptRelease = release
            deliverMenuBarUpdateNotification(for: release)
        case .suppressSkippedVersion, .suppressRemindLaterCooldown, .suppressAlreadyPrompted:
            pendingDeferredUpdatePromptRelease = nil
        }
    }

    func presentDeferredUpdatePromptIfIdle(now: Date = Date()) {
        guard let release = pendingDeferredUpdatePromptRelease,
              !showingUpdateChecker,
              !hasActiveDestructiveOrWriteOperation else { return }
        guard currentUpdatePresentationSurface != .menuBarOnly else { return }
        evaluateAutomaticUpdatePrompt(for: release, now: now)
    }

    private func deliverMenuBarUpdateNotification(for release: GitHubReleaseInfo) {
        guard !demoMode,
              Bundle.main.bundleURL.pathExtension == "app",
              lastDeliveredUpdateNotificationID != release.updatePromptID else { return }
        lastDeliveredUpdateNotificationID = release.updatePromptID
        let center = UNUserNotificationCenter.current()
        let currentVersion = AppMetadata.shortVersion ?? ""
        let targetDisplay = release.updateDisplayVersion
        center.getNotificationSettings { settings in
            let post = {
                let content = UNMutableNotificationContent()
                content.title = CNL10n.format("CleanNest 发现新版本 %@", targetDisplay)
                if !currentVersion.isEmpty {
                    content.body = CNL10n.format("当前版本 v%@ → %@，点击查看更新亮点并安装。", currentVersion, targetDisplay)
                } else {
                    content.body = CNL10n.string("点击查看更新亮点并安装。")
                }
                content.sound = .default
                let request = UNNotificationRequest(
                    identifier: "com.zone.cleannest.update.\(release.updatePromptID)",
                    content: content,
                    trigger: nil
                )
                center.add(request, withCompletionHandler: nil)
            }
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                post()
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted { post() }
                }
            default:
                break
            }
        }
    }

    func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        automaticallyChecksForUpdates = enabled
        if !demoMode { settings.set(enabled, forKey: "automaticallyChecksForUpdates") }
        guard enabled else {
            automaticAppUpdateCheckTask?.cancel()
            automaticAppUpdateCheckTask = nil
            periodicAppUpdateCheckTask?.cancel()
            periodicAppUpdateCheckTask = nil
            if appUpdateCheckIsAutomatic {
                appUpdateCheckID = UUID()
                appUpdateCheckIsAutomatic = false
                appUpdateState = lastSuccessfulAppUpdateState ?? .idle
            }
            return
        }
        scheduleAutomaticAppUpdateCheck()
    }

    func checkForUpdates(automatic: Bool = false) async {
        guard !appUpdateState.isChecking, !appUpdateDownloadState.isBusy else { return }
        let now = Date()
        let activeGitHubCooldown = nextAppUpdateAttemptAt.flatMap { now < $0 ? $0 : nil }
        if automatic, activeGitHubCooldown != nil {
            return
        }
        if !automatic {
            automaticAppUpdateCheckTask?.cancel()
            automaticAppUpdateCheckTask = nil
        }
        guard let currentVersion = AppMetadata.shortVersion, !currentVersion.isEmpty else {
            appUpdateState = .failed(
                currentVersion: CNL10n.string("开发构建"),
                message: CNL10n.string("当前构建没有可比较的版本号。请使用打包后的 CleanNest.app 检查更新。")
            )
            return
        }

        let checkID = UUID()
        appUpdateCheckID = checkID
        appUpdateCheckIsAutomatic = automatic
        appUpdateState = .checking(currentVersion: currentVersion)
        appUpdateNotice = nil
        lastAppUpdateCheckAt = now
        if !demoMode { settings.set(now, forKey: "lastAppUpdateCheckAt") }

        if demoMode {
            appUpdateState = .updateAvailable(
                currentVersion: currentVersion,
                release: Self.demoUpdateRelease
            )
            return
        }

        do {
            guard let release = try await appUpdateClient.latestRelease(
                allowGitHubAPIFallback: activeGitHubCooldown == nil
            ) else {
                guard appUpdateCheckID == checkID else { return }
                appUpdateState = .noPublishedRelease(currentVersion: currentVersion)
                lastSuccessfulAppUpdateState = appUpdateState
                markAppUpdateCheckSucceeded(at: Date())
                return
            }

            let decision = try AppUpdatePolicy.decision(
                localVersion: currentVersion,
                localBuild: AppMetadata.build,
                release: release
            )
            guard appUpdateCheckID == checkID else { return }
            switch decision {
            case .updateAvailable:
                appUpdateState = .updateAvailable(currentVersion: currentVersion, release: release)
                reconcileVerifiedPackage(with: release)
                if automatic {
                    evaluateAutomaticUpdatePrompt(for: release)
                }
            case .upToDate:
                appUpdateState = .upToDate(currentVersion: currentVersion, release: release)
                pendingDeferredUpdatePromptRelease = nil
                clearStaleUpdatePackagesAfterUpToDate()
            case .localVersionAhead:
                appUpdateState = .localVersionAhead(currentVersion: currentVersion, release: release)
                pendingDeferredUpdatePromptRelease = nil
                clearStaleUpdatePackagesAfterUpToDate()
            }
            lastSuccessfulAppUpdateState = appUpdateState
            markAppUpdateCheckSucceeded(at: Date(), localVersion: currentVersion)
        } catch {
            guard appUpdateCheckID == checkID else { return }
            var message = localizedAppUpdateError(error)
            if case AppUpdateClientError.rateLimited(let retryAt) = error {
                nextAppUpdateAttemptAt = retryAt ?? Date().addingTimeInterval(AppUpdateRateLimitPolicy.fallbackDelay)
                settings.set(nextAppUpdateAttemptAt, forKey: "nextAppUpdateAttemptAt")
            } else if let activeGitHubCooldown {
                // Keep the existing GitHub rate-limit cooldown timestamp while mirrors are unreachable or unpopulated.
                nextAppUpdateAttemptAt = activeGitHubCooldown
                settings.set(activeGitHubCooldown, forKey: "nextAppUpdateAttemptAt")
                message = AppUpdateClientError.rateLimited(retryAt: activeGitHubCooldown).localizedDescription
            }
            // A transient automatic query failure stays silent and never invalidates
            // the last known Release or the separately persisted, verified download.
            if automatic {
                appUpdateState = lastSuccessfulAppUpdateState ?? .idle
                appUpdateNotice = nil
            } else if let lastSuccessfulAppUpdateState {
                appUpdateState = lastSuccessfulAppUpdateState
                appUpdateNotice = message
            } else {
                appUpdateState = .failed(currentVersion: currentVersion, message: message)
            }
        }
    }

    func downloadAndPrepareUpdate() {
        guard case .updateAvailable(_, let release) = appUpdateState,
              let package = release.installerPackage,
              !appUpdateDownloadState.isBusy else { return }

        let downloadID = UUID()
        appUpdateDownloadID = downloadID
        if let verifiedAppUpdatePackage, verifiedAppUpdatePackage.matches(release: release) {
            appUpdateDownloadState = .verifying(
                packageURL: verifiedAppUpdatePackage.fileURL,
                package: package
            )
            appUpdateDownloadTask = Task { [weak self] in
                guard let self else { return }
                do {
                    try await Task.detached(priority: .utility) {
                        try verifiedAppUpdatePackage.revalidate()
                    }.value
                    guard self.appUpdateDownloadID == downloadID else { return }
                    self.appUpdateDownloadState = .readyToInstall(
                        packageURL: verifiedAppUpdatePackage.fileURL,
                        package: package
                    )
                } catch {
                    guard self.appUpdateDownloadID == downloadID else { return }
                    self.invalidateAppUpdateDownload(removeFile: true)
                    self.appUpdateDownloadState = .failed(
                        message: localizedAppUpdateError(error),
                        package: package
                    )
                }
                self.appUpdateDownloadTask = nil
            }
            return
        }

        // Only confirmed metadata for a different asset invalidates the old
        // package. Reopening a window or an offline query never reaches here.
        invalidateAppUpdateDownload(removeFile: true)
        appUpdateDownloadID = downloadID
        appUpdateDownloadState = .downloading(package: package)
        appUpdateDownloadTask = Task { [weak self] in
            guard let self else { return }
            do {
                if self.demoMode {
                    try await Task.sleep(for: .milliseconds(500))
                    guard self.appUpdateDownloadID == downloadID else { return }
                    let placeholderURL = URL(fileURLWithPath: "/tmp/CleanNest-demo-update.pkg")
                    self.appUpdateDownloadState = .verifying(
                        packageURL: placeholderURL,
                        package: package
                    )
                    try await Task.sleep(for: .milliseconds(500))
                    guard self.appUpdateDownloadID == downloadID else { return }
                    self.appUpdateDownloadState = .failed(
                        message: CNL10n.string("演示模式只展示更新流程，不会下载安装包或打开安装器。"),
                        package: package
                    )
                    self.appUpdateDownloadTask = nil
                    return
                }

                let downloaded = try await self.appUpdateClient.downloadInstallerPackage(for: release)
                guard self.appUpdateDownloadID == downloadID else { return }
                self.appUpdateDownloadState = .verifying(
                    packageURL: downloaded.packageURL,
                    package: downloaded.package
                )
                let assessed = try AppUpdateCachedFileIdentity.capture(at: downloaded.packageURL)
                let trust = try await self.appUpdateInstallerValidator.validate(packageAt: downloaded.packageURL)
                let verified = try VerifiedAppUpdatePackage(
                    releaseVersion: release.version.description,
                    releaseBuild: downloaded.package.build ?? "",
                    package: downloaded.package,
                    fileURL: downloaded.packageURL,
                    trust: trust
                )
                guard self.appUpdateDownloadID == downloadID else { return }
                guard verified.fileIdentity == assessed else { throw AppUpdateCachedPackageError.missingOrChanged }
                self.verifiedAppUpdatePackage = verified
                self.persistVerifiedAppUpdatePackage()
                self.appUpdateDownloadState = .readyToInstall(
                    packageURL: downloaded.packageURL,
                    package: downloaded.package
                )
                self.appUpdateDownloadTask = nil
            } catch {
                guard self.appUpdateDownloadID == downloadID else { return }
                if let packageURL = self.appUpdateDownloadState.packageURL {
                    try? AppUpdateCacheDirectory(packageURL.deletingLastPathComponent()).remove(packageURL)
                }
                self.verifiedAppUpdatePackage = nil
                self.persistVerifiedAppUpdatePackage()
                if error is CancellationError {
                    self.appUpdateDownloadState = .idle
                } else {
                    self.appUpdateDownloadState = .failed(
                        message: localizedAppUpdateError(error),
                        package: package
                    )
                }
                self.appUpdateDownloadTask = nil
            }
        }
    }

    private func blockInstallerIfBusy(_ candidate: (url: URL, package: AppUpdatePackage)) -> Bool {
        guard hasActiveDestructiveOrWriteOperation else { return false }
        let message = CNL10n.format("请先完成或停止以下操作，再打开安装器：%@", activeOperationDescription)
        appUpdateDownloadState = .failed(message: message, package: candidate.package, packageURL: candidate.url)
        return true
    }

    func openDownloadedUpdateInstaller() {
        guard !demoMode, !appUpdateInstallerOpenIsInFlight,
              !appUpdateDownloadState.isBusy else { return }
        let candidate: (url: URL, package: AppUpdatePackage)?
        switch appUpdateDownloadState {
        case .readyToInstall(let url, let package),
             .installerOpened(let url, let package):
            candidate = (url, package)
        case .failed(_, let package, let url?):
            candidate = (url, package)
        default:
            candidate = nil
        }
        guard let candidate,
              let verified = verifiedAppUpdatePackage,
              verified.fileURL == candidate.url,
              verified.package.isSameAsset(as: candidate.package) else { return }

        appUpdateNotice = nil
        guard !blockInstallerIfBusy(candidate) else { return }
        appUpdateInstallerOpenIsInFlight = true
        appUpdateDownloadState = .verifying(packageURL: candidate.url, package: candidate.package)
        let openID = UUID()
        appUpdateDownloadID = openID
        appUpdateDownloadTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.detached(priority: .utility) {
                    try verified.revalidate()
                }.value
                _ = try await self.appUpdateInstallerValidator.validate(packageAt: candidate.url)
                try await Task.detached(priority: .utility) {
                    try verified.revalidate()
                }.value
                try Task.checkCancellation()
                await self.flushPersistentStateForUpgrade()
                try Task.checkCancellation()
                guard self.appUpdateDownloadID == openID else { return }
                // A write may have started during validation or the ordered flush.
                if self.blockInstallerIfBusy(candidate) {
                    self.appUpdateInstallerOpenIsInFlight = false
                    self.appUpdateDownloadTask = nil
                    return
                }
                guard self.isExpectedUpdateCacheURL(candidate.url) else {
                    throw AppUpdateCachedPackageError.missingOrChanged
                }
                let relaunchIntent = AppUpdateRelaunchIntent(
                    targetVersion: verified.releaseVersion,
                    targetBuild: verified.releaseBuild,
                    launchMode: self.resolvedUpdateRelaunchMode
                )
                let cache = try AppUpdateCacheDirectory(candidate.url.deletingLastPathComponent())
                try cache.writeRelaunchIntent(relaunchIntent)
                var opened = false
                defer { if !opened { try? cache.removeRelaunchIntent() } }
                guard (try? cache.identity(candidate.url)) == verified.fileIdentity else {
                    throw AppUpdateCachedPackageError.missingOrChanged
                }
                // Launch Services accepts a URL, not the verified descriptor. Keep
                // the final identity check adjacent; resolution after handoff is outside our control.
                guard NSWorkspace.shared.open(candidate.url) else {
                    self.appUpdateDownloadState = .failed(
                        message: AppUpdateClientError.installerOpenFailed.localizedDescription,
                        package: candidate.package,
                        packageURL: candidate.url
                    )
                    self.appUpdateInstallerOpenIsInFlight = false
                    self.appUpdateDownloadTask = nil
                    return
                }
                opened = true
                self.appUpdateDownloadState = .installerOpened(
                    packageURL: candidate.url,
                    package: candidate.package
                )
                self.onRequestUpdateHandoffTermination?()
            } catch {
                guard self.appUpdateDownloadID == openID else { return }
                let integrityFailure = error is AppUpdateCachedPackageError
                    || error is AppUpdatePackageVerificationError
                if integrityFailure {
                    self.invalidateAppUpdateDownload(removeFile: true)
                }
                self.appUpdateDownloadState = .failed(
                    message: localizedAppUpdateError(error),
                    package: candidate.package,
                    packageURL: integrityFailure ? nil : candidate.url
                )
            }
            self.appUpdateInstallerOpenIsInFlight = false
            self.appUpdateDownloadTask = nil
        }
    }

    func openLatestCleanNestRelease() {
        let url = appUpdateState.release?.pageURL ?? GitHubAppUpdateClient.releasesPageURL
        guard NSWorkspace.shared.open(url) else {
            appUpdateState = .failed(
                currentVersion: AppMetadata.shortVersion ?? CNL10n.string("未知"),
                message: CNL10n.string("未能在浏览器中打开 CleanNest 发布页。")
            )
            return
        }
    }

    func openOfficialDownloadPage() {
        guard NSWorkspace.shared.open(GitHubAppUpdateClient.officialWebsiteDownloadURL) else {
            appUpdateState = .failed(
                currentVersion: AppMetadata.shortVersion ?? CNL10n.string("未知"),
                message: CNL10n.string("未能在浏览器中打开 CleanNest 官网下载页。")
            )
            return
        }
    }

    func scheduleAutomaticAppUpdateCheck() {
        guard automaticallyChecksForUpdates, !demoMode, !hasShutdownForTermination else { return }
        ensurePeriodicAppUpdateCheckLoop()
        guard automaticAppUpdateCheckTask == nil, !appUpdateState.isChecking,
              AppUpdateAutomaticCheckPolicy.shouldCheck(
                isEnabled: automaticallyChecksForUpdates,
                lastAttemptAt: lastAppUpdateCheckAt,
                lastSuccessfulAt: lastSuccessfulAppUpdateCheckAt,
                nextAllowedAttemptAt: nextAppUpdateAttemptAt,
                lastCheckedLocalVersion: lastCheckedLocalAppVersion,
                currentLocalVersion: AppMetadata.shortVersion
              ) else { return }

        let startupDelay = hasScheduledInitialAppUpdateCheck ? 0 : Int(AppUpdateAutomaticCheckPolicy.startupDelaySeconds)
        hasScheduledInitialAppUpdateCheck = true
        automaticAppUpdateCheckTask = Task { [weak self] in
            guard let self else { return }
            if startupDelay > 0 {
                do {
                    try await Task.sleep(for: .seconds(startupDelay))
                } catch {
                    self.automaticAppUpdateCheckTask = nil
                    return
                }
            }
            guard !Task.isCancelled, !self.hasShutdownForTermination else {
                self.automaticAppUpdateCheckTask = nil
                return
            }
            self.automaticAppUpdateCheckTask = nil
            await self.checkForUpdates(automatic: true)
        }
    }

    private func ensurePeriodicAppUpdateCheckLoop() {
        guard periodicAppUpdateCheckTask == nil, automaticallyChecksForUpdates, !demoMode else { return }
        let cadenceSeconds = Int(AppUpdateAutomaticCheckPolicy.interval)
        periodicAppUpdateCheckTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(cadenceSeconds))
                } catch {
                    break
                }
                guard let self, !Task.isCancelled, !self.hasShutdownForTermination else { break }
                if self.automaticallyChecksForUpdates {
                    self.scheduleAutomaticAppUpdateCheck()
                } else {
                    break
                }
            }
            await MainActor.run { [weak self] in
                self?.periodicAppUpdateCheckTask = nil
            }
        }
    }

    func markAppUpdateCheckSucceeded(at date: Date, localVersion: String? = AppMetadata.shortVersion) {
        lastSuccessfulAppUpdateCheckAt = date
        nextAppUpdateAttemptAt = nil
        settings.set(date, forKey: "lastSuccessfulAppUpdateCheckAt")
        settings.removeObject(forKey: "nextAppUpdateAttemptAt")
        if let localVersion, !localVersion.isEmpty {
            lastCheckedLocalAppVersion = localVersion
            settings.set(localVersion, forKey: "lastCheckedLocalAppVersion")
        }
    }

    func reconcileVerifiedPackage(with release: GitHubReleaseInfo) {
        guard let verified = verifiedAppUpdatePackage else { return }
        guard verified.matches(release: release) else {
            invalidateAppUpdateDownload(removeFile: true)
            return
        }
        // Preserve an installer-open failure and its retry action. Otherwise a
        // matching cached package can be shown immediately without downloading.
        if appUpdateDownloadState.packageURL == nil {
            appUpdateDownloadState = .readyToInstall(
                packageURL: verified.fileURL,
                package: verified.package
            )
        }
    }

    private func alreadyInstalled(_ package: VerifiedAppUpdatePackage) -> Bool {
        guard let version = AppMetadata.shortVersion else { return false }
        return AppUpdatePolicy.isInstalledVersionAtLeast(
            localVersion: version, localBuild: AppMetadata.build,
            targetVersion: package.releaseVersion, targetBuild: package.releaseBuild
        )
    }

    private func cleanInstalledUpdateArtifacts() {
        guard !demoMode else { return }
        let version = AppMetadata.shortVersion
        let build = AppMetadata.build
        Task.detached(priority: .utility) {
            guard let cache = AppUpdateCacheDirectory.existing() else { return }
            _ = try? cache.cleanupStaleArtifacts(localVersion: version, localBuild: build)
        }
    }

    func clearStaleUpdatePackagesAfterUpToDate() {
        cleanInstalledUpdateArtifacts()
        guard let verifiedAppUpdatePackage, alreadyInstalled(verifiedAppUpdatePackage) else { return }
        self.verifiedAppUpdatePackage = nil
        persistVerifiedAppUpdatePackage()
        if !appUpdateDownloadState.isBusy { appUpdateDownloadState = .idle }
    }

    func restoreVerifiedAppUpdatePackage() async {
        cleanInstalledUpdateArtifacts()
        guard let data = settings.data(forKey: "verifiedAppUpdatePackage") else { return }
        guard let cached = try? JSONDecoder().decode(VerifiedAppUpdatePackage.self, from: data),
              !alreadyInstalled(cached) else {
            settings.removeObject(forKey: "verifiedAppUpdatePackage")
            return
        }
        let request = appUpdateDownloadID
        guard isExpectedUpdateCacheURL(cached.fileURL) else {
            verifiedAppUpdatePackage = nil
            persistVerifiedAppUpdatePackage()
            return
        }
        do {
            try await Task.detached(priority: .utility) {
                try cached.revalidate()
            }.value
            guard request == appUpdateDownloadID, !hasShutdownForTermination else { return }
            verifiedAppUpdatePackage = cached
            if let release = appUpdateState.release, cached.matches(release: release) {
                appUpdateDownloadState = .readyToInstall(
                    packageURL: cached.fileURL,
                    package: cached.package
                )
            }
        } catch {
            guard request == appUpdateDownloadID, !hasShutdownForTermination else { return }
            if isExpectedUpdateCacheURL(cached.fileURL) {
                try? AppUpdateCacheDirectory(cached.fileURL.deletingLastPathComponent()).remove(cached.fileURL)
            }
            verifiedAppUpdatePackage = nil
            persistVerifiedAppUpdatePackage()
        }
    }

    func persistVerifiedAppUpdatePackage() {
        guard let verifiedAppUpdatePackage else {
            settings.removeObject(forKey: "verifiedAppUpdatePackage")
            return
        }
        if let data = try? JSONEncoder().encode(verifiedAppUpdatePackage) {
            settings.set(data, forKey: "verifiedAppUpdatePackage")
        }
    }

    func isExpectedUpdateCacheURL(_ url: URL) -> Bool {
        guard let cacheRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return false
        }
        let expected = cacheRoot
            .appendingPathComponent("CleanNest/Updates", isDirectory: true)
            .standardizedFileURL
        return url.isFileURL && url.standardizedFileURL.deletingLastPathComponent() == expected
            && AppUpdateCacheLocation.hasExpectedDirectories(expected)
    }

    func invalidateAppUpdateDownload(removeFile: Bool) {
        appUpdateDownloadID = UUID()
        appUpdateDownloadTask?.cancel()
        appUpdateDownloadTask = nil
        appUpdateInstallerOpenIsInFlight = false
        if removeFile {
            let packageURL = verifiedAppUpdatePackage?.fileURL ?? appUpdateDownloadState.packageURL
            if let packageURL, isExpectedUpdateCacheURL(packageURL) {
                try? AppUpdateCacheDirectory(packageURL.deletingLastPathComponent()).remove(packageURL)
            }
            verifiedAppUpdatePackage = nil
            persistVerifiedAppUpdatePackage()
        }
        appUpdateDownloadState = .idle
    }

    func openTrash() {
        NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
    }

    func showMainWindow(selection: SidebarItem) {
        acceptsImplicitMainWindowPresentation = true
        setMainWindowVisible(true)
        self.selection = selection
        NSApp.setActivationPolicy(.regular)
        if let existing = NSApp.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) }) {
            if existing.isMiniaturized {
                existing.deminiaturize(nil)
            }
            fitMainWindowToVisibility()
            existing.makeKeyAndOrderFront(nil)
        } else {
            openMainWindowHandler?()
            DispatchQueue.main.async {
                NSApp.windows
                    .first(where: { $0.canBecomeMain && !($0 is NSPanel) })?
                    .makeKeyAndOrderFront(nil)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func showTechnicalDetail() {
        showingTechnicalDetail = true
    }

    func showLocalAIDiagnostic() {
        lastTechnicalDetail = localAIDiagnostic
        showingTechnicalDetail = true
    }

    func clearLocalAIConfigurationError() {
        if localAIConfigurationError != nil {
            localAIConfigurationError = nil
        }
    }

    func setDeveloperMode(_ enabled: Bool) {
        developerMode = enabled
        if !demoMode { settings.set(enabled, forKey: "developerMode") }
    }

    func resetPreferencesToSafeDefaults() async {
        guard !demoMode else {
            lastTechnicalDetail = "演示模式不会改写本机偏好设置。"
            return
        }
        let keys = [
            "developerMode",
            "localAIEnabled",
            "localAIEndpoint",
            "localAIServiceModelID",
            "localAIModelPath",
            "localAIExecutablePath",
            "recentLocalAIModelPaths",
            "localModelMenuBarEnabled",
            "metricsRetentionDays",
            "menuBarMonitorConfiguration",
            "automaticallyChecksForUpdates",
            "lastAppUpdateCheckAt",
            "lastSuccessfulAppUpdateCheckAt",
            "nextAppUpdateAttemptAt",
            "lastAutomaticUpdatePromptTag",
            "skippedAppUpdateVersionTag",
            "appUpdateRemindLaterUntil",
            "appUpdateRemindLaterVersionTag",
            "lastCheckedLocalAppVersion",
            "desktopWidgetsEnabled",
            "desktopWidgetShowMemoryCard",
            "desktopWidgetShowStorageCard",
            "desktopWidgetShowGuardCard",
            "desktopWidgetAutoDimWhenCovered",
            "desktopWidgetLockPosition",
            "appearancePreference",
            "preferredVisualSkin",
            "auroraMotionTier",
            "kunpengRoamMode",
            "threeTierSkinMigratedV022",
            "proAutopilotEnabled",
            "proAutopilotMode",
            "proAutopilotDiskThresholdPercent",
            "proAutopilotRetentionDays",
            "proAutopilotOrphanReapEnabled",
            "proAutopilotOrphanExitConfirmed",
            "proAutopilotThermalPreset",
            "proAutopilotADEDriftTolerance"
        ]
        for key in keys { settings.removeObject(forKey: key) }
        for kind in DesktopWidgetCardKind.allCases {
            settings.removeObject(forKey: kind.defaultsOriginKey)
        }

        appearancePreference = .light
        preferredVisualSkin = proLicenseOverview.isProUnlocked ? .cosmic : .aurora
        auroraMotionTier = .cosmicSovereign
        kunpengRoamMode = .always
        isCosmicPreviewActive = false
        desktopWidgetsEnabled = false
        proAutopilotBackgroundTask?.cancel()
        proAutopilotBackgroundTask = nil
        proAutopilotEnabled = false
        proAutopilotMode = .dryRunAlert
        proAutopilotDiskThresholdPercent = 15
        proAutopilotRetentionDays = 14
        proAutopilotOrphanReapEnabled = false
        proAutopilotOrphanExitConfirmed = false
        proAutopilotThermalPreset = .strong
        proAutopilotADEDriftTolerance = 5
        proAutopilotDraftController = AutomationPolicyDraftController(
            effective: AutomationPolicySnapshot(),
            isProUnlocked: proLicenseOverview.isProUnlocked,
            licenseTier: proLicenseOverview.tier
        )
        syncProAutopilotBackgroundLoop()
        desktopWidgetShowMemoryCard = true
        desktopWidgetShowStorageCard = true
        desktopWidgetShowGuardCard = true
        desktopWidgetAutoDimWhenCovered = true
        desktopWidgetLockPosition = false

        developerMode = true
        includeApplicationCaches = false
        includeMediaAndDuplicates = true
        cleanupScanInsights = .empty
        cleanupScanIncludedMediaAndDuplicates = false
        metricsRetentionDays = 30
        menuBarConfiguration = .defaults
        persistMenuBarConfiguration()
        startNativeMonitoring()
        if loginItemService.status == .enabled || loginItemService.status == .requiresApproval {
            try? await loginItemService.unregister()
        }
        refreshLaunchAtLoginStatus()
        localAIRuntime.stopOwnedProcess()
        localAIProcessOwned = false
        localAIEnabled = false
        localAIEndpoint = "http://127.0.0.1:8080/v1"
        localAIServiceModelID = ""
        localAIModelPath = ""
        localAIExecutablePath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".mlx-env/bin/mlx_lm.server")
            .path
        localAIAvailableServiceModelIDs = []
        localAIDefaultServiceModelID = nil
        localAIServiceState = .disabled
        localAIProbeLatencyMilliseconds = nil
        localAIBenchmarkResult = nil
        localAIBenchmarkPhase = .idle
        localAIConfigurationError = nil
        localModelMenuBarEnabled = true
        stoppingExternalLocalModelRuntimeID = nil
        externalLocalModelStopMessage = nil
        externalLocalModelStopMessageIsWarning = false
        externalLocalModelForceCandidateID = nil
        settings.set(true, forKey: "localModelMenuBarEnabled")
        appUpdateCheckID = UUID()
        appUpdateState = .idle
        lastAppUpdateCheckAt = nil
        lastSuccessfulAppUpdateCheckAt = nil
        nextAppUpdateAttemptAt = nil
        skippedAppUpdateVersionTag = nil
        appUpdateRemindLaterUntil = nil
        appUpdateRemindLaterVersionTag = nil
        lastCheckedLocalAppVersion = nil
        pendingDeferredUpdatePromptRelease = nil
        lastDeliveredUpdateNotificationID = nil
        invalidateAppUpdateDownload(removeFile: true)
        setAutomaticallyChecksForUpdates(true)
        invalidateCleanupAI()
        _ = invalidateDiskAI()
        cleanupHasScanned = false
        lastTechnicalDetail = "设置已恢复为安全默认值。本机活动、扫描结果、学习规则、历史指标和 macOS 授权均未清除。"
    }

    func dismissPhase() {
        if !phase.isBusy { phase = .idle }
    }

    var bundledCLIExecutablePath: String {
        if demoMode {
            return "/Applications/CleanNest.app/Contents/Helpers/cleannest"
        }
        return Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/cleannest", isDirectory: false)
            .path
    }

    var bundledMCPExecutablePath: String {
        if demoMode {
            return "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP"
        }
        return Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/CleanNestMCP", isDirectory: false)
            .path
    }

    func refreshCLIMCPIntegrationStatus() {
        if demoMode {
            cliSymlinkState = .linkedToCurrentApp(
                symlinkPath: Self.demoHome.appendingPathComponent(".local/bin/cleannest", isDirectory: false).path,
                targetPath: "/Applications/CleanNest.app/Contents/Helpers/cleannest",
                inPATH: true
            )
            mcpClientStatuses = ManagedMCPClientKind.allCases.map { client in
                let isRegistered = client == .claudeDesktop || client == .claudeCode
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: isRegistered
                        ? .registeredCurrent(
                            commandPath: "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP",
                            siblingServerCount: 2
                        )
                        : .notRegistered(configExists: true, clientDetected: true, siblingServerCount: 1)
                )
            }
            return
        }
        let inspector = CLIMCPIntegrationInspector()
        cliSymlinkState = inspector.inspectCLISymlink(bundledCLIPath: bundledCLIExecutablePath)
        mcpClientStatuses = inspector.inspectAllMCPClients(bundledMCPPath: bundledMCPExecutablePath)
        refreshAgentAutopilotState()
    }

    func installCLISymlink() {
        guard !demoMode else {
            cliMCPIntegrationIsWarning = false
            cliMCPIntegrationMessage = CNL10n.string("演示模式不会修改本机 ~/.local/bin 目录。")
            return
        }
        do {
            let outcome = try CLIMCPIntegrationMutator().installCLISymlink(bundledCLIPath: bundledCLIExecutablePath)
            cliMCPIntegrationIsWarning = false
            cliMCPIntegrationMessage = CNL10n.string(outcome.summary)
            refreshCLIMCPIntegrationStatus()
        } catch {
            cliMCPIntegrationIsWarning = true
            cliMCPIntegrationMessage = error.localizedDescription
            refreshCLIMCPIntegrationStatus()
        }
    }

    func removeCLISymlink() {
        guard !demoMode else {
            cliMCPIntegrationIsWarning = false
            cliMCPIntegrationMessage = CNL10n.string("演示模式不会修改本机 ~/.local/bin 目录。")
            return
        }
        do {
            let outcome = try CLIMCPIntegrationMutator().removeCLISymlink(bundledCLIPath: bundledCLIExecutablePath)
            cliMCPIntegrationIsWarning = false
            cliMCPIntegrationMessage = CNL10n.string(outcome.summary)
            refreshCLIMCPIntegrationStatus()
        } catch {
            cliMCPIntegrationIsWarning = true
            cliMCPIntegrationMessage = error.localizedDescription
            refreshCLIMCPIntegrationStatus()
        }
    }

    func requestMCPConfigPreview(client: ManagedMCPClientKind, action: MCPConfigChangeAction) {
        if demoMode {
            let demoPath = "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP"
            let samplePreview = """
            // Target: \(client.relativeConfigDisplayPath) (demo preview)
            // Existing sibling servers preserved: 1 (redacted)
            + "cleannest": {
            +   "command": "\(demoPath)"
            + }
            """
            pendingMCPConfigPreview = MCPConfigChangePreview(
                client: client,
                action: action,
                configURL: Self.demoHome.appendingPathComponent("mcp-demo.json", isDirectory: false),
                configDisplayPath: client.relativeConfigDisplayPath,
                targetExecutablePath: demoPath,
                existingFilePresent: true,
                expectedModificationDate: nil,
                expectedFileSize: nil,
                siblingServerNames: ["github"],
                redactedPreviewText: samplePreview
            )
            return
        }
        do {
            pendingMCPConfigPreview = try CLIMCPIntegrationInspector().buildMCPChangePreview(
                client: client,
                action: action,
                bundledMCPPath: bundledMCPExecutablePath
            )
            cliMCPIntegrationMessage = nil
            cliMCPIntegrationIsWarning = false
        } catch {
            cliMCPIntegrationIsWarning = true
            cliMCPIntegrationMessage = error.localizedDescription
        }
    }

    func confirmPendingMCPConfigPreview() {
        guard let preview = pendingMCPConfigPreview else { return }
        pendingMCPConfigPreview = nil
        guard !demoMode else {
            cliMCPIntegrationIsWarning = false
            cliMCPIntegrationMessage = CNL10n.string("演示模式：已完成预览演练，未修改真实客户端配置。")
            return
        }
        do {
            let outcome = try CLIMCPIntegrationMutator().applyMCPChange(preview)
            cliMCPIntegrationIsWarning = false
            cliMCPIntegrationMessage = outcome.summary
            refreshCLIMCPIntegrationStatus()
        } catch {
            cliMCPIntegrationIsWarning = true
            cliMCPIntegrationMessage = error.localizedDescription
            refreshCLIMCPIntegrationStatus()
        }
    }
}
