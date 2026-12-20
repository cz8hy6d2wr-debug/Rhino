import Foundation

extension String {
    var localizedCatalogValue: String {
        Bundle.main.localizedString(forKey: self, value: self, table: nil)
    }
}
