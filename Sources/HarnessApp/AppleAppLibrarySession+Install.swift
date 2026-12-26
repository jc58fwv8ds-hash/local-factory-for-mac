import HarnessCore

/// Installing a selected app's chosen platforms to their chosen devices, and the record-driven 入れ直す shortcut.
extension AppleAppLibrarySession {
    /// One press (2026-11-04, the user: installing needs one button): every device this app runs on that is here now.
    /// A device that is not here is left out and named afterwards; nothing else is asked.
    func installOnEveryDevice(_ appID: String) {
        guard !isBusy else { return }
        selectApp(appID)
        guard let app = selectedApp else { return }
        // An unavailable Watch is not ready: the iPhone side still installs, and the Watch side is reported
        // as not arrived instead of being silently dropped or futilely retried (2026-12-16).
        let ready = app.supportedPlatforms.filter {
            devices(for: $0).contains { $0.reachability != .unavailable }
        }
        selectedPlatforms = Set(AppleAppInstallSelectionPolicy.installationOrder(requested: Set(ready), app: app))
        for platform in selectedPlatforms
        where selectedDevice(for: platform) == nil || selectedDevice(for: platform)?.reachability == .unavailable {
            selectedDeviceIDs[platform] = devices(for: platform).first { $0.reachability != .unavailable }?.id
        }
        guard canInstall else {
            errorMessage = ready.isEmpty
                ? (WatchInstallReachability.problem(
                    hasWatchCompanion: app.configuration(for: .appleWatch) != nil, devices: devices)
                    ?? "端末が見つかりません。ケーブルか同じ Wi-Fi でつないでください。")
                : installBlockReason ?? "インストールを開始できませんでした。"
            return
        }
        installSelected()
    }

    func installSelected() {
        guard canInstall, let app = selectedApp else { return }
        phase = .installing
        reports = []
        watchProblem = nil
        errorMessage = nil
        statusMessage = nil
        task = Task { [weak self] in
            guard let self else { return }
            do {
                for platform in installationOrder {
                    guard let device = selectedDevice(for: platform) else {
                        throw AppleAppLibraryError.incompatibleDevice
                    }
                    activePlatform = platform
                    do {
                        let report = try await provider.install(app, on: device) { [weak self] stage in
                            await self?.setStage(stage, platform: platform)
                        }
                        reports.append(report)
                        if report.profile != nil {
                            installRecordStore.record(DeviceInstallRecord(
                                appKey: app.source.rootPath, appName: report.appName, deviceIdentifier: report.deviceIdentifier,
                                deviceName: report.deviceName, profile: report.profile))
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // The iPhone side is in; a Watch failure is a split result, not a plain failure
                        // and never a plain success (2026-12-16).
                        guard platform == .appleWatch,
                              reports.contains(where: { $0.platform == .iPhone }) else { throw error }
                        watchProblem = error.localizedDescription
                    }
                }
                if watchProblem == nil {
                    watchProblem = reports.compactMap(\.watchProblem).first
                        ?? WatchInstallReachability.problem(
                            hasWatchCompanion: app.configuration(for: .appleWatch) != nil
                                && !reports.contains { $0.platform == .appleWatch },
                            devices: devices)
                }
                statusMessage = completionMessage(app: app)
                errorMessage = reports.compactMap(\.launchProblem).first ?? watchProblem
            } catch is CancellationError {
                errorMessage = "インストールを停止しました。"
            } catch {
                errorMessage = error.localizedDescription
            }
            phase = .idle
            activePlatform = nil
            installStage = nil
            task = nil
        }
    }

    /// 入れ直す (2026-10-12, the user's request): the app of the record installed again on the same device, one press.
    /// Returns why it cannot start (the app or the device is not here), or nil once the install has begun.
    @discardableResult
    func reinstall(_ record: DeviceInstallRecord) -> String? {
        guard !isBusy else { return "ほかのインストールが終わってから押してください。" }
        guard let app = apps.first(where: { $0.source.rootPath == record.appKey }) else {
            return "「\(record.appName)」のプロジェクトが見つかりません。作成アプリの一覧を更新してください。"
        }
        guard let device = devices.first(where: { $0.deviceIdentifier == record.deviceIdentifier }) else {
            return "\(record.deviceName) が見つかりません。ケーブルか同じ Wi-Fi でつないでから、もう一度押してください。"
        }
        selectApp(app.id)
        phase = .installing
        reports = []
        watchProblem = nil
        errorMessage = nil
        statusMessage = nil
        task = Task { [weak self] in
            guard let self else { return }
            do {
                activePlatform = device.platform
                let report = try await provider.install(app, on: device) { [weak self] stage in
                    await self?.setStage(stage, platform: device.platform)
                }
                reports.append(report)
                let renewed = DeviceInstallRecord(appKey: record.appKey, appName: report.appName, deviceIdentifier: report.deviceIdentifier,
                                                  deviceName: report.deviceName, profile: report.profile)
                if report.profile != nil { installRecordStore.record(renewed) }
                watchProblem = report.watchProblem
                statusMessage = WatchInstallReachability.splitMessage(
                    phoneDone: "\(app.displayName)を\(device.name)に入れ直しました"
                        + (renewed.expiryNote().map { "(\($0))" } ?? ""),
                    watchProblem: report.watchProblem)
                errorMessage = report.launchProblem ?? report.watchProblem
            } catch is CancellationError {
                errorMessage = "インストールを停止しました。"
            } catch {
                errorMessage = error.localizedDescription
            }
            phase = .idle
            activePlatform = nil
            installStage = nil
            task = nil
        }
        return nil
    }

    func stop() {
        task?.cancel()
    }

    func present(error: Error) {
        errorMessage = error.localizedDescription
        statusMessage = nil
    }

    private func setStage(_ stage: AppleAppInstallStage, platform: AppleAppPlatform) {
        activePlatform = platform
        installStage = stage
    }

    private func completionMessage(app: InstallableAppleApp) -> String {
        let targets = reports.map { $0.platform.displayName }.joined(separator: "と")
        // Installed but not opened (an untrusted developer on the iPhone): do not claim it was launched.
        let opened = reports.allSatisfy { $0.launchProblem == nil }
        let done = "\(app.displayName)を\(targets)" + (opened ? "で起動しました" : "に入れました")
        // iPhone in, Watch not arrived: say exactly that (2026-12-16).
        return WatchInstallReachability.splitMessage(phoneDone: done, watchProblem: watchProblem)
    }
}
