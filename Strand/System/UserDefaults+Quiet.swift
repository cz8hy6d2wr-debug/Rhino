import Foundation

extension UserDefaults {

    func setIfChanged(_ value: Any?, forKey key: String) {
        guard let value else { return removeIfPresent(forKey: key) }
        if let old = object(forKey: key) as? NSObject, old.isEqual(value) { return }
        set(value, forKey: key)
    }

    func removeIfPresent(forKey key: String) {
        if object(forKey: key) != nil { removeObject(forKey: key) }
    }
}
