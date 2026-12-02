import SwiftUI

struct DownloadedThemeStoreView: View {
    @ObservedObject var store: DownloadedThemeStore
    @State private var pendingDeletion: DownloadedThemeStore.Installed?
    let selectedID: String?
    let select: (String) -> Void
    let didInstall: (String) -> Void
    let didDelete: (String) -> Void

    private var installed: [DownloadedThemeStore.Installed] {
        store.installed.values.sorted { $0.bundle.title.localizedStandardCompare($1.bundle.title) == .orderedAscending }
    }

    var body: some View {
        List {
            if let status = store.status {
                Text(status).font(.footnote).foregroundStyle(.secondary)
            }
            if !installed.isEmpty {
                Section("已安装") {
                    ForEach(installed) { item in
                        installedRow(item)
                    }
                }
            }
            let available = store.entries.filter { store.installed[$0.id] == nil }
            if !available.isEmpty {
                Section("可下载") {
                    ForEach(available) { entry in
                        HStack(spacing: 10) {
                            metadata(entry.title, entry.subtitle)
                            installButton(entry)
                        }
                    }
                }
            } else if installed.isEmpty && !store.isRefreshing {
                Text("暂无可用主题").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("主题商店")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if store.isRefreshing {
                    ProgressView().accessibilityLabel("正在刷新主题")
                } else {
                    Button {
                        Task { await store.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("刷新主题")
                    .disabled(store.installingID != nil)
                }
            }
        }
        .task { await store.refresh() }
        .refreshable { await store.refresh() }
        .alert(item: $pendingDeletion) { item in
            Alert(
                title: Text("删除已下载主题？"),
                message: Text("删除「\(item.bundle.title)」的本地主题文件。壁纸会保留。"),
                primaryButton: .destructive(Text("删除")) {
                    if store.delete(item.id) { didDelete(item.id) }
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
        .accessibilityIdentifier("themeStore")
    }

    private func installedRow(_ item: DownloadedThemeStore.Installed) -> some View {
        HStack(spacing: 10) {
            metadata(item.bundle.title, item.bundle.subtitle, attribution: item.bundle.attribution)
            if store.installingID == item.id {
                ProgressView().accessibilityLabel("正在更新")
            }
            if selectedID == item.id {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("使用中")
            } else {
                Button("使用") { select(item.id) }.buttonStyle(.borderedProminent)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            deleteButton(item)
                .tint(.red)
            updateButton(item)
                .tint(.blue)
        }
        .contextMenu {
            updateButton(item)
            deleteButton(item, role: .destructive)
        }
    }

    private func updateButton(_ item: DownloadedThemeStore.Installed) -> some View {
        Button {
            Task {
                if await store.update(item.id) { didInstall(item.id) }
            }
        } label: {
            Label("更新", systemImage: "arrow.clockwise")
        }
        .disabled(store.installingID != nil || store.isRefreshing)
    }

    private func deleteButton(_ item: DownloadedThemeStore.Installed, role: ButtonRole? = nil) -> some View {
        Button(role: role) { pendingDeletion = item } label: {
            Label("删除", systemImage: "trash")
        }
        .disabled(store.installingID != nil)
    }

    private func metadata(_ title: String, _ subtitle: String,
                          attribution: DownloadedTheme.Attribution? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.headline)
            if !subtitle.isEmpty {
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            if let attribution,
               let author = URL(string: attribution.authorUrl),
               let source = URL(string: attribution.sourceUrl) {
                HStack {
                    Link(attribution.author, destination: author)
                    Link("来源", destination: source)
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func installButton(_ entry: DownloadedThemeEntry) -> some View {
        if store.installingID == entry.id {
            ProgressView().accessibilityLabel("正在下载")
        } else {
            Button("下载") {
                Task {
                    if await store.install(entry) { didInstall(entry.id) }
                }
            }
            .buttonStyle(.bordered)
            .disabled(store.installingID != nil)
        }
    }
}
