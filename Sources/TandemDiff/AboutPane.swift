import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class CopyFeedback {
    private(set) var isCopied = false
    @ObservationIgnored private var resetTask: Task<Void, Never>?

    func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        isCopied = true
        resetTask?.cancel()
        resetTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1_500))
            guard !Task.isCancelled else { return }
            self?.isCopied = false
        }
    }

    func reset() {
        resetTask?.cancel()
        resetTask = nil
        isCopied = false
    }
}

struct TandemDiffBrandMark: View {
    var size: CGFloat = 76

    var body: some View {
        let cornerRadius = size * (17.0 / 76.0)
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.975, green: 0.962, blue: 0.942),
                            Color(red: 0.922, green: 0.900, blue: 0.870),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.08), lineWidth: max(0.75, size * 0.014))
                )

            Canvas { context, canvasSize in
                let w = canvasSize.width
                let h = canvasSize.height
                let strokeWidth = w * 0.092
                let topY = h * 0.165
                let bottomY = h * 0.835
                let leftX = w * 0.415
                let rightBaseX = w * 0.562
                let bendX = w * 0.642

                let teal = Color(red: 0.024, green: 0.341, blue: 0.337)
                let orange = Color(red: 1.0, green: 0.533, blue: 0.0)

                var leftTrack = Path()
                leftTrack.move(to: CGPoint(x: leftX, y: topY))
                leftTrack.addLine(to: CGPoint(x: leftX, y: bottomY))
                context.stroke(
                    leftTrack,
                    with: .color(teal),
                    style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)
                )

                var rightTrack = Path()
                rightTrack.move(to: CGPoint(x: rightBaseX, y: topY))
                rightTrack.addLine(to: CGPoint(x: rightBaseX, y: h * 0.315))
                rightTrack.addQuadCurve(
                    to: CGPoint(x: rightBaseX + (bendX - rightBaseX) * 0.5, y: h * 0.365),
                    control: CGPoint(x: rightBaseX, y: h * 0.345)
                )
                rightTrack.addQuadCurve(
                    to: CGPoint(x: bendX, y: h * 0.425),
                    control: CGPoint(x: bendX, y: h * 0.390)
                )
                rightTrack.addLine(to: CGPoint(x: bendX, y: h * 0.545))
                rightTrack.addQuadCurve(
                    to: CGPoint(x: rightBaseX + (bendX - rightBaseX) * 0.5, y: h * 0.605),
                    control: CGPoint(x: bendX, y: h * 0.580)
                )
                rightTrack.addQuadCurve(
                    to: CGPoint(x: rightBaseX, y: h * 0.665),
                    control: CGPoint(x: rightBaseX, y: h * 0.630)
                )
                rightTrack.addLine(to: CGPoint(x: rightBaseX, y: bottomY))

                context.stroke(
                    rightTrack,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: teal, location: 0.0),
                            .init(color: teal, location: 0.27),
                            .init(color: orange, location: 0.34),
                            .init(color: orange, location: 0.66),
                            .init(color: teal, location: 0.73),
                            .init(color: teal, location: 1.0),
                        ]),
                        startPoint: CGPoint(x: rightBaseX, y: topY),
                        endPoint: CGPoint(x: rightBaseX, y: bottomY)
                    ),
                    style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)
                )
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct AboutPane: View {
    private static let upToDateGreen = TandemDiffStyle.adaptive(light: 0x158A4F, dark: 0x34B371)

    let updateChecker: UpdateChecker
    let updatePreferences: UpdatePreferences
    @State private var brewCopyFeedback = CopyFeedback()

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Form {
                identityCardSection
                updatesSection
                linksAndLicenseSection
            }
            .formStyle(.grouped)
            .frame(maxWidth: 540)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDisappear { brewCopyFeedback.reset() }
    }

    private var identityCardSection: some View {
        Section {
            VStack(spacing: 10) {
                appIconView
                VStack(spacing: 3) {
                    Text(verbatim: "TandemDiff")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.primary)
                    Text(verbatim: L(
                        "Version \(updateChecker.currentVersion) (Build \(updateChecker.currentBuild))",
                        "版本 \(updateChecker.currentVersion)（Build \(updateChecker.currentBuild)）"
                    ))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                Text(verbatim: L(
                    "Native macOS two-way comparison for local folders and text files.",
                    "原生 macOS 本地文件夹与文本文件双向比较工具。"
                ))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private var appIconView: some View {
        if Bundle.main.bundleIdentifier == AppMetadata.bundleIdentifier,
           let iconImage = NSApplication.shared.applicationIconImage
        {
            Image(nsImage: iconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                .accessibilityHidden(true)
        } else {
            TandemDiffBrandMark(size: 76)
        }
    }

    private var updatesSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    updateStatusView
                    Spacer(minLength: 8)
                    Button { Task { await updateChecker.checkNow() } } label: {
                        Text(verbatim: L("Check for Updates…", "检查更新…"))
                    }
                    .controlSize(.small)
                    .disabled(updateChecker.state == .checking)
                }

                if case let .updateAvailable(release, _) = updateChecker.state {
                    if !release.notesSummary.isEmpty {
                        Text(verbatim: release.notesSummary)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.045)))
                    }

                    HStack(spacing: 8) {
                        Button { NSWorkspace.shared.open(release.htmlURL) } label: {
                            Text(verbatim: L("Download Release…", "前往下载…"))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button { brewCopyFeedback.copy(UpdateChecker.homebrewUpgradeCommand) } label: {
                            HStack(spacing: 4) {
                                Image(systemName: brewCopyFeedback.isCopied ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 10.5, weight: .medium))
                                Text(verbatim: brewCopyFeedback.isCopied
                                    ? L("Copied", "已拷贝")
                                    : L("Copy Homebrew Command", "拷贝 Homebrew 更新命令"))
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }

            Toggle(isOn: autoCheckBinding) {
                Text(verbatim: L("Automatically check for updates", "自动检查更新"))
            }
        } header: {
            Text(verbatim: L("Updates", "更新"))
        }
    }

    private var autoCheckBinding: Binding<Bool> {
        Binding(
            get: { updatePreferences.autoCheckForUpdates },
            set: { newValue in
                updatePreferences.autoCheckForUpdates = newValue
                if newValue {
                    updateChecker.checkAutomaticallyIfEnabled(isEnabled: true)
                }
            }
        )
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch updateChecker.state {
        case let .idle(lastCheckedAt):
            let text = lastCheckedAt.map {
                let formatted = formatTimestamp($0)
                return L("Last checked \(formatted)", "上次检查：\(formatted)")
            } ?? L("Not checked yet.", "尚未检查更新。")
            Text(verbatim: text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text(verbatim: L("Checking GitHub Releases…", "正在检查 GitHub Releases…"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        case let .upToDate(version, _):
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Self.upToDateGreen)
                Text(verbatim: L("TandemDiff \(version) is up to date.", "TandemDiff \(version) 已是最新版本。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
            }
        case let .updateAvailable(release, _):
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(TandemDiffStyle.accent)
                Text(verbatim: L("TandemDiff \(release.version) is available.", "发现新版本 TandemDiff \(release.version)。"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
            }
        case let .failed(failure):
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: .systemOrange))
                    .padding(.top, 1)
                Text(verbatim: failure.localizedDescription)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var linksAndLicenseSection: some View {
        Section {
            linkRow(
                title: L("GitHub Repository", "GitHub 仓库"),
                systemImage: "chevron.left.forwardslash.chevron.right",
                url: UpdateChecker.repositoryURL
            )
            linkRow(
                title: L("Release Notes", "发布说明"),
                systemImage: "tag",
                url: UpdateChecker.releasesPageURL
            )
            linkRow(
                title: L("Report an Issue", "反馈问题"),
                systemImage: "exclamationmark.bubble",
                url: UpdateChecker.issuesPageURL
            )

            HStack {
                Text(verbatim: L("License", "开源协议"))
                Spacer(minLength: 8)
                Text(verbatim: L("MIT License", "MIT 协议"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(verbatim: L("Links & License", "链接与许可"))
        }
    }

    private func linkRow(title: String, systemImage: String, url: URL) -> some View {
        Button { NSWorkspace.shared.open(url) } label: {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(verbatim: title)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func formatTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLocalization.shared.language.locale
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
