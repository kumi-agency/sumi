import StoreKit
import SumiReaderKit
import SwiftUI

/// What SumiApp Pro adds, and the button to buy it. A window on the Mac and
/// a sheet on iPhone and iPad.
struct ProView: View {
    @ObservedObject var store: ProStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("SumiApp Pro")
                        .font(.largeTitle.bold())
                    Text("Reading stays free. Pro adds more for people who read a lot.")
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 14) {
                    ForEach(ProFeature.allCases) { feature in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: feature.systemImage)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(feature.title).font(.headline)
                                Text(feature.detail)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }

                purchaseSection
            }
            .padding(24)
            .frame(maxWidth: 520, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task { await store.loadProduct() }
    }

    @ViewBuilder
    private var purchaseSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch store.status {
            case .purchased:
                statusText("Pro is unlocked. Thank you for supporting SumiApp.")
            case .unlockedByBuild:
                statusText("Pro is unlocked in this build.")
            case .locked:
                buyButton
                Text("One purchase, no subscription. It unlocks Pro on your Mac, iPhone and iPad with the same Apple Account.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Restore Purchases") {
                    Task { await store.restore() }
                }
                .disabled(store.phase == .purchasing || store.phase == .loading)
                .accessibilityIdentifier("proRestore")
            }

            switch store.phase {
            case .pending:
                Text("The purchase is waiting for approval. Pro unlocks once it is approved.")
                    .font(.callout)
                    .accessibilityIdentifier("proMessage")
            case .failed(let message):
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("proMessage")
            case .idle, .loading, .purchasing:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var buyButton: some View {
        if let product = store.product {
            Button {
                Task { await store.purchase() }
            } label: {
                Text("Buy for \(product.displayPrice)")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(store.phase == .purchasing)
            .accessibilityIdentifier("proBuy")
        } else if store.phase == .loading {
            ProgressView()
                .frame(maxWidth: .infinity)
        } else {
            Button("Try Again") {
                Task { await store.loadProduct() }
            }
            .accessibilityIdentifier("proRetry")
        }
    }

    private func statusText(_ text: String) -> some View {
        Label(text, systemImage: "checkmark.seal.fill")
            .font(.headline)
            .foregroundStyle(.green)
            .accessibilityIdentifier("proStatus")
    }
}
