import Foundation

extension ItemStore {
    /// Under a row on Home, To-dos and the calendar: "🔗 For Mom's birthday brunch" or "🔗 3 of 4 ready".
    func linkLines(for item: Item) -> [String] {
        Links.rowLine(for: item, links: links, items: items).map { [$0] } ?? []
    }
}
