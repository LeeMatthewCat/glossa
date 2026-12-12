import AppKit
import SwiftUI
import ReadingCore

/// 讀取並快取專案單一來源的平面分層向量圖標（無液態玻璃特效）。
@MainActor
enum OnboardingFlatIconAssetLoader {
    private static var cache: [String: NSImage] = [:]

    static let requiredLayerNames: [String] = [
        "book-cover",
        "book-pages-light",
        "book-pages-dark",
        "marks-lines",
        "marks-highlights-color",
        "marks-aa-light",
        "marks-aa-bright"
    ]

    static func image(named name: String) -> NSImage? {
        if let cached = cache[name] {
            return cached
        }
        guard let url = resolveURL(named: name),
              let image = NSImage(contentsOf: url) else {
            return nil
        }
        cache[name] = image
        return image
    }

    static func resolveURL(named name: String) -> URL? {
        let fm = FileManager.default

        // 1. 獨立展示 App 打包後的 Contents/Resources/OnboardingIcons/
        if let bundled = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "OnboardingIcons"),
           fm.fileExists(atPath: bundled.path) {
            return bundled
        }

        // 2. 直接放在 Bundle Resources 根層
        if let bundledRoot = Bundle.main.url(forResource: name, withExtension: "svg"),
           fm.fileExists(atPath: bundledRoot.path) {
            return bundledRoot
        }

        // 3. 開發期：從目前工作目錄尋找單一來源 Resources/AppIconSource/
        let cwdCandidate = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("Resources/AppIconSource/\(name).svg")
        if fm.fileExists(atPath: cwdCandidate.path) {
            return cwdCandidate
        }

        // 4. 開發期：從可執行檔或原始檔路徑往上尋找專案根目錄
        var candidates: [URL] = []
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            candidates.append(execDir)
        }
        candidates.append(URL(fileURLWithPath: #filePath).deletingLastPathComponent())

        for start in candidates {
            var current = start
            for _ in 0..<8 {
                let target = current.appendingPathComponent("Resources/AppIconSource/\(name).svg")
                if fm.fileExists(atPath: target.path) {
                    return target
                }
                let parent = current.deletingLastPathComponent()
                if parent.path == current.path { break }
                current = parent
            }
        }

        return nil
    }
}

/// Glossa 平面分層向量圖標（保留溫潤平面書房美學，不套用液態玻璃材質）。
struct OnboardingFlatIconView: View {
    let theme: AppTheme
    let size: CGFloat
    var showSquircleTile: Bool = true

    private var isDark: Bool { theme == .dark }
    private var cornerRadius: CGFloat { size * (28.0 / 124.0) }

    private var squircleGradient: LinearGradient {
        switch theme {
        case .paper:
            return LinearGradient(
                colors: [Color(red: 0.961, green: 0.941, blue: 0.902), Color(red: 0.925, green: 0.894, blue: 0.835)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .light:
            return LinearGradient(
                colors: [Color(red: 0.973, green: 0.965, blue: 0.949), Color(red: 0.937, green: 0.925, blue: 0.898)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .dark:
            return LinearGradient(
                colors: [Color(red: 0.153, green: 0.141, blue: 0.129), Color(red: 0.110, green: 0.102, blue: 0.094)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    var body: some View {
        ZStack {
            if showSquircleTile {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(squircleGradient)
            }

            layeredBookArtwork
                .padding(showSquircleTile ? size * 0.04 : 0)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: showSquircleTile ? cornerRadius : 0, style: .continuous))
        .overlay {
            if showSquircleTile {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        isDark ? Color.white.opacity(0.11) : Color(red: 0.141, green: 0.122, blue: 0.106).opacity(0.10),
                        lineWidth: 1
                    )
            }
        }
    }

    @ViewBuilder
    private var layeredBookArtwork: some View {
        let layers: [String] = [
            "book-cover",
            isDark ? "book-pages-dark" : "book-pages-light",
            "marks-lines",
            "marks-highlights-color",
            isDark ? "marks-aa-bright" : "marks-aa-light"
        ]

        if OnboardingFlatIconAssetLoader.image(named: "book-cover") != nil {
            ZStack {
                ForEach(layers, id: \.self) { name in
                    if let nsImage = OnboardingFlatIconAssetLoader.image(named: name) {
                        Image(nsImage: nsImage)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                    }
                }
            }
        } else {
            // 極端環境缺少 SVG 時的優雅純向量備援
            Image(systemName: "book.pages.fill")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(ThemePalette.forTheme(theme).accent)
                .padding(size * 0.22)
        }
    }
}
