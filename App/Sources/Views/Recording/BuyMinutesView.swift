import SwiftUI
import StoreKit
import DesignSystem

/// Minute packs from the App Store. Each purchase is sent to AsBroadcast, which checks it with Apple and adds the minutes.
struct BuyMinutesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @Environment(\.purchase) private var purchase
    @State private var buying: String?

    var body: some View {
        let service = model.recording
        NavigationStack {
            Form {
                Section {
                    if service.products.isEmpty {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    ForEach(service.products, id: \.id) { product in
                        let hours = MinutePack(rawValue: product.id)?.hours ?? 0
                        Button { Task { await buy(product) } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(hours) hours of recording").font(.headline).foregroundStyle(theme.primaryText)
                                    Text(product.description).font(.caption).foregroundStyle(theme.secondaryText)
                                }
                                Spacer()
                                if buying == product.id { ProgressView() } else {
                                    Text(product.displayPrice).font(.headline.monospacedDigit()).foregroundStyle(theme.accent)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(buying != nil)
                        .accessibilityIdentifier("buy-\(hours)h")
                    }
                } header: {
                    if let left = service.balance?.remainingMinutes {
                        Text("Minutes left: \(RecordSheet.length(Int(left)))")
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("One-off purchases, no subscription. Minutes don't expire. A recording only uses minutes while it records.")
                        if let note = service.purchaseNote { Text(note).foregroundStyle(theme.accent) }
                        if let problem = service.problem { Text(problem).foregroundStyle(theme.danger) }
                    }
                }
                .listRowBackground(theme.rowBackground)
            }
            .formStyle(.grouped)
            .skinBackdrop()
            .navigationTitle(Text("Buy Minutes"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                service.problem = nil
                await service.loadProducts()
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
    }

    private func buy(_ product: Product) async {
        buying = product.id
        defer { buying = nil }
        guard let options = await model.recording.purchaseOptions() else { return }
        do {
            let result = try await purchase(product, options: options)
            await model.recording.handle(result)
        } catch {
            model.recording.problem = String(localized: "The App Store couldn't complete the purchase. Please try again.")
        }
    }
}

#Preview {
    let model = AppModel.preview()
    return BuyMinutesView().environment(model).modelContainer(model.container).skinned(.aegean)
}
