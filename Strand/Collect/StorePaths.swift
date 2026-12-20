import Foundation
enum StorePaths {

    static func defaultDatabasePath() throws -> String {
        let fm = FileManager.default
        let appSupport = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
        let containerAppSupport = macOSProductionContainerAppSupport(defaultingTo: appSupport)
        let base = containerAppSupport.appendingPathComponent("OpenWhoop", isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        let dbURL = base.appendingPathComponent("whoop.sqlite")

        #if os(iOS)

        let protection: [FileAttributeKey: Any] =
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        try? fm.setAttributes(protection, ofItemAtPath: base.path)
        for suffix in ["", "-wal", "-shm"] {
            let p = dbURL.path + suffix
            if fm.fileExists(atPath: p) { try? fm.setAttributes(protection, ofItemAtPath: p) }
        }
        #endif

        return dbURL.path
    }

    static func strapLogDirectory() throws -> URL {
        let fm = FileManager.default
        let appSupport = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
        var dir = macOSProductionContainerAppSupport(defaultingTo: appSupport)
            .appendingPathComponent("OpenWhoop", isDirectory: true)
            .appendingPathComponent("strap-log", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        #if os(iOS)
        try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                              ofItemAtPath: dir.path)
        #endif
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }

    private static func macOSProductionContainerAppSupport(defaultingTo appSupport: URL) -> URL {
        return appSupport
    }

}
