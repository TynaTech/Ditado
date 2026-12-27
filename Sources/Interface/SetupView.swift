import SwiftUI

/// The content of the window that gets the app ready: the voice model, then the permissions.
struct SetupView: View {
    let model: AppModel

    private var strings: Strings { model.strings }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            modelRow
            ForEach(Permission.allCases) { permission in
                row(permission)
            }
            Divider()
            if model.hasModel && model.missingPermissions.isEmpty {
                Text(strings.allSet)
                    .font(.headline)
            }
            Text(strings.functionKeyNote)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 420)
    }

    private var modelRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(strings.voiceModel)
                    .font(.headline)
                switch model.engine {
                case .downloading(let progress):
                    ProgressView(value: progress.fraction)
                    detail(strings.downloading(progress))
                case .downloadFailed(let failure):
                    detail(strings.downloadFailed(failure))
                case .failed:
                    detail(strings.engineFailed)
                case .loading, .ready:
                    detail(strings.staysOnThisMac)
                }
            }
            Spacer(minLength: 0)
            switch model.engine {
            case .downloading: EmptyView()
            case .downloadFailed, .failed: Button(strings.tryAgain) { model.actions.prepareModel() }
            case .loading, .ready: check(strings.voiceModelReady)
            }
        }
        .frame(minHeight: 36)
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ permission: Permission) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(strings.name(of: permission))
                    .font(.headline)
                Text(strings.reason(for: permission))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.missingPermissions.contains(permission) {
                Button(strings.allow) { model.actions.grant(permission) }
                    .accessibilityLabel(strings.allow(permission))
            } else {
                check(strings.allowed(permission))
            }
        }
        .frame(minHeight: 36)
    }

    private func check(_ label: String) -> some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.title2)
            .foregroundStyle(.green)
            .accessibilityLabel(label)
    }
}
