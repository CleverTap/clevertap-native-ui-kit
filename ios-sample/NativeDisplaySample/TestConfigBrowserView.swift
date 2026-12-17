import SwiftUI
import CleverTapNativeDisplay

// MARK: - Main View

/// Test Configuration Browser - Sequential navigation through all test JSON configs
struct TestConfigBrowserView: View {
    @State private var testFiles: [String] = []
    @State private var currentIndex: Int = 0
    @State private var config: ResolvedConfig? = nil
    @State private var errorMessage: String? = nil
    @State private var isLoading: Bool = false

    private var isUITest: Bool {
        ProcessInfo.processInfo.environment["XCUITEST"] == "1"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Title bar
            titleBar
            Divider()

            // Navigation row with prev/next
            navRow
            Divider()

            // Scrollable chip strip
            chipStrip
            Divider()

            // Rendered content area
            contentArea
        }
        .onAppear {
            testFiles = discoverTestFiles()
            if !testFiles.isEmpty {
                loadConfig()
            }
        }
    }

    // MARK: - Title Bar

    private var titleBar: some View {
        HStack {
            Text("Test Browser")
                .font(.headline)
            Spacer()
            if !testFiles.isEmpty {
                Text("\(String(format: "%03d", currentIndex + 1)) / \(testFiles.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(UIColor.systemBackground))
    }

    // MARK: - Navigation Row

    private var navRow: some View {
        HStack(spacing: 0) {
            Button(action: goToPrev) {
                Image(systemName: "chevron.left")
                    .imageScale(.medium)
                    .frame(width: 44, height: 44)
            }
            .disabled(testFiles.isEmpty)

            Text(testFiles.isEmpty ? "" : testFiles[currentIndex])
                .font(.system(size: 13))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)

            Button(action: goToNext) {
                Image(systemName: "chevron.right")
                    .imageScale(.medium)
                    .frame(width: 44, height: 44)
            }
            .disabled(testFiles.isEmpty)
            .accessibilityIdentifier("nav-next")
        }
        .background(Color(UIColor.secondarySystemBackground))
    }

    // MARK: - Chip Strip

    private var chipStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(testFiles.indices, id: \.self) { i in
                        let label = extractNumber(from: testFiles[i])
                        let isSelected = i == currentIndex
                        Button(action: { jumpTo(i) }) {
                            Text(label)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular, design: .monospaced))
                                .foregroundColor(isSelected ? .white : .primary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(isSelected ? Color.blue : Color(UIColor.tertiarySystemBackground))
                                .cornerRadius(4)
                        }
                        .buttonStyle(PlainButtonStyle())
                        .id(i)
                        .accessibilityIdentifier("chip-\(testFiles[i])")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .onChange(of: currentIndex) { newIndex in
                withAnimation {
                    proxy.scrollTo(max(0, newIndex - 4), anchor: .leading)
                }
            }
        }
    }

    // MARK: - Content Area

    private var contentArea: some View {
        ZStack {
            Color(UIColor.systemGroupedBackground)

            if isLoading {
                ProgressView()
                    .scaleEffect(1.5)
            } else if let errorMessage = errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 40))
                        .foregroundColor(.red)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                .accessibilityIdentifier("content-settled")
            } else if let config = config {
                GeometryReader { geometry in
                    ScrollView {
                        NativeDisplayView(config: config)
                            .environment(\.nativeDisplayParentSize, CGSize(
                                width: geometry.size.width - (isUITest ? 0 : 32),
                                height: geometry.size.height
                            ))
                            .padding(isUITest ? 0 : 16)
                            .accessibilityIdentifier("native-display-view")
                    }
                }
                .accessibilityIdentifier("content-settled")
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 40))
                        .foregroundColor(.gray)
                    Text("No test files found in bundle")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("content-area")
    }

    // MARK: - Navigation

    private func goToPrev() {
        guard !testFiles.isEmpty else { return }
        currentIndex = currentIndex == 0 ? testFiles.count - 1 : currentIndex - 1
        loadConfig()
    }

    private func goToNext() {
        guard !testFiles.isEmpty else { return }
        currentIndex = currentIndex == testFiles.count - 1 ? 0 : currentIndex + 1
        loadConfig()
    }

    private func jumpTo(_ index: Int) {
        guard index >= 0, index < testFiles.count else { return }
        currentIndex = index
        loadConfig()
    }

    private func loadConfig() {
        guard !testFiles.isEmpty else { return }
        let filename = testFiles[currentIndex]
        isLoading = true
        errorMessage = nil
        config = nil

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if let loadedConfig = JsonLoader.loadTestConfig(filename: filename) {
                self.config = loadedConfig
            } else {
                self.errorMessage = "Failed to load: \(filename).json"
            }
            self.isLoading = false
        }
    }

    // MARK: - Helpers

    /// Curated carousel QA configs, pinned to the TOP of the browser in this exact order.
    /// These are the gallery/carousel showcase configs (free_flow galleries) and intentionally
    /// replace the legacy `test-*gallery*` fixtures that were removed from the bundle.
    private static let carouselConfigs: [String] = [
        "carousel-01-rounded-polished",
        "carousel-02-squared-corners",
        "carousel-03-mixed-sizes",
        "carousel-04-snap-start",
        "carousel-05-snap-end",
        "carousel-06-chrome-arrows-loop",
        "carousel-07-vertical",
        "carousel-08-hero-edge-to-edge",
        "carousel-09-image-background",
        "carousel-10-edge-duplicate-ids",
        "carousel-11-edge-empty",
        "carousel-12-tall-cards",
        "carousel-13-tall-fullwidth",
        "carousel-14-freeflow-nodots",
        "carousel-15-banners",
        "carousel-16-banners-fullwidth",
        "carousel-17-banners-nodots",
    ]

    /// Discover all config files to show in the browser.
    ///
    /// Ordering: the curated carousel configs come first (in `carouselConfigs` order),
    /// followed by the dynamically-discovered `test-NNN-*.json` fixtures (sorted).
    ///
    /// Searches two locations and merges results (deduplicating by filename):
    ///   1. `<bundle>/TestConfigs/` — the standard folder group used by the Xcode project
    ///   2. `<bundle root>/` — fallback for configs added directly at the bundle root
    private func discoverTestFiles() -> [String] {
        guard let resourcePath = Bundle.main.resourcePath else { return [] }
        let fileManager = FileManager.default
        var seen = Set<String>()
        var testResults: [String] = []
        var present = Set<String>()

        // Helper: collect matching filenames from a directory path
        func collect(from directoryPath: String) {
            guard let files = try? fileManager.contentsOfDirectory(atPath: directoryPath) else { return }
            for file in files where file.hasSuffix(".json") {
                let name = (file as NSString).deletingPathExtension
                present.insert(name)
                if file.hasPrefix("test-"), seen.insert(name).inserted {
                    testResults.append(name)
                }
            }
        }

        // 1. TestConfigs subfolder (primary location)
        collect(from: (resourcePath as NSString).appendingPathComponent("TestConfigs"))

        // 2. Bundle root (fallback for configs added directly at the bundle root)
        collect(from: resourcePath)

        // Carousel configs pinned at the top (only those actually bundled), then sorted test fixtures.
        let carousel = Self.carouselConfigs.filter { present.contains($0) }
        return carousel + testResults.sorted()
    }

    /// Extract the numeric portion from a filename like "test-121-some-description" -> "121"
    private func extractNumber(from filename: String) -> String {
        let parts = filename.split(separator: "-")
        guard parts.count >= 2 else { return "???" }
        return String(parts[1])
    }
}

// MARK: - Preview

struct TestConfigBrowserView_Previews: PreviewProvider {
    static var previews: some View {
        TestConfigBrowserView()
    }
}
