import SwiftUI
import SwiftData
import DesignSystem
import RadioBrowserKit
import Persistence

/// Favourites, then each of the listener's categories as a shelf. Categories are made and arranged on iPhone, iPad
/// or Mac and arrive here through iCloud sync; on TV they are for listening.
struct TVFavouritesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query(filter: #Predicate<SavedStation> { $0.isFavourite == true }, sort: \SavedStation.sortIndex) private var favourites: [SavedStation]
    @Query(sort: \StationCategory.sortIndex) private var categories: [StationCategory]

    var body: some View {
        TVScreen {
            if favourites.isEmpty {
                StateMessage(symbol: "heart", title: Text("No favourites yet"),
                             message: model.settings.cloudSync
                                ? Text("Press and hold a station to save it. Favourites from your iPhone, iPad and Mac appear here too.")
                                : Text("Press and hold a station to save it. Turn on iCloud sync in Settings to bring your favourites from your other devices."))
                    .padding(.top, 80)
            } else {
                Text("Favourites").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                StationGrid(stations: favourites.compactMap(\.station))
                    .focusSection()
                ForEach(categories) { category in
                    let stations = category.stations.compactMap(\.station)
                    if !stations.isEmpty {
                        StationShelf(title: Text(category.name), stations: stations, seeAll: .category(category.categoryID))
                    }
                }
            }
        }
    }
}

/// One category's stations.
struct TVCategoryView: View {
    let categoryID: UUID
    @Query private var categories: [StationCategory]

    init(categoryID: UUID) {
        self.categoryID = categoryID
        _categories = Query(filter: #Predicate<StationCategory> { $0.categoryID == categoryID })
    }

    var body: some View {
        TVScreen {
            if let category = categories.first {
                HStack(spacing: 20) {
                    IconTile(symbol: category.symbol, color: Color(hex: UInt32(category.colorHex)), size: 56)
                    Text(category.name).font(.title2.weight(.bold))
                }
                StationGrid(stations: category.stations.compactMap(\.station))
            } else {
                StateMessage(symbol: "folder", title: Text("This category was removed"))
            }
        }
    }
}
