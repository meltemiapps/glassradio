import SwiftUI
import DesignSystem

/// Shown the first time the listener asks to record: what recording is, who does it, and what is sent. Nothing leaves
/// the device until they turn it on here.
struct RecordingIntroView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    /// Called after the listener turns recording on.
    var onTurnedOn: () -> Void = {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "record.circle").font(.system(size: 48)).foregroundStyle(theme.accent)
                        .accessibilityHidden(true)
                    Text("Record radio in the cloud").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                    Text("Record a show now, at a time you choose, or every week. Recording happens on AsBroadcast's servers, so your phone can be off. Recordings are kept for 30 days.")
                    point("clock", Text("Recording uses minutes. Buy them in packs; there's no subscription."))
                    point("person.crop.circle.badge.questionmark",
                          Text("No account. Glass Radio signs you in with an anonymous code from the App Store, so your recordings and minutes follow your Apple Account. AsBroadcast never learns your name or email."))
                    point("antenna.radiowaves.left.and.right",
                          Text("AsBroadcast receives the station's name and stream address, the times you choose, and your purchases of minutes."))
                    point("hand.raised", Text("Nothing is sent until you turn this on. You can erase everything and turn it off in Settings."))
                    Button { if let url = URL(string: "https://meltemiapps.co.uk/glassradio/privacy/") { openURL(url) } } label: {
                        Label("Privacy policy", systemImage: "arrow.up.right")
                    }
                    .font(.subheadline)
                }
                .padding()
                .frame(maxWidth: 620, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button {
                        model.recording.turnOn()
                        dismiss()
                        onTurnedOn()
                    } label: {
                        Text("Turn On Recording").frame(maxWidth: .infinity)
                    }
                    .prominentButton()
                    .accessibilityIdentifier("recording-turn-on")
                    Button("Not Now") { dismiss() }
                        .accessibilityIdentifier("recording-not-now")
                }
                .padding()
                .background(.bar)
            }
            .skinBackdrop()
            .navigationTitle(Text("Recording"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }

    private func point(_ symbol: String, _ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(theme.accent).frame(width: 26).accessibilityHidden(true)
            text.foregroundStyle(theme.primaryText).fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    let model = AppModel.preview()
    return RecordingIntroView().environment(model).modelContainer(model.container).skinned(.aegean)
}
