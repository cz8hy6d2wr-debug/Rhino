import Combine
import Foundation

enum LiveHRBannerInputs {

    static func settled(_ changes: [AnyPublisher<Void, Never>]) -> AnyPublisher<Void, Never> {
        Publishers.MergeMany(changes)
            .debounce(for: .zero, scheduler: DispatchQueue.main)
            .eraseToAnyPublisher()
    }
}
