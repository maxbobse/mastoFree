import Foundation
import Observation

/// Loads and paginates any Mastodon list endpoint that uses `Link` header pagination.
@Observable
final class PagedListModel<Item: Identifiable & Decodable> {
    typealias Loader = (APIClient) async throws -> Page<Item>

    var items: [Item] = []
    var isLoading = false
    var hasLoaded = false
    var errorMessage: String?
    private(set) var next: URL?

    @ObservationIgnored private let loader: Loader

    init(loader: @escaping Loader) {
        self.loader = loader
    }

    func refresh(_ api: APIClient) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await loader(api)
            items = page.items
            next = page.next
            errorMessage = nil
            hasLoaded = true
        } catch is CancellationError {
            // Cancelled (e.g. the view went away): leave `hasLoaded` false so it loads again later.
            return
        } catch let error as URLError where error.code == .cancelled {
            return
        } catch {
            errorMessage = error.localizedDescription
            hasLoaded = true
        }
    }

    func loadMore(_ api: APIClient) async {
        guard let url = next, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let page: Page<Item> = try await api.page(url: url)
            let existing = Set(items.map(\.id))
            items.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            next = page.next
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func replace(_ item: Item) {
        if let index = items.firstIndex(where: { $0.id == item.id }) { items[index] = item }
    }

    func remove(id: Item.ID) {
        items.removeAll { $0.id == id }
    }
}

extension PagedListModel where Item == Status {
    /// Applies a changed status to every entry showing it (directly or as a boost).
    func apply(_ update: Status) {
        for index in items.indices where items[index].displayStatus.id == update.id {
            items[index] = items[index].updatingDisplay { $0 = update }
        }
    }
}
