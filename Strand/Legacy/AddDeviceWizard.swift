import SwiftUI
import StrandDesign
import WhoopStore
import OuraProtocol

struct AddDeviceWizard: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var live: LiveState
    let onClose: () -> Void

    enum DeviceType: Identifiable, Hashable {
        case whoop5mg
        case whoop4
        case hrStrap
        case gymEquipment

        case amazfit
        case miBand
        case garmin
        case oura
        var id: Self { self }

        var isWhoop: Bool { self == .whoop4 || self == .whoop5mg }
        var whoopModel: WhoopModel? {
            switch self {
            case .whoop4:   return .whoop4
            case .whoop5mg: return .whoop5mg
            default:        return nil
            }
        }

        var isExperimental: Bool {
            switch self {
            case .amazfit, .miBand, .garmin, .oura: return true
            default:                                return false
            }
        }

        var experimentalBrand: ExperimentalBrand? {
            switch self {
            case .amazfit: return .amazfit
            case .miBand:  return .miBand
            case .garmin:  return .garmin
            case .oura:    return .oura
            default:       return nil
            }
        }
    }

    enum Step { case type, prep, pick, confirm }

    enum OuraStep { case gate, prep, pick, confirm, adopting, failed }

    @State private var step: Step = .type
    @State private var type: DeviceType?

    @State private var ouraStep: OuraStep = .gate

    @State private var ouraConfirmAdopt = false

    @State private var pickedWhoop: (uuid: String, name: String, rssi: Int)?

    @State private var pickedStrap: StandardHRSource.DiscoveredStrap?

    @State private var pickedMachine: FTMSSource.DiscoveredMachine?

    @State private var pickedHuami: HuamiHRSource.DiscoveredDevice?

    @State private var pickedOura: (ring: OuraLiveSource.DiscoveredRing, gen: OuraRingGen)?

    @State private var nameDraft = ""

    @State private var askMakeActive = false

    @State private var ouraConsented = false

    @State private var ouraAdvancedKeyMode = false

    @State private var ouraKeyDraft = ""

    @StateObject private var hrScanner: StandardHRSource

    @StateObject private var ftmsScanner: FTMSSource

    @StateObject private var huamiScanner: HuamiHRSource

    @StateObject private var ouraScanner: OuraLiveSource

    init(live: LiveState, onClose: @escaping () -> Void,
         startAt: (type: DeviceType, step: Step)? = nil) {
        self.onClose = onClose
        if let startAt {
            _type = State(initialValue: startAt.type)
            _step = State(initialValue: startAt.step)
        }

        let wizardLog: (String) -> Void = { line in
            MainActor.assumeIsolated {
                live.append(log: "[\(AppModel.logTimeFormatter.string(from: Date()))] \(line)")
            }
        }
        _hrScanner = StateObject(wrappedValue: StandardHRSource(
            live: live, deviceId: "scan-preview", persist: { _ in }, log: wizardLog))
        _ftmsScanner = StateObject(wrappedValue: FTMSSource(live: live, log: wizardLog, feedsLive: false))
        _huamiScanner = StateObject(wrappedValue: HuamiHRSource(
            live: live, deviceId: "scan-preview", log: wizardLog, feedsLive: false))

        _ouraScanner = StateObject(wrappedValue: OuraLiveSource(
            live: live, deviceId: "scan-preview", ringGen: .gen3, authKey: { nil },
            persist: { _ in }, log: wizardLog, feedsLive: false))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(StrandPalette.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                    if type == .oura {

                        ouraFlow
                    } else {
                        switch step {
                        case .type:    typeStep
                        case .prep:    prepStep
                        case .pick:    pickStep
                        case .confirm: confirmStep
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            #if os(iOS)

            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StrandPalette.surfaceBase)

        .onDisappear { stopAllScans() }

        .alert("Make this your active device?",
               isPresented: $askMakeActive) {
            Button("Not now", role: .cancel) { finishAdd(makeActive: false) }
            Button("Make active") { finishAdd(makeActive: true) }
        } message: {
            Text("Make \(confirmName) your active device now? It will provide your live data. You can change this any time.")
        }

        .alert("Take over this ring?", isPresented: $ouraConfirmAdopt) {
            Button("Cancel", role: .cancel) { }
            Button("Take over", role: .destructive) { commitOuraAdopt() }
        } message: {
            Text("NOOP will install its own key on the ring and become its owner. The Oura app will no longer control this ring. This is intended and it cannot be undone from NOOP.")
        }

        .onChange(of: model.ouraAdoptPhase) { phase in
            guard type == .oura, ouraStep == .adopting else { return }
            switch phase {
            case .streaming:        stopAllScans(); onClose()
            case .failed:           ouraStep = .failed
            case .idle, .installingKey: break
            }
        }
        .onChange(of: model.ouraNeedsPairing) { msg in

            guard type == .oura, ouraStep == .adopting, msg != nil else { return }
            ouraStep = .failed
        }
    }

    private var header: some View {
        HStack(spacing: 12) {

            if showBack {
                Button(action: goBack) {
                    Image(systemName: "chevron.left")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(headerTitle).font(StrandFont.title2)
                    .foregroundStyle(StrandPalette.textPrimary)
                if let sub = headerSubtitle {
                    Text(sub).font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
            }
            Spacer()
            Button(action: { stopAllScans(); onClose() }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(20)
    }

    private var showBack: Bool {
        if type == .oura { return ouraStep != .adopting }
        return step != .type
    }

    private var headerTitle: LocalizedStringKey {
        if type == .oura {
            switch ouraStep {
            case .gate:     return ouraAdvancedKeyMode ? "Advanced: use your own key" : "Oura ring"
            case .prep:     return "Get your ring ready"
            case .pick:     return "Pick the ring"
            case .confirm:  return "Your ring"
            case .adopting: return "Taking over your ring"
            case .failed:   return "Could not take over"
            }
        }
        switch step {
        case .type:    return "Add a device"
        case .prep:    return LocalizedStringKey(type.map(typeTitle) ?? String(localized: "Add a device"))
        case .pick:    return "Pick your device"
        case .confirm: return "Name & confirm"
        }
    }

    private var headerSubtitle: LocalizedStringKey? {
        if type == .oura {
            switch ouraStep {
            case .gate:    return ouraAdvancedKeyMode ? "Power users only." : "Take it over locally. Beta."
            case .prep:    return "Reset it in the Oura app first."
            case .pick:    return "Tap the one that's yours."
            case .confirm, .adopting, .failed: return nil
            }
        }
        switch step {
        case .type:    return "What are you adding?"
        case .prep:    return "Get it ready, then scan."
        case .pick:    return "Tap the one that's yours."
        case .confirm: return nil
        }
    }

    @ViewBuilder private var typeStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            typeRow(.whoop5mg, icon: "applewatch.side.right",
                    title: "WHOOP 5.0 / MG",
                    subtitle: String(localized: "Newer WHOOP band with live data and history sync"))
            typeRow(.whoop4, icon: "applewatch.side.right",
                    title: "WHOOP 4.0",
                    subtitle: String(localized: "NOOP's primary, fully-supported band"))
            typeRow(.hrStrap, icon: "heart.circle",
                    title: String(localized: "Heart-rate strap"),
                    subtitle: String(localized: "Polar, Wahoo, Coospo, Garmin HRM, Amazfit Helio broadcast"))
            typeRow(.gymEquipment, icon: "figure.run.treadmill",
                    title: String(localized: "Gym equipment"),
                    subtitle: String(localized: "Treadmill, indoor bike, rower or cross-trainer (Bluetooth FTMS)"))

            Text("Experimental").strandOverline().padding(.top, 8)
            experimentalTierNote
            typeRow(.oura, icon: "circle.circle",
                    title: String(localized: "Oura ring"),
                    subtitle: String(localized: "Take over your ring locally. Beta. This replaces the Oura app."))
            typeRow(.amazfit, icon: "waveform.path.ecg.rectangle",
                    title: "Amazfit / Zepp",
                    subtitle: String(localized: "Incl. Helio. Live heart rate where the band exposes it. Help us test."))
            typeRow(.miBand, icon: "waveform.path.ecg",
                    title: "Xiaomi Mi Band",
                    subtitle: String(localized: "Live heart rate on bands that don't need pairing. Help us test."))
            typeRow(.garmin, icon: "applewatch",
                    title: String(localized: "Garmin watch"),
                    subtitle: String(localized: "Uses the watch's Broadcast Heart Rate. We'll show you how."))

            whoopFirstNote
        }
    }

    private func typeRow(_ t: DeviceType, icon: String, title: String, subtitle: String) -> some View {
        Button {
            type = t
            nameDraft = ""

            if t == .oura {
                ouraConsented = false
                ouraAdvancedKeyMode = false
                ouraKeyDraft = ""
                ouraConfirmAdopt = false
                pickedOura = nil
                ouraStep = .gate
            } else {
                step = .prep
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(StrandFont.title2)
                    .foregroundStyle(StrandPalette.accent)
                    .frame(width: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text(subtitle).font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frostedCardSurface(cornerRadius: 14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title). \(subtitle)")
    }

    @ViewBuilder private var prepStep: some View {
        if let type, type != .oura {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(systemName: typeIcon(type))
                        .font(.system(size: 30))
                        .foregroundStyle(StrandPalette.accent)
                        .accessibilityHidden(true)
                    Text(typeTitle(type)).font(StrandFont.title2)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Spacer()
                }

                if type == .whoop5mg {
                    experimentalNote
                } else if type.isExperimental {
                    experimentalTierNote
                }

                if type.isWhoop {
                    singleConnectionWarning
                }

                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(prepInstructions(type).enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(StrandFont.subhead)
                                .foregroundStyle(StrandPalette.accent)
                                .accessibilityHidden(true)
                            Text(line)
                                .font(StrandFont.body)
                                .foregroundStyle(StrandPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frostedCardSurface(cornerRadius: 14)

                Button {
                    startScan(for: type)
                    step = .pick
                } label: {
                    Label("Scan", systemImage: "dot.radiowaves.left.and.right")
                        .font(StrandFont.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .appleInspiredTint("deviceSetup")
                .accessibilityLabel("Scan for \(typeTitle(type))")
            }
        }
    }

    private func prepInstructions(_ t: DeviceType) -> [String] {
        switch t {
        case .whoop4:
            return [
                String(localized: "Put your WHOOP 4.0 on your wrist and make sure it's awake."),
                String(localized: "Make sure it's NOT connected to the official WHOOP app right now."),
                String(localized: "NOOP will look for it nearby."),
            ]
        case .whoop5mg:
            return [
                String(localized: "WHOOP 5.0 / MG bonds to one device at a time. Unpair it from the official WHOOP app first."),
                String(localized: "Put the band into pairing mode, on your wrist and awake."),
                String(localized: "NOOP will look for it nearby."),
            ]
        case .hrStrap:
            return [
                String(localized: "Wake your strap. Put it on, or dampen the contacts."),
                String(localized: "Make sure it isn't connected to another app (a bike computer, the brand's own app…)."),
                String(localized: "NOOP will look for it nearby."),
            ]
        case .gymEquipment:
            return [
                String(localized: "Wake the machine. Start pedalling, walking or rowing so it powers on its Bluetooth."),
                String(localized: "Make sure it isn't already connected to another app (Zwift, the gym's app, a bike computer…)."),
                String(localized: "NOOP looks for machines that broadcast the standard Bluetooth Fitness Machine service."),
            ]
        case .amazfit:
            return [
                String(localized: "Wake your Amazfit / Zepp band and make sure it isn't connected to the Zepp app right now."),
                String(localized: "NOOP reads live heart rate when the band exposes it. Some bands need a pairing we can't do yet. If so, we'll say so honestly."),
                String(localized: "Experimental: this is best-effort. If live doesn't work, you can export from Zepp and import the file."),
            ]
        case .miBand:
            return [
                String(localized: "Wake your Mi Band and make sure it isn't connected to the Mi Fitness / Zepp Life app right now."),
                String(localized: "NOOP reads live heart rate on bands that don't require pairing. Newer bands need an auth handshake we can't do yet."),
                String(localized: "Experimental: if your band needs pairing, we'll tell you honestly rather than show a fake reading."),
            ]
        case .garmin:
            return GarminBroadcast.broadcastHint
        case .oura:

            return [
                String(localized: "Open the official Oura app and remove this ring (Oura calls it \"factory reset\" or \"unpair and reset\"). This wipes the ring's owner so NOOP can take it over."),
                String(localized: "Keep the ring on the charger or on your finger so it stays awake."),
                String(localized: "Make sure the Oura app is fully closed. A ring answers one owner at a time."),
                String(localized: "When the ring is reset and waking, tap Scan below."),
            ]
        }
    }

    @ViewBuilder private var ouraFlow: some View {
        VStack(alignment: .leading, spacing: 16) {

            if ouraStep == .gate || ouraStep == .prep {
                HStack(spacing: 14) {
                    Image(systemName: "circle.circle")
                        .font(.system(size: 30))
                        .foregroundStyle(StrandPalette.accent)
                        .accessibilityHidden(true)
                    Text("Oura ring").font(StrandFont.title2)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Spacer()
                    StatePill("Beta", tone: .warning, showsDot: false)
                }
            }

            switch ouraStep {
            case .gate:     if ouraAdvancedKeyMode { ouraAdvancedKeyFace } else { ouraConsentGateFace }
            case .prep:     ouraResetChecklistFace
            case .pick:     ouraPickFace
            case .confirm:  ouraConfirmFace
            case .adopting: ouraAdoptingFace
            case .failed:   ouraFailedFace
            }
        }
    }

    @ViewBuilder private var ouraConsentGateFace: some View {
        ouraBetaBanner

        StrandCard(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What you get").strandOverline()
                    ouraBullet(String(localized: "Your ring talks to NOOP only, fully offline, no Oura account."))
                    ouraBullet(String(localized: "Live heart rate, and HRV when the ring can measure it."))
                    ouraBullet(String(localized: "Overnight sleep staging, resting heart rate, skin-temperature trend, motion and battery, read straight off the ring."))
                    ouraBullet(String(localized: "NOOP's own Charge, Effort and Rest, computed on your device from published methods."))
                }
                Divider().overlay(StrandPalette.hairline)
                VStack(alignment: .leading, spacing: 6) {
                    Text("What you lose").strandOverline()
                    ouraBullet(String(localized: "The Oura app and your Oura account stop working with this ring. This is the point. You are replacing Oura."))
                    ouraBullet(String(localized: "Oura's own Readiness and Sleep scores. NOOP does not copy them. It computes its own."))
                    ouraBullet(String(localized: "Anything that needs Oura's cloud (web dashboard, Oura's coaching, shared circles)."))
                    ouraBullet(String(localized: "Likely your Oura warranty and support, because the ring is no longer paired to Oura. Treat this as permanent."))
                }
            }
        }

        Button {
            ouraConsented.toggle()
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: ouraConsented ? "checkmark.square.fill" : "square")
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.statusCritical)
                    .accessibilityHidden(true)
                Text("I understand this disconnects the ring from Oura and that NOOP cannot undo it for me. To go back to Oura I would factory-reset the ring again and set it up in the Oura app.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(StrandPalette.statusCritical.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("I understand this disconnects the ring from Oura and that NOOP cannot undo it for me.")
        .accessibilityAddTraits(ouraConsented ? [.isSelected] : [])

        Button {
            ouraStep = .prep
        } label: {
            Label("Continue", systemImage: "arrow.right")
                .font(StrandFont.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .appleInspiredTint("deviceSetup")
        .disabled(!ouraConsented)
        .accessibilityHint("Continue to get your ring ready")

        Button("Keep the Oura app instead (import a file)") {
            stopAllScans()
            onClose()
        }
        .font(StrandFont.subhead)
        .buttonStyle(.plain)
        .foregroundStyle(StrandPalette.accent)
        .accessibilityLabel("Keep the Oura app instead, import a file")

        Button("Advanced: I already have my ring's key") {
            ouraAdvancedKeyMode = true
        }
        .font(StrandFont.footnote)
        .buttonStyle(.plain)
        .foregroundStyle(StrandPalette.accent)
        .accessibilityLabel("Advanced. I already have my ring's key.")
    }

    @ViewBuilder private var ouraResetChecklistFace: some View {
        Text("Reset it in the Oura app first, then scan.")
            .font(StrandFont.subhead)
            .foregroundStyle(StrandPalette.textSecondary)

        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(StrandPalette.statusWarning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("A ring talks to one owner at a time.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.statusWarning)
                    .fixedSize(horizontal: false, vertical: true)
                Text("If the Oura app is still running it will hold the ring and adoption will fail. Force-quit Oura, then scan.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.statusWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StrandPalette.statusWarning.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))

        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(prepInstructions(.oura).enumerated()), id: \.offset) { _, line in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.accent)
                        .accessibilityHidden(true)
                    Text(line)
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedCardSurface(cornerRadius: 14)

        Button {
            startScan(for: .oura)
            ouraStep = .pick
        } label: {
            Label("Scan for your ring", systemImage: "dot.radiowaves.left.and.right")
                .font(StrandFont.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .appleInspiredTint("deviceSetup")
        .accessibilityLabel("Scan for your Oura ring")
    }

    @ViewBuilder private var ouraAdvancedKeyFace: some View {
        Text("Power users only.")
            .font(StrandFont.subhead)
            .foregroundStyle(StrandPalette.textSecondary)

        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "key.horizontal")
                .foregroundStyle(StrandPalette.statusWarning)
                .accessibilityHidden(true)
            Text("If you extracted your ring's 16-byte key from a previous Oura setup, NOOP can talk to the ring with that key without resetting it, so the Oura app keeps working too. NOOP does not extract keys for you and cannot help you find one. If you do not know what this means, go back and use the standard setup or file import.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.statusWarning)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StrandPalette.statusWarning.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))

        Text("Ring key (32 hex characters)").strandOverline()
        TextField("0123456789abcdef0123456789abcdef", text: $ouraKeyDraft)
            .textFieldStyle(.plain)
            .font(StrandFont.body.monospaced())
            .foregroundStyle(StrandPalette.textPrimary)
            .autocorrectionDisabled(true)
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .padding(12)
            .background(StrandPalette.surfaceInset,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityLabel("Ring key, 32 hexadecimal characters")
        if !ouraKeyDraft.isEmpty && ouraKeyBytes == nil {
            Text("That is not a 32-character hex key.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.statusCritical)
        }
        Text("NOOP stores this key only on this device, in the same place it stores your paired bands.")
            .font(StrandFont.footnote)
            .foregroundStyle(StrandPalette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)

        Button {
            startScan(for: .oura)
            ouraStep = .pick
        } label: {
            Label("Scan for your ring", systemImage: "dot.radiowaves.left.and.right")
                .font(StrandFont.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .appleInspiredTint("deviceSetup")
        .disabled(ouraKeyBytes == nil)
        .accessibilityLabel("Scan for your Oura ring")

        Button("Back to standard setup") {
            ouraAdvancedKeyMode = false
            ouraKeyDraft = ""
        }
        .font(StrandFont.footnote)
        .buttonStyle(.plain)
        .foregroundStyle(StrandPalette.accent)
    }

    @ViewBuilder private var ouraPickFace: some View {
        OuraPickList(scanner: ouraScanner,
                     onSelect: { ring in
                         let gen = ring.detectedGen ?? .gen3
                         pickedOura = (ring: ring, gen: gen)
                         clearOtherPicks(except: .oura)
                         nameDraft = String(localized: "Oura ring")
                         ouraScanner.stopScan()
                         ouraStep = .confirm
                     },
                     onRescan: { ouraScanner.scan() },
                     onUseImport: {
                         ouraScanner.stop()
                         onClose()
                     })
    }

    @ViewBuilder private var ouraConfirmFace: some View {
        let gen = pickedOura?.gen ?? .gen3
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "circle.circle")
                        .font(.system(size: 22))
                        .foregroundStyle(StrandPalette.accent)
                        .accessibilityHidden(true)
                    Text(gen.displayName).font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Spacer()
                    StatePill("Beta", tone: .warning, showsDot: false)
                }
                ForEach(Array(ouraCapabilityRows(for: gen).enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: 8) {
                        Text(row.mark)
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textTertiary)
                            .frame(width: 14, alignment: .leading)
                        Text(row.label)
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("Beta. * is an on-device estimate. Skin temp is a trend versus your own baseline, steps are a raw motion count, and HRV needs you to be still. No Oura Readiness or SpO2 percentage comes off the ring (import an Oura file for those).")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frostedCardSurface(cornerRadius: 14)

            Text("Name").strandOverline()
            TextField("Oura ring", text: $nameDraft)
                .textFieldStyle(.plain)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
                .padding(12)
                .background(StrandPalette.surfaceInset,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel("Device name")

            if ouraAdvancedKeyMode {

                Button {
                    finishAdvancedOura()
                } label: {
                    Text("Connect to this ring")
                        .font(StrandFont.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .appleInspiredTint("deviceSetup")
                .accessibilityLabel("Connect to this ring")
                Text("Both NOOP and the Oura app can use a ring you own by key, but only one can hold the Bluetooth link at a time.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {

                Button {
                    ouraConfirmAdopt = true
                } label: {
                    Text("Take over this ring")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.statusCritical)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(StrandPalette.statusCritical.opacity(0.16),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Take over this ring")
            }
        }
    }

    @ViewBuilder private var ouraAdoptingFace: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ProgressView().appleInspiredTint("deviceSetup")
                Text("Taking over your ring")
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
            }
            Text("Installing NOOP's key and confirming the ring answers only to NOOP. Keep the ring close and do not open the Oura app.")
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedCardSurface(cornerRadius: 14)
    }

    @ViewBuilder private var ouraFailedFace: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("We could not take over this ring.")
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
            Text(model.ouraNeedsPairing ?? "The most common cause is the ring was not fully reset in the Oura app, or the Oura app is still running. Reset the ring again, force-quit Oura, then try once more. If it keeps failing, your ring may be a generation NOOP cannot adopt yet. The ring is not bricked: re-pair it in the Oura app to recover it. You can still use file import.")
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    pickedOura = nil
                    ouraScanner.scan()
                    ouraStep = .pick
                } label: {
                    Text("Try again")
                        .font(StrandFont.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .appleInspiredTint("deviceSetup")
                .accessibilityLabel("Try again")

                Button {
                    ouraScanner.stop()
                    onClose()
                } label: {
                    Text("Use file import")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(StrandPalette.surfaceInset,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Use file import")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedCardSurface(cornerRadius: 14)
    }

    private func ouraCapabilityRows(for gen: OuraRingGen) -> [(mark: String, label: String)] {
        let live = (gen == .gen5) ? "*" : "✓"
        let firm = (gen == .gen5) ? "*" : "✓"
        return [
            (live, String(localized: "Live heart rate")),
            ("*", "HRV (rMSSD)"),
            (firm, String(localized: "Resting heart rate")),
            (firm, String(localized: "Sleep staging")),
            ("*", String(localized: "Skin-temperature trend")),
            ("*", String(localized: "Steps / motion")),
            (firm, String(localized: "Battery")),
            ("-", String(localized: "Blood oxygen (SpO2 %)")),
            ("-", String(localized: "Oura Readiness / Sleep score")),
        ]
    }

    private var ouraBetaBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "flask")
                .foregroundStyle(StrandPalette.statusWarning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Beta. Read this first.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.statusWarning)
                Text("Local Oura support is new and we cannot test every ring here. It may not connect on your ring, and it can change between updates. NOOP never makes up a number. If something does not work, it will tell you plainly.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.statusWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StrandPalette.statusWarning.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func ouraBullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "circle.fill")
                .font(.system(size: 5))
                .foregroundStyle(StrandPalette.textTertiary)
                .padding(.top, 6)
                .accessibilityHidden(true)
            Text(text)
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var ouraKeyBytes: Data? {
        let hex = ouraKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard hex.count == OuraKeyStore.keyLength * 2 else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(OuraKeyStore.keyLength)
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            guard let b = UInt8(hex[idx..<next], radix: 16) else { return nil }
            bytes.append(b)
            idx = next
        }
        return Data(bytes)
    }

    private func typeIcon(_ t: DeviceType) -> String {
        switch t {
        case .whoop4, .whoop5mg: return "applewatch.side.right"
        case .hrStrap:           return "heart.circle"
        case .gymEquipment:      return "figure.run.treadmill"
        case .amazfit:           return "waveform.path.ecg.rectangle"
        case .miBand:            return "waveform.path.ecg"
        case .garmin:            return "applewatch"
        case .oura:              return "circle.circle"
        }
    }

    @ViewBuilder private var pickStep: some View {
        if let type {
            if type.isWhoop {

                WhoopPickList(ble: model.ble) { strap in
                    pickedWhoop = strap
                    pickedStrap = nil
                    pickedMachine = nil
                    pickedHuami = nil
                    nameDraft = strap.name.isEmpty ? typeTitle(type) : strap.name
                    model.stopWhoopScan()
                    step = .confirm
                } onRescan: {
                    model.presentWhoopScan(model: type.whoopModel ?? .whoop4)
                }
            } else if type == .gymEquipment {
                FTMSPickList(scanner: ftmsScanner) { machine in
                    pickedMachine = machine
                    clearOtherPicks(except: .gymEquipment)
                    nameDraft = machine.name
                    ftmsScanner.stopScan()
                    step = .confirm
                } onRescan: {
                    ftmsScanner.scan()
                }
            } else if type == .amazfit || type == .miBand {

                HuamiPickList(scanner: huamiScanner) { dev in
                    pickedHuami = dev
                    clearOtherPicks(except: type)
                    nameDraft = dev.name
                    huamiScanner.stopScan()
                    step = .confirm
                } onRescan: {
                    huamiScanner.scan()
                }
            } else {

                HRPickList(scanner: hrScanner) { strap in
                    pickedStrap = strap
                    clearOtherPicks(except: type ?? .hrStrap)
                    nameDraft = strap.name
                    hrScanner.stopScan()
                    step = .confirm
                } onRescan: {
                    hrScanner.scan()
                }
            }
        }
    }

    private func clearOtherPicks(except keep: DeviceType) {
        if keep.isWhoop == false { pickedWhoop = nil }
        switch keep {
        case .hrStrap, .garmin:    pickedHuami = nil; pickedMachine = nil; pickedOura = nil
        case .gymEquipment:        pickedStrap = nil; pickedHuami = nil; pickedOura = nil
        case .amazfit, .miBand:    pickedStrap = nil; pickedMachine = nil; pickedOura = nil
        case .oura:                pickedStrap = nil; pickedMachine = nil; pickedHuami = nil
        default:                   pickedStrap = nil; pickedMachine = nil; pickedHuami = nil; pickedOura = nil
        }
    }

    @ViewBuilder private var confirmStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                SignalBars(rssi: confirmRSSI)
                VStack(alignment: .leading, spacing: 2) {
                    Text(confirmAdvertisedName).font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text(confirmBrand).font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
                Spacer()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frostedCardSurface(cornerRadius: 12)

            Text("Name").strandOverline()
            TextField("Device name", text: $nameDraft)
                .textFieldStyle(.plain)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
                .padding(12)
                .background(StrandPalette.surfaceInset,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel("Device name")

            Button("Add") { askMakeActive = true }
                .buttonStyle(.borderedProminent)
                .appleInspiredTint("deviceSetup")
                .frame(maxWidth: .infinity)
                .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .padding(.top, 4)
        }
    }

    private var confirmName: String {
        let n = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? confirmAdvertisedName : n
    }
    private var confirmAdvertisedName: String {
        if let pickedWhoop { return pickedWhoop.name.isEmpty ? (type.map(typeTitle) ?? String(localized: "Device")) : pickedWhoop.name }
        if let pickedStrap { return pickedStrap.name }
        if let pickedMachine { return pickedMachine.name }
        if let pickedHuami { return pickedHuami.name }
        if let pickedOura { return pickedOura.ring.name }
        return type.map(typeTitle) ?? String(localized: "Device")
    }
    private var confirmBrand: String {
        if type?.isWhoop == true { return "WHOOP" }
        if type == .gymEquipment { return String(localized: "Gym equipment") }

        if let brand = type?.experimentalBrand, brand != .oura { return brand.displayBrand }

        if let pickedOura { return String(localized: "\(pickedOura.gen.displayName) · Beta") }
        if let pickedStrap { return brandGuess(from: pickedStrap.name) }
        return String(localized: "Heart-rate strap")
    }
    private var confirmRSSI: Int {
        pickedWhoop?.rssi ?? pickedStrap?.rssi ?? pickedMachine?.rssi ?? pickedHuami?.rssi ?? pickedOura?.ring.rssi ?? -70
    }

    private func goBack() {

        if type == .oura {
            ouraGoBack()
            return
        }
        switch step {
        case .type:    break
        case .prep:    step = .type
        case .pick:    stopAllScans(); step = .prep
        case .confirm:

            if let type { startScan(for: type) }
            pickedWhoop = nil; pickedStrap = nil; pickedMachine = nil; pickedHuami = nil; pickedOura = nil
            step = .pick
        }
    }

    private func ouraGoBack() {
        switch ouraStep {
        case .gate:

            if ouraAdvancedKeyMode {
                ouraAdvancedKeyMode = false
                ouraKeyDraft = ""
            } else {
                type = nil
                ouraConsented = false
            }
        case .prep:
            ouraStep = .gate
        case .pick:
            ouraScanner.stop()
            pickedOura = nil
            ouraStep = ouraAdvancedKeyMode ? .gate : .prep
        case .confirm:
            ouraScanner.scan()
            pickedOura = nil
            ouraStep = .pick
        case .adopting, .failed:
            ouraScanner.scan()
            pickedOura = nil
            ouraStep = .pick
        }
    }

    private func startScan(for type: DeviceType) {
        switch type {
        case .whoop4, .whoop5mg: model.presentWhoopScan(model: type.whoopModel ?? .whoop4)
        case .gymEquipment:      ftmsScanner.scan()
        case .amazfit, .miBand:  huamiScanner.scan()
        case .oura:              ouraScanner.scan()

        case .hrStrap, .garmin:  hrScanner.scan()
        }
    }

    private func stopAllScans() {
        model.stopWhoopScan()
        hrScanner.stopScan()
        ftmsScanner.stopScan()
        huamiScanner.stopScan()
        ouraScanner.stop()
    }

    private func finishAdd(makeActive: Bool) {
        stopAllScans()
        let now = Int(Date().timeIntervalSince1970)
        let name = confirmName
        let device: PairedDevice

        if let pickedWhoop, let type, let wm = type.whoopModel {

            let modelLabel = (wm == .whoop4) ? "4.0" : "5.0 MG"
            device = PairedDevice(
                id: "whoop-\(pickedWhoop.uuid)",
                brand: "WHOOP",
                model: modelLabel,
                nickname: name,
                peripheralId: pickedWhoop.uuid,
                sourceKind: .liveBLE,
                capabilities: WhoopLiveCapabilities.metrics(forModel: modelLabel),
                status: .paired,
                addedAt: now, lastSeenAt: now)
        } else if let pickedStrap {

            let garmin = (type == .garmin) ? ExperimentalBrand.garmin : nil
            device = PairedDevice(
                id: "\(garmin?.idPrefix ?? "strap")-\(pickedStrap.id.uuidString)",
                brand: garmin?.displayBrand ?? brandGuess(from: pickedStrap.name),
                model: pickedStrap.name,
                nickname: name == pickedStrap.name ? nil : name,
                peripheralId: pickedStrap.id.uuidString,
                sourceKind: .liveBLE,
                capabilities: [.hr, .hrv],
                status: .paired,
                addedAt: now, lastSeenAt: now)
        } else if let pickedHuami {

            let brand = type?.experimentalBrand ?? .amazfit
            device = PairedDevice(
                id: "\(brand.idPrefix)-\(pickedHuami.id.uuidString)",
                brand: brand.displayBrand,
                model: pickedHuami.name,
                nickname: name == pickedHuami.name ? nil : name,
                peripheralId: pickedHuami.id.uuidString,
                sourceKind: brand.sourceKind,
                capabilities: [.hr],
                status: .paired,
                addedAt: now, lastSeenAt: now)
        } else if let pickedMachine {

            device = PairedDevice(
                id: "ftms-\(pickedMachine.id.uuidString)",
                brand: "Gym equipment",
                model: pickedMachine.name,
                nickname: name == pickedMachine.name ? nil : name,
                peripheralId: pickedMachine.id.uuidString,
                sourceKind: .ftms,
                capabilities: [.hr],
                status: .paired,
                addedAt: now, lastSeenAt: now)
        } else {

            onClose(); return
        }

        model.registerDevice(device, makeActive: makeActive)
        onClose()
    }

    private func buildOuraDevice() -> PairedDevice? {
        guard let pickedOura else { return nil }
        let now = Int(Date().timeIntervalSince1970)
        let gen = pickedOura.gen
        let uuid = pickedOura.ring.id.uuidString
        let name = confirmName

        let oura = ExperimentalBrand.oura
        return PairedDevice(
            id: "\(oura.idPrefix)-\(uuid)",
            brand: oura.displayBrand,
            model: gen.displayName,
            nickname: name == String(localized: "Oura ring") ? nil : name,
            peripheralId: uuid,
            sourceKind: oura.sourceKind,
            capabilities: ouraCapabilities(for: gen),
            status: .paired,
            addedAt: now, lastSeenAt: now)
    }

    private func commitOuraAdopt() {
        guard let device = buildOuraDevice() else { onClose(); return }
        stopAllScans()
        ouraStep = .adopting
        model.adoptOuraRing(device)
    }

    private func finishAdvancedOura() {
        guard let device = buildOuraDevice(), let key = ouraKeyBytes else { onClose(); return }
        stopAllScans()
        OuraKeyStore.save(key, deviceId: device.id)

        model.registerDevice(device, makeActive: true)
        onClose()
    }

    private func ouraCapabilities(for gen: OuraRingGen) -> Set<Metric> {
        var caps: Set<Metric> = []
        for m in gen.capabilities {
            switch m {
            case .hr:       caps.insert(.hr)
            case .hrv:      caps.insert(.hrv)
            case .spo2:     caps.insert(.spo2)
            case .skinTemp: caps.insert(.skinTemp)
            case .sleep:    caps.insert(.sleep)
            }
        }
        return caps
    }

    private func typeTitle(_ t: DeviceType) -> String {
        switch t {
        case .whoop5mg:     return "WHOOP 5.0 / MG"
        case .whoop4:       return "WHOOP 4.0"
        case .hrStrap:      return String(localized: "Heart-rate strap")
        case .gymEquipment: return String(localized: "Gym equipment")
        case .amazfit:      return "Amazfit / Zepp"
        case .miBand:       return "Xiaomi Mi Band"
        case .garmin:       return String(localized: "Garmin watch")
        case .oura:         return String(localized: "Oura ring")
        }
    }

    private var experimentalTierNote: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "flask")
                .foregroundStyle(StrandPalette.statusWarning)
                .accessibilityHidden(true)
            Text("Experimental, best-effort support. We're still testing these, so they might not connect on every device. They never make up data, and they'll tell you honestly when live isn't possible.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.statusWarning)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StrandPalette.statusWarning.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var experimentalNote: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "flask")
                .foregroundStyle(StrandPalette.statusWarning)
                .accessibilityHidden(true)
            Text("WHOOP 5.0 / MG supports live data and strap history. Protocol-research tools are available separately in Test Centre.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.statusWarning)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StrandPalette.statusWarning.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var singleConnectionWarning: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(StrandPalette.statusWarning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Your WHOOP only talks to one phone at a time.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.statusWarning)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Force-quit the official WHOOP app first, or pairing may fail.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.statusWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StrandPalette.statusWarning.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Heads-up. Your WHOOP only talks to one phone at a time. Force-quit the official WHOOP app first, or pairing may fail.")
    }

    private var whoopFirstNote: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .foregroundStyle(StrandPalette.textTertiary)
                .accessibilityHidden(true)
            Text("WHOOP is NOOP's primary, fully-supported band. Other heart-rate straps stream live heart rate and HRV, but not WHOOP's deeper sleep and recovery data.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 10)
    }

    private func brandGuess(from name: String) -> String {
        DeviceBrandCatalog.spec(forAdvertisedName: name)?.brand ?? String(localized: "Heart-rate strap")
    }
}

private struct WhoopPickList: View {
    @ObservedObject var ble: BLEManager
    let onSelect: ((uuid: String, name: String, rssi: Int)) -> Void
    let onRescan: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            ScanStatusBar(searching: true, onRescan: onRescan)
            let found = ble.discoveredWhoops.sorted { $0.rssi > $1.rssi }
            if found.isEmpty {
                SearchingCard(whoopHint: true)
            } else {
                ForEach(found, id: \.uuid) { strap in
                    DiscoveredRow(name: strap.name.isEmpty ? "WHOOP" : strap.name,
                                  subtitle: "WHOOP",
                                  rssi: strap.rssi) {
                        onSelect(strap)
                    }
                }
            }
        }
    }
}

private struct HRPickList: View {
    @ObservedObject var scanner: StandardHRSource
    let onSelect: (StandardHRSource.DiscoveredStrap) -> Void
    let onRescan: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            ScanStatusBar(searching: scanner.scanning, onRescan: onRescan)
            if scanner.discovered.isEmpty {
                SearchingCard()
            } else {
                ForEach(scanner.discovered.sorted { $0.rssi > $1.rssi }) { strap in
                    DiscoveredRow(name: strap.name,
                                  subtitle: brandGuess(from: strap.name),
                                  rssi: strap.rssi) {
                        onSelect(strap)
                    }
                }
            }
        }
    }

    private func brandGuess(from name: String) -> String {
        DeviceBrandCatalog.spec(forAdvertisedName: name)?.brand ?? String(localized: "Heart-rate strap")
    }
}

private struct FTMSPickList: View {
    @ObservedObject var scanner: FTMSSource
    let onSelect: (FTMSSource.DiscoveredMachine) -> Void
    let onRescan: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            ScanStatusBar(searching: scanner.scanning, onRescan: onRescan)
            if scanner.discovered.isEmpty {
                SearchingCard()
            } else {
                ForEach(scanner.discovered.sorted { $0.rssi > $1.rssi }) { machine in
                    DiscoveredRow(name: machine.name,
                                  subtitle: String(localized: "Gym equipment"),
                                  rssi: machine.rssi) {
                        onSelect(machine)
                    }
                }
            }
        }
    }
}

private struct HuamiPickList: View {
    @ObservedObject var scanner: HuamiHRSource
    let onSelect: (HuamiHRSource.DiscoveredDevice) -> Void
    let onRescan: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            ScanStatusBar(searching: scanner.scanning, onRescan: onRescan)
            if scanner.discovered.isEmpty {
                SearchingCard()
            } else {
                ForEach(scanner.discovered.sorted { $0.rssi > $1.rssi }) { dev in
                    DiscoveredRow(name: dev.name, subtitle: String(localized: "Experimental"), rssi: dev.rssi) {
                        onSelect(dev)
                    }
                }
            }
        }
    }
}

private struct OuraPickList: View {
    @ObservedObject var scanner: OuraLiveSource
    let onSelect: (OuraLiveSource.DiscoveredRing) -> Void
    let onRescan: () -> Void

    let onUseImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            ScanStatusBar(searching: scanner.scanning, onRescan: onRescan)
            if let msg = scanner.needsPairing {

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(StrandPalette.statusWarning)
                            .accessibilityHidden(true)
                        Text(msg)
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Use file import") { onUseImport() }
                        .buttonStyle(.borderedProminent)
                        .appleInspiredTint("deviceSetup")
                        .accessibilityLabel("Use file import for Oura")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frostedCardSurface(cornerRadius: 14)
            } else if scanner.discovered.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SearchingCard()
                    Text("Not showing up? Make sure you reset the ring in the Oura app and force-quit it, then tap Rescan. A ring still owned by Oura will not list here.")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ForEach(scanner.discovered.sorted { $0.rssi > $1.rssi }) { ring in
                    DiscoveredRow(name: ring.name,
                                  subtitle: String(localized: "\(ring.detectedGen?.displayName ?? String(localized: "Oura ring")) · Beta"),
                                  rssi: ring.rssi) {
                        onSelect(ring)
                    }
                }
            }
        }
    }
}

private struct ScanStatusBar: View {
    let searching: Bool
    let onRescan: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            StatePill(searching ? "Searching…" : "Idle",
                      tone: searching ? .accent : .neutral,
                      pulsing: searching)
            Spacer()
            Button("Rescan", action: onRescan)
                .font(StrandFont.subhead)
                .buttonStyle(.plain)
                .foregroundStyle(StrandPalette.accent)
        }
    }
}

private struct SearchingCard: View {

    var whoopHint: Bool = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ProgressView().appleInspiredTint("deviceSetup")
            Text("Searching…")
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
            Text("Make sure it's awake and not connected elsewhere.")
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if whoopHint {
                Text("Not showing up? The official WHOOP app may still be holding it. Force-quit that app, then tap Rescan.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.statusWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .frostedCardSurface(cornerRadius: 14)
    }
}

private struct DiscoveredRow: View {
    let name: String
    let subtitle: String
    let rssi: Int
    let onTap: () -> Void
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                SignalBars(rssi: rssi)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text(subtitle)
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frostedCardSurface(cornerRadius: 12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), signal \(SignalBars.level(for: rssi)) of 4")
    }
}

#if DEBUG
#Preview("Add device wizard") {
    let model = AppModel()
    return AddDeviceWizard(live: model.live, onClose: {})
        .environment(model)
        .environmentObject(model.live)
        .frame(width: 480, height: 760)
        .background(StrandPalette.surfaceBase)
        .preferredColorScheme(.dark)
}
#endif
