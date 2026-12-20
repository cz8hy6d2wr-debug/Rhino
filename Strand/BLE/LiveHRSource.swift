import Foundation

@MainActor
protocol LiveHRSource: AnyObject {

    func scan()

    func connect(_ id: UUID)

    func stop()
}

extension StandardHRSource: LiveHRSource {}
extension HuamiHRSource: LiveHRSource {}
extension FTMSSource: LiveHRSource {}
extension OuraLiveSource: LiveHRSource {}
