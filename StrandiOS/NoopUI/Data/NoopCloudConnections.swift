#if os(iOS) && AURA_CLOUD_CONNECT
import SwiftUI

struct NoopCloudCard: View {
    @Environment(AppModel.self) private var model
    @Environment(Repository.self) private var repo
    @State private var busy: CloudService?
    @State private var connected: Set<CloudService> = []
    @State private var notice: (title: String, message: String)?
    @State private var tick = 0

    private var services: [CloudService] { CloudService.allCases.filter { CloudCredentials.of($0) != nil } }

    var body: some View {
        if !services.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Stay connected")
                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.8)
                    .foregroundStyle(NoopHTMLColor.faint)
                VStack(spacing: 0) {
                    ForEach(Array(services.enumerated()), id: \.element) { index, service in
                        row(service)
                        if index < services.count - 1 {
                            Divider().overlay(NoopHTMLColor.border).padding(.leading, 66)
                        }
                    }
                }
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                Text("Aura reads new history from these on its own. Nothing goes the other way.")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
            }
            .onAppear { connected = Set(services.filter { CloudConnector.shared.isConnected($0) }) }
            .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("OK", role: .cancel) { notice = nil }
            } message: { Text(notice?.message ?? "") }
            .sensoryFeedback(.success, trigger: tick)
        }
    }

    private func style(_ service: CloudService) -> AuraSourceStyle { service == .strava ? .strava : .withings }

    private func row(_ service: CloudService) -> some View {
        let isConnected = connected.contains(service)
        return HStack(spacing: 14) {
            AuraSourceTile(style: style(service))
                .saturation(isConnected ? 1 : 0.4)
            VStack(alignment: .leading, spacing: 2) {
                Text(service.name)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                Text(status(service, connected: isConnected))
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 0)
            if busy == service {
                ProgressView().controlSize(.small)
            } else {
                NoopActionButton(title: isConnected ? String(localized: "Sync") : String(localized: "Connect"),
                                 variant: isConnected ? .secondary : .primary, size: .small, fullWidth: false) {
                    Task { await (isConnected ? sync(service) : connect(service)) }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .contextMenu {
            if isConnected {
                Button("Disconnect \(service.name)", role: .destructive) {
                    CloudConnector.shared.disconnect(service)
                    connected.remove(service)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func status(_ service: CloudService, connected: Bool) -> String {
        guard connected else { return String(localized: "Not connected") }
        guard let last = CloudSync.lastSync(service) else { return String(localized: "Connected, not read yet") }
        return String(localized: "Read \(last.formatted(.relative(presentation: .named)))")
    }

    private func connect(_ service: CloudService) async {
        busy = service
        defer { busy = nil }
        do {
            try await CloudConnector.shared.connect(service)
            connected.insert(service)
            await sync(service)
        } catch CloudError.cancelled {
        } catch {
            notice = (String(localized: "\(service.name) did not connect"), error.localizedDescription)
        }
    }

    private func sync(_ service: CloudService) async {
        busy = service
        defer { busy = nil }
        do {
            _ = try await CloudSync.sync(service, model: model)
            await NoopImportsModel.shared.load(repo: repo)
            tick += 1
        } catch {
            notice = (String(localized: "\(service.name) could not be read"), error.localizedDescription)
        }
    }
}
#endif
