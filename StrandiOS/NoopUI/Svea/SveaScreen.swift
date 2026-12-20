import Biscuit
import Combine
import StrandDesign
import SwiftUI

struct NoopAct7Screens: View {
    var navigation: NoopNavigation
    @EnvironmentObject private var coach: AICoachEngine
    @AppStorage(NoopAISwitches.companionKey) private var companionOn = false

    var body: some View {
        screens
            #if DEBUG
            .task {
                if CommandLine.arguments.contains("--svea-demo") { coach.seedDemoChat() }
                if CommandLine.arguments.contains("--svea-demo-long") { coach.seedLongDemoChats() }
            }
            #endif
    }

    private static var demo: Bool {
        #if DEBUG
        CommandLine.arguments.contains("--svea-demo") || CommandLine.arguments.contains("--svea-demo-long")
        #else
        false
        #endif
    }

    @ViewBuilder private var screens: some View {
        switch navigation.route {
        case .coach:
            if !companionOn {
                NoopSveaOff(navigation: navigation)
            } else if coach.isConfigured || Self.demo {
                NoopSveaCoach(navigation: navigation)
            } else {
                NoopSveaGate(navigation: navigation)
            }
        case .setup: NoopSveaSetup(navigation: navigation)
        case .consent: NoopSveaConsent(navigation: navigation)
        case .memory: NoopSveaMemory(navigation: navigation)
        default: NoopSveaCoach(navigation: navigation)
        }
    }
}
