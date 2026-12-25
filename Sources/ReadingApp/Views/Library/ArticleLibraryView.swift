import SwiftUI
import ReadingCore

struct ArticleLibraryView: View {
    @Bindable var appState: AppState

    @State private var pendingDeleteArticle: Article? = nil

    private var palette: ThemePalette { appState.palette }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                headerRow
                    .padding(.bottom, 24)

                if appState.articles.isEmpty {
                    emptyStateView
                } else {
                    articleListView
                }
            }
            .frame(maxWidth: 1040, alignment: .leading)
            .padding(.horizontal, 44)
            .padding(.top, 34)
            .padding(.bottom, 96)
            .frame(maxWidth: .infinity)
        }
        .background(palette.bgCanvas)
        .sheet(isPresented: $appState.isShowingImportArticleSheet) {
            AddArticleSheet(appState: appState)
        }
        .alert(
            "確定要刪除這篇文章嗎？",
            isPresented: Binding(
                get: { pendingDeleteArticle != nil },
                set: { if !$0 { pendingDeleteArticle = nil } }
            ),
            presenting: pendingDeleteArticle
        ) { article in
            Button("刪除", role: .destructive) {
                deleteArticle(article)
            }
            Button("取消", role: .cancel) {
                pendingDeleteArticle = nil
            }
        } message: { article in
            Text("「\(article.title)」與其整句翻譯快取將會被永久移除，已收藏的單字不會受到影響。")
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            if appState.sidebarCollapsed {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        appState.sidebarCollapsed = false
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 32, height: 32)
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .help("展開側邊欄")
            }

            Text("文章庫")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(palette.inkPrimary)

            Spacer()

            Button {
                appState.isShowingImportArticleSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                    Text("新增文章")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.text")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(palette.inkMuted)
                .padding(.bottom, 2)

            Text("還沒有任何文章")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(palette.inkPrimary)

            Text("貼上你想精讀的英文文章，即可逐句聚焦、離線查詞與整句翻譯。")
                .font(.system(size: 14))
                .foregroundStyle(palette.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            HStack(spacing: 10) {
                Button {
                    appState.isShowingImportArticleSheet = true
                } label: {
                    Text("＋ 新增文章")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)

                Button {
                    importSampleArticle()
                } label: {
                    Text("載入範例文章")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
        .padding(.horizontal, 24)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private var articleListView: some View {
        LazyVStack(spacing: 0) {
            Divider()
                .overlay(palette.borderHairline)

            ForEach(appState.articles) { article in
                articleRow(article)
                Divider()
                    .overlay(palette.borderHairline)
            }
        }
    }

    private func articleRow(_ article: Article) -> some View {
        ArticleLibraryRowView(
            article: article,
            dateText: Self.dateFormatter.string(from: article.createdAt),
            palette: palette,
            onOpen: { appState.openArticle(id: article.id) },
            onDelete: { pendingDeleteArticle = article }
        )
    }

    private func deleteArticle(_ article: Article) {
        do {
            try appState.service.deleteArticle(id: article.id)
            pendingDeleteArticle = nil
            appState.reloadAll()
            appState.showSidebarToast(
                badge: .success,
                title: "已刪除文章",
                description: "已從文章庫移除「\(article.title)」。",
                duration: .short
            )
        } catch {
            appState.showSidebarToast(
                badge: .error,
                title: "刪除文章失敗",
                description: error.localizedDescription,
                duration: .long
            )
        }
    }

    private func importSampleArticle() {
        do {
            let article = try appState.service.importArticle(
                title: AddArticleSheet.sampleArticleTitle,
                rawBody: AddArticleSheet.sampleArticleBody
            )
            appState.reloadAll()
            appState.openArticle(id: article.id, focusIndex: 0)
        } catch {
            appState.showSidebarToast(
                badge: .error,
                title: "載入範例文章失敗",
                description: "無法建立範例文章，請稍後再試。",
                duration: .long
            )
        }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()
}

private struct ArticleLibraryRowView: View {
    let article: Article
    let dateText: String
    let palette: ThemePalette
    let onOpen: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 7) {
                Text(article.title)
                    .font(.system(size: 20, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(2)

                Text(article.previewText)
                    .font(.system(size: 14.5))
                    .foregroundStyle(palette.inkSecondary)
                    .lineSpacing(3)
                    .lineLimit(2)

                HStack(spacing: 14) {
                    Text(dateText)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                        .monospacedDigit()

                    Text("共 \(article.sentenceCount) 句")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                        .monospacedDigit()

                    HStack(spacing: 8) {
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(palette.borderHairline)
                                .frame(width: 76, height: 4)
                            Capsule()
                                .fill(palette.accent)
                                .frame(width: max(0, min(76, 76 * CGFloat(article.progressPercent) / 100.0)), height: 4)
                        }
                        Text("\(article.progressPercent)%")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.inkMuted)
                            .monospacedDigit()
                    }
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
                    .frame(width: 32, height: 32)
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .opacity(isHovered ? 1 : 0)
            .help("刪除文章")
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 14)
        .background(isHovered ? palette.bgHover : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(perform: onOpen)
    }
}
