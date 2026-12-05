import Foundation
import Combine

struct QuickDrink: Identifiable, Codable {
    var id = UUID()
    let drink: DrinkKind
    let milliliters: Int
    let cupSizeML: Int?

    var title: String {
        if let size = cupSizeML {
            return drinkName(drink) + " · " + cupMeasureText(milliliters, size: size) + "（\(milliliters) mL）"
        }
        return drinkName(drink) + " · \(milliliters) mL"
    }
}

final class QuickDrinks: ObservableObject {
    static let shared = QuickDrinks(defaults: .standard)
    static var all: [QuickDrink] { shared.items }

    @Published private(set) var items: [QuickDrink]
    private let defaults: UserDefaults
    private let key = "mellow.quickDrinks.v1"

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key), let saved = try? JSONDecoder().decode([QuickDrink].self, from: data) {
            items = saved
        } else {
            items = [
                QuickDrink(drink: .water, milliliters: 300, cupSizeML: nil),
                QuickDrink(drink: .coffee, milliliters: 200, cupSizeML: nil)
            ]
            persist()
        }
    }

    func match(_ drink: DrinkKind, milliliters: Int, cupSizeML: Int?) -> QuickDrink? {
        items.first { $0.drink == drink && $0.milliliters == milliliters && $0.cupSizeML == cupSizeML }
    }

    func add(_ drink: DrinkKind, milliliters: Int, cupSizeML: Int?) {
        guard milliliters > 0, cupSizeML.map({ $0 > 0 }) ?? true,
              match(drink, milliliters: milliliters, cupSizeML: cupSizeML) == nil else { return }
        items.append(QuickDrink(drink: drink, milliliters: milliliters, cupSizeML: cupSizeML))
        persist()
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: key)
        }
    }
}
