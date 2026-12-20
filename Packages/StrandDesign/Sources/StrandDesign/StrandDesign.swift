import SwiftUI
#if !os(watchOS)
import Charts
#endif

public extension View {

    @ViewBuilder
    func onChangeCompat<V: Equatable>(
        of value: V,
        perform action: @escaping (V) -> Void
    ) -> some View {
        if #available(iOS 17.0, macOS 14.0, *) {
            self.onChange(of: value) { _, newValue in action(newValue) }
        } else {
            self.legacyOnChange(of: value, perform: action)
        }
    }
}

private extension View {

    @available(iOS, introduced: 16.0, deprecated: 17.0)
    @available(macOS, introduced: 13.0, deprecated: 14.0)
    @ViewBuilder
    func legacyOnChange<V: Equatable>(
        of value: V,
        perform action: @escaping (V) -> Void
    ) -> some View {
        self.onChange(of: value, perform: action)
    }
}

#if !os(watchOS)
public extension ChartProxy {

    func plotRectCompat(in geo: GeometryProxy) -> CGRect {
        if #available(iOS 17.0, macOS 14.0, *) {
            guard let frame = plotFrame else { return .zero }
            return geo[frame]
        } else {
            return geo[plotAreaFrame]
        }
    }
}
#endif

public enum StrandDesign {
    public static let version = "0.1.0"
}
