import SwiftUI
import CleverTapNativeDisplay

/// Free-flow Carousel Parity Demo (SDK-6462 / W8)
///
/// Renders the canonical, cross-platform `carousel_parity.json` config through
/// `NativeDisplayView`. The config is byte-identical across Android, iOS, Flutter
/// and RN samples so the dashboard-style `free_flow` carousel can be diffed for
/// visual parity. The rendered gallery carries the
/// `parity-carousel-demo` accessibility identifier for automated screenshots.
struct FreeFlowCarouselParityView: View {
    @State private var config: ResolvedConfig?
    @State private var errorMessage: String?
    @State private var isLoading = true

    var body: some View {
        Group {
            if isLoading {
                VStack {
                    ProgressView()
                    Text("Loading...")
                        .foregroundColor(.gray)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = errorMessage {
                ErrorView(message: error) {
                    loadConfig()
                }
            } else if let config = config {
                GeometryReader { geometry in
                    ZStack {
                        Color(hex: "#F5F5F5")
                            .edgesIgnoringSafeArea(.all)

                        ScrollView {
                            NativeDisplayView(config: config)
                                .environment(\.nativeDisplayParentSize, CGSize(
                                    width: geometry.size.width - 32,
                                    height: geometry.size.height
                                ))
                                .frame(maxWidth: .infinity)
                                .padding(16)
                                .accessibilityIdentifier("parity-carousel-demo")
                        }
                    }
                }
            }
        }
        .navigationTitle("🎠 Carousel Parity")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            loadConfig()
        }
    }

    private func loadConfig() {
        isLoading = true
        errorMessage = nil

        guard let url = Bundle.main.url(forResource: "carousel_parity", withExtension: "json") else {
            errorMessage = "Could not find carousel_parity.json in bundle"
            isLoading = false
            return
        }

        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            config = try decoder.decode(ResolvedConfig.self, from: data)
            errorMessage = nil
            print("✅ Loaded carousel_parity.json (\(data.count) bytes)")
        } catch {
            errorMessage = "Failed to decode JSON:\n\n\(error.localizedDescription)"
            print("❌ Decode error: \(error)")
        }

        isLoading = false
    }
}

#Preview {
    NavigationView {
        FreeFlowCarouselParityView()
    }
}
