import Foundation
import SwiftUI
import UIKit
import UserNotifications
import PhotosUI
import AVFoundation
import StrandAnalytics
import StrandDesign
import WhoopStore

extension NoopAct5Screens {

    @ViewBuilder func sheetContent(_ which: Sheet) -> some View {
        switch which {
        case .sveaTalk:
            NoopSveaTalkSheet(close: { sheet = nil }).noopSheet([.large])
        case .deletedSleep:
            NoopDeletedSleepScreen(repo: model.repo, reanalyze: {
                await model.intelligence.analyzeRecent()
                await model.repo.refresh()
            }, close: { sheet = nil })
            .noopSheet([.large])
        case .logItem:
            NoopLogItemPicker(selected: behavior.doubleTapLogItem, pick: { behavior.doubleTapLogItem = $0 },
                              close: { sheet = nil })
            .noopSheet([.large])
        case .hevy: NoopHevyScreen()
        case .strava: NoopStravaScreen()
        case .intervals: NoopIntervalsScreen()
        case .routePrivacy: NoopRoutePrivacyScreen()
        case .voicePicker: NoopVoicePicker()
        case .gymKit: NoopGymKitSheet().noopSheet([.large])
        case .releaseNotes:
            WhatsNewView(presentation: .bell, onClose: { sheet = nil }, onFind: { route in
                sheet = nil
                Task { try? await Task.sleep(for: .seconds(0.35)); navigation.push(route) }
            })
            .noopSheet()
        case .coffee: NoopGetCoffeeSheet { sheet = nil }.noopSheet()
        case .sleepReport:
            NoopDeveloperReportSheet(repo: model.repo, live: live, close: { sheet = nil }).noopSheet([.large])
        case .doctorReport:
            NoopDoctorReportSheet(repo: model.repo, close: { sheet = nil }).noopSheet([.large])
        case .terms: NoopTermsReader { sheet = nil }.noopSheet()
        case .tips: NoopTipsSheet().noopSheet([.large])
        case .thanks: NoopThanksSheet { sheet = nil }.noopSheet()
        case .aiAgreement:
            NoopAIAgreementSheet(agree: { agreeToCompanion(includeSensitive: $0) }, decline: { sheet = nil })
        case .testCentre:
            NavigationStack {
                TestCentreView()
                    .noopSheetHeader {
                        HStack { NoopCloseButton { sheet = nil }; Spacer(minLength: 0) }
                    }
            }
        }
    }
}
