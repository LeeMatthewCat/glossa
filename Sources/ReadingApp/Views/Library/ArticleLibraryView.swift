import SwiftUI
import ReadingCore

struct ArticleLibraryView: View {
    @Bindable var appState: AppState

    @State private var pendingDeleteArticle: Article? = nil
    @Environment(\.interfaceScale) private var uiScale

    private var palette: ThemePalette { appState.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                headerRow
                    .padding(.bottom, s.pt(24))

                if appState.articles.isEmpty {
                    emptyStateView
                } else {
                    articleListView
                }
            }
            .frame(maxWidth: s.pt(1040), alignment: .leading)
            .padding(.horizontal, s.pt(44))
            .padding(.top, s.pt(34))
            .padding(.bottom, s.pt(96))
            .frame(maxWidth: .infinity)
        }
        .background(palette.bgCanvas)
        .sheet(isPresented: $appState.isShowingImportArticleSheet) {
            AddArticleSheet(appState: appState)
                .environment(\.interfaceScale, uiScale)
        }
        .glossaConfirmModal(
            isPresented: pendingDeleteArticle != nil,
            spec: Self.deleteConfirmationSpec(for: pendingDeleteArticle),
            palette: palette,
            onCancel: { pendingDeleteArticle = nil },
            onConfirm: {
                if let article = pendingDeleteArticle {
                    deleteArticle(article)
                }
            }
        )
    }

    // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item10DeleteModal
    static func deleteConfirmationSpec(for article: Article?) -> GlossaConfirmModalSpec {
        GlossaConfirmModalSpec(
            title: "確定要刪除這篇文章嗎？",
            message: "「\(article?.title ?? "")」與其整句翻譯快取將會被永久移除，已收藏的單字不會受到影響。",
            confirmTitle: "刪除文章",
            role: .destructive
        )
    }

    private var headerRow: some View {
        HStack(spacing: s.pt(12)) {
            if appState.sidebarCollapsed {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        appState.sidebarCollapsed = false
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(s.icon(15, weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: s.pt(32), height: s.pt(32))
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7)))
                }
                .buttonStyle(.plain)
                .help("展開側邊欄")
            }

            Text("文章庫")
                .font(s.font(26, weight: .bold))
                .foregroundStyle(palette.inkPrimary)

            Spacer()

            Button {
                appState.isShowingImportArticleSheet = true
            } label: {
                HStack(spacing: s.pt(6)) {
                    Image(systemName: "plus")
                        .font(s.icon(13, weight: .semibold))
                    Text("新增文章")
                        .font(s.font(14, weight: .semibold))
                }
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, s.pt(14))
                .padding(.vertical, s.pt(8))
                .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8)))
            }
            .buttonStyle(.plain)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: s.pt(14)) {
            Image(systemName: "doc.text")
                .font(s.icon(32, weight: .light))
                .foregroundStyle(palette.inkMuted)
                .padding(.bottom, s.pt(2))

            Text("還沒有任何文章")
                .font(s.font(17, weight: .semibold))
                .foregroundStyle(palette.inkPrimary)

            Text("貼上你想精讀的英文文章，即可逐句聚焦、離線查詞與整句翻譯。")
                .font(s.font(14))
                .foregroundStyle(palette.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: s.pt(380))

            HStack(spacing: s.pt(10)) {
                Button {
                    appState.isShowingImportArticleSheet = true
                } label: {
                    Text("＋ 新增文章")
                        .font(s.font(14, weight: .semibold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, s.pt(16))
                        .padding(.vertical, s.pt(8))
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8)))
                }
                .buttonStyle(.plain)

                Button {
                    importSampleArticle()
                } label: {
                    Text("載入範例文章")
                        .font(s.font(14, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, s.pt(14))
                        .padding(.vertical, s.pt(8))
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8)))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(8))
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.top, s.pt(6))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, s.pt(64))
        .padding(.horizontal, s.pt(24))
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(14)))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(14))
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
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        let barWidth = s.pt(76)
        HStack(alignment: .top, spacing: s.pt(20)) {
            VStack(alignment: .leading, spacing: s.pt(7)) {
                Text(article.title)
                    .font(s.font(20, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(2)

                Text(article.previewText)
                    .font(s.font(14.5))
                    .foregroundStyle(palette.inkSecondary)
                    .lineSpacing(s.pt(3))
                    .lineLimit(2)

                HStack(spacing: s.pt(14)) {
                    Text(dateText)
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .monospacedDigit()

                    Text("共 \(article.sentenceCount) 句")
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .monospacedDigit()

                    HStack(spacing: s.pt(8)) {
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(palette.borderHairline)
                                .frame(width: barWidth, height: s.pt(4))
                            Capsule()
                                .fill(palette.accent)
                                .frame(width: max(0, min(barWidth, barWidth * CGFloat(article.progressPercent) / 100.0)), height: s.pt(4))
                        }
                        Text("\(article.progressPercent)%")
                            .font(s.font(12.5, weight: .medium))
                            .foregroundStyle(palette.inkMuted)
                            .monospacedDigit()
                    }
                }
                .padding(.top, s.pt(4))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item10DeleteHover
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(s.icon(14, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: s.pt(32), height: s.pt(32))
                    .background(
                        palette.bgActive,
                        in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
            }
            .buttonStyle(.plain)
            .pointingHandHover()
            .opacity(isHovered ? 1 : 0)
            .allowsHitTesting(isHovered)
            .help("刪除文章")
        }
        .padding(.vertical, s.pt(18))
        .padding(.horizontal, s.pt(14))
        .background(isHovered ? palette.bgHover : Color.clear, in: RoundedRectangle(cornerRadius: s.pt(10)))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(perform: onOpen)
    }
}
