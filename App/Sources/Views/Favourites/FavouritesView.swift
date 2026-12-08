import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import DesignSystem
import RadioBrowserKit
import Persistence
import FeedKit

/// Saved stations, the listener's categories, automatic smart groups, and recently played.
struct FavouritesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query(filter: #Predicate<SavedStation> { $0.isFavourite == true }, sort: \SavedStation.sortIndex) private var favourites: [SavedStation]
    @Query(sort: \StationCategory.sortIndex) private var categories: [StationCategory]
    @State private var page: Page = .favourites
    @State private var importing = false
    @State private var creatingCategory = false
    @State private var editingCategory: StationCategory?

    enum Page: Hashable { case favourites, categories, smart, recent }

    var body: some View {
        List {
            Section {
                PillPicker(selection: $page, options: [(.favourites, String(localized: "Saved")), (.categories, String(localized: "Categories")),
                                                      (.smart, String(localized: "Smart")), (.recent, String(localized: "Recent"))],
                           identifierPrefix: "fav-page")
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
            }
            switch page {
            case .favourites: favouritesSection
            case .categories: categoriesSection
            case .smart: smartSection
            case .recent: RecentSection()
            }
        }
        .listStyle(.plain)
        .skinBackdrop()
        .navigationTitle(Text("Favourites"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { importing = true } label: { Label("Import Stations…", systemImage: "square.and.arrow.down") }
                        .accessibilityIdentifier("import-stations")
                    ShareListMenu(title: String(localized: "Glass Radio Favourites"), stations: favourites.compactMap(\.station))
                    Button { creatingCategory = true } label: { Label("New Category", systemImage: "folder.badge.plus") }
                } label: { Label("More", systemImage: "ellipsis") }
                .accessibilityIdentifier("favourites-more")
            }
            #if os(iOS)
            if page == .favourites || page == .categories {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
            }
            #endif
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: PlaylistFormat.importTypes, allowsMultipleSelection: false) { result in
            importFile(result)
        }
        .sheet(isPresented: $creatingCategory) { CategoryEditor(category: nil) { _ in page = .categories } }
        .sheet(item: $editingCategory) { CategoryEditor(category: $0) }
    }

    // MARK: Pages

    @ViewBuilder private var favouritesSection: some View {
        if favourites.isEmpty {
            StateMessage(symbol: "heart", title: Text("No favourites yet"),
                         message: Text("Tap the heart on any station to keep it here, one tap from playing."),
                         actionTitle: Text("Discover stations")) { model.section = .discover }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
        } else {
            ForEach(favourites) { saved in
                if let station = saved.station {
                    StationRow(station: station)
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .swipeActions {
                            Button(role: .destructive) { unsave(station) } label: { Label("Remove", systemImage: "heart.slash") }
                        }
                }
            }
            .onMove { model.library.moveFavourites(fromOffsets: $0, toOffset: $1) }
        }
    }

    @ViewBuilder private var categoriesSection: some View {
        ForEach(categories) { category in
            NavigationLink(value: Route.category(category.categoryID)) {
                HStack(spacing: 12) {
                    IconTile(symbol: category.symbol, color: Color(hex: UInt32(category.colorHex)), size: 40)
                    VStack(alignment: .leading) {
                        Text(category.name).font(.headline)
                        Text("\(category.stations.count) stations").font(.subheadline).foregroundStyle(theme.secondaryText)
                    }
                }
                .frame(minHeight: 52)
            }
            .listRowBackground(theme.rowBackground)
            .accessibilityIdentifier("category-\(category.name)")
            .contextMenu {
                Button { editingCategory = category } label: { Label("Edit", systemImage: "pencil") }
                Button(role: .destructive) { delete(category) } label: { Label("Delete", systemImage: "trash") }
            }
            .swipeActions {
                Button(role: .destructive) { delete(category) } label: { Label("Delete", systemImage: "trash") }
                Button { editingCategory = category } label: { Label("Edit", systemImage: "pencil") }.tint(theme.accent)
            }
        }
        .onMove { model.library.moveCategories(fromOffsets: $0, toOffset: $1) }
        Button { creatingCategory = true } label: {
            Label("New Category", systemImage: "plus.circle.fill").font(.headline).frame(minHeight: 44)
        }
        .listRowBackground(Color.clear)
        .accessibilityIdentifier("new-category-row")
    }

    @ViewBuilder private var smartSection: some View {
        let groups = model.library.smartGroups()
        if groups.isEmpty {
            StateMessage(symbol: "sparkles", title: Text("Smart groups appear here"),
                         message: Text("Save a few stations and Glass Radio groups them by country, language and genre."))
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        ForEach(groups) { group in
            NavigationLink(value: Route.smartGroup(group)) {
                HStack(spacing: 12) {
                    IconTile(symbol: group.kind == .country ? "globe" : group.kind == .language ? "character.bubble" : "guitars",
                             color: Color(hex: placeholderHex(for: group.title)), size: 40)
                    VStack(alignment: .leading) {
                        Text(group.title).font(.headline)
                        Text("\(group.stations.count) stations").font(.subheadline).foregroundStyle(theme.secondaryText)
                    }
                }
                .frame(minHeight: 52)
            }
            .listRowBackground(theme.rowBackground)
        }
    }

    // MARK: Actions

    private func unsave(_ station: Station) {
        if let undo = model.library.unsave(station.id) {
            model.show(String(localized: "Removed from Favourites"), undo: undo)
        }
    }

    private func delete(_ category: StationCategory) {
        let undo = model.library.delete(category)
        model.show(String(localized: "Category deleted"), undo: undo)
    }

    private func importFile(_ result: Result<[URL], any Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let stations = try StationPlaylist.decode(data, fileExtension: url.pathExtension)
            let added = model.library.importStations(stations)
            model.show(String(localized: "Imported \(added) stations"), undo: nil)
            page = .favourites
        } catch {
            model.show(String(localized: "That file has no stations Glass Radio can read"), undo: nil)
        }
    }
}

