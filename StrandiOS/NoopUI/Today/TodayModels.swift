import Combine
import Foundation
import StrandAnalytics
import StrandDesign
import WhoopStore
import SwiftUI

struct Act2HeartZone {
    let name: String
    let range: String
    let time: String
    let weight: Int
    let color: Color
}

struct Act2Vital {
    let name: String
    let value: String
    let unit: String
    let window: String
    let delta: String
    let plain: String
    let lowLabel: String
    let baselineLabel: String
    let highLabel: String
    let bandStart: CGFloat
    let bandWidth: CGFloat
    let baseline: CGFloat
    let position: CGFloat
    var outside = false
    var deltaIsGood = true
}
