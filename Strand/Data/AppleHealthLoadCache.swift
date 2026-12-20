import SwiftUI
import WhoopStore
import Foundation
import StrandImport

struct AppleHealthLoadCache {
    let appleRows: [AppleDaily]
    let workoutCount: Int
    let series: [String: [(day: String, value: Double)]]
}