/// Recently played inside Favourites, with Clear (and Undo).
private struct RecentSection: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \RecentPlay.playedAt, order: .reverse) private var plays: [RecentPlay]

    var body: some View {
        if plays.isEmpty {
            StateMessage(symbol: "clock", title: Text("Nothing played yet"), message: Text("Stations you play appear here."))
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
        } else {
            Button(role: .destructive) {
                if let undo = model.library.clearRecents() { model.show(String(localized: "Recently played cleared"), undo: undo) }
            } label: { Label("Clear Recently Played", systemImage: "trash").frame(minHeight: 44) }
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("clear-recents")
            ForEach(plays.compactMap(\.station)) { station in
                StationRow(station: station)
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
    }
}

/// One category: its stations in the listener's order.
struct CategoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query private var matches: [StationCategory]
    @State private var editing = false

    init(categoryID: UUID) {
        _matches = Query(filter: #Predicate<StationCategory> { $0.categoryID == categoryID })
    }

    var body: some View {
        if let category = matches.first {
            let stations = category.stations.compactMap(\.station)
            List {
                if stations.isEmpty {
                    StateMessage(symbol: category.symbol, title: Text("No stations in \(category.name)"),
                                 message: Text("Use “Add to category” on any station."))
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                ForEach(stations) { station in
                    StationRow(station: station)
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .swipeActions {
                            Button(role: .destructive) { model.library.remove(station.id, from: category) } label: {
                                Label("Remove from Category", systemImage: "folder.badge.minus")
                            }
                        }
                }
                .onMove { model.library.moveStations(in: category, fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.plain)
            .skinBackdrop()
            .navigationTitle(category.name)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    ShareListMenu(title: category.name, stations: stations)
                    Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
                }
            }
            .sheet(isPresented: $editing) { CategoryEditor(category: category) }
        } else {
            StateMessage(symbol: "folder", title: Text("This category was deleted"))
                .skinBackdrop()
        }
    }
}

/// Create or edit a category: name, symbol and colour.
struct CategoryEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    let category: StationCategory?
    var onCreate: ((StationCategory) -> Void)?

    @State private var name = ""
    @State private var symbol = "folder.fill"
    @State private var color: UInt32 = Theme.categoryPalette[0]

    static let symbols = ["folder.fill", "sunrise.fill", "moon.stars.fill", "music.note", "guitars.fill", "newspaper.fill",
                          "car.fill", "figure.run", "cup.and.saucer.fill", "heart.fill", "star.fill", "globe.europe.africa.fill",
                          "sailboat.fill", "sun.max.fill", "headphones", "mic.fill"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        IconTile(symbol: symbol, color: Color(hex: color), size: 52)
                        TextField("Name", text: $name, prompt: Text("For example, Morning"))
                            .font(.title3.weight(.semibold))
                            .accessibilityIdentifier("category-name")
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(theme.rowBackground)
                Section("Symbol") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
                        ForEach(Self.symbols, id: \.self) { s in
                            Button { symbol = s } label: {
                                Image(systemName: s).font(.title3)
                                    .frame(width: 44, height: 44)
                                    .background(symbol == s ? theme.accent.opacity(0.3) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(s.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: ".", with: " ")))
                            .accessibilityAddTraits(symbol == s ? .isSelected : [])
                        }
                    }
                }
                .listRowBackground(theme.rowBackground)
                Section("Colour") {
                    HStack(spacing: 10) {
                        ForEach(Theme.categoryPalette, id: \.self) { c in
                            Button { color = c } label: {
                                Circle().fill(Color(hex: c)).frame(width: 34, height: 34)
                                    .overlay(Circle().strokeBorder(theme.primaryText, lineWidth: color == c ? 3 : 0))
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Colour \((Theme.categoryPalette.firstIndex(of: c) ?? 0) + 1)"))
                            .accessibilityAddTraits(color == c ? .isSelected : [])
                        }
                    }
                }
                .listRowBackground(theme.rowBackground)
            }
            .formStyle(.grouped)
            .skinBackdrop()
            .navigationTitle(category == nil ? Text("New Category") : Text("Edit Category"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("category-save")
                }
            }
            .onAppear {
                if let category {
                    name = category.name; symbol = category.symbol; color = UInt32(category.colorHex)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 460)
        #endif
    }

    private func save() {
        if let category {
            model.library.update(category, name: name, symbol: symbol, colorHex: Int(color))
        } else {
            let created = model.library.createCategory(name: name, symbol: symbol, colorHex: Int(color))
            onCreate?(created)
        }
        model.saveFeedback += 1
        dismiss()
    }
}

#Preview("Favourites") {
    let model = AppModel(inMemory: true)
    model.library.save(Station(id: "1", name: "Kyma 98.4", streamURL: URL(string: "https://example.com/1")!, countryCode: "GR"))
    model.library.save(Station(id: "2", name: "Onda Azul", streamURL: URL(string: "https://example.com/2")!, countryCode: "MX"))
    return NavigationStack { FavouritesView() }.environment(model).modelContainer(model.container).skinned(.aegean)
}
