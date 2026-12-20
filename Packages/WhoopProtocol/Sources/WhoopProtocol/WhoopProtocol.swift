import Foundation

public enum WhoopProtocolInfo {

    public static func schemaResourceURL() -> URL? {
        Bundle.module.url(forResource: "whoop_protocol", withExtension: "json")
    }
}
