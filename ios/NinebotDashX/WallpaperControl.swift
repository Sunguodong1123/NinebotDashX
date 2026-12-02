import Photos
import PhotosUI
import UniformTypeIdentifiers
import SwiftUI

struct WallpaperControl: View {
    @EnvironmentObject var controller: DashboardController
    @ViewState private var pickerTheme: DashboardTheme?

    var body: some View {
        let theme = controller.theme
        let pending = controller.pendingWallpapers[theme] != nil
        HStack(spacing: 7) {
            if pending {
                ProgressView().accessibilityLabel("正在导入壁纸")
            }
            if controller.hasWallpaper(for: theme) || pending {
                Menu {
                    Button("更换壁纸") { pickerTheme = theme }
                    Button("恢复默认") { controller.resetWallpaper(for: theme) }
                } label: {
                    Label("更换壁纸", systemImage: "ellipsis.circle")
                        .labelStyle(.titleAndIcon)
                        .frame(minHeight: 44)
                }
                .accessibilityValue(controller.hasMotionWallpaper(for: theme) ? "已设置动态壁纸" : "已设置自选壁纸")
            } else {
                Button {
                    pickerTheme = theme
                } label: {
                    Text("更换壁纸").frame(minHeight: 44)
                }
            }
        }
        .font(.subheadline)
        .sheet(item: $pickerTheme) { target in
            WallpaperPhotoPicker { provider in
                pickerTheme = nil
                if let provider { controller.importWallpaper(provider, for: target) }
            }
            .ignoresSafeArea()
        }
        .alert("壁纸未更新", isPresented: Binding(
            get: { controller.wallpaperError != nil },
            set: { if !$0 { controller.wallpaperError = nil } }
        )) {
            Button("好") { controller.wallpaperError = nil }
        } message: {
            Text(controller.wallpaperError ?? "")
        }
    }
}

private struct WallpaperPhotoPicker: UIViewControllerRepresentable {
    let didSelect: (NSItemProvider?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(didSelect: didSelect) }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .any(of: [.images, .livePhotos, .videos])
        config.selectionLimit = 1
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ viewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let didSelect: (NSItemProvider?) -> Void
        init(didSelect: @escaping (NSItemProvider?) -> Void) { self.didSelect = didSelect }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            didSelect(results.first?.itemProvider)
        }
    }
}

/// Materialise the selected representation while the provider still owns its temporary file.
enum WallpaperPickerImport {
    static func load(_ provider: NSItemProvider, completion: @escaping (Result<WallpaperImport, Error>) -> Void) {
        if provider.canLoadObject(ofClass: PHLivePhoto.self) {
            provider.loadObject(ofClass: PHLivePhoto.self) { value, error in
                guard let live = value as? PHLivePhoto else {
                    completion(.failure(error ?? WallpaperError.unreadable)); return
                }
                let resources = PHAssetResource.assetResources(for: live)
                guard let video = resources.first(where: { $0.type == .fullSizePairedVideo })
                        ?? resources.first(where: { $0.type == .pairedVideo }) else {
                    completion(.failure(WallpaperError.unreadable)); return
                }
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
                let options = PHAssetResourceRequestOptions()
                options.isNetworkAccessAllowed = true
                PHAssetResourceManager.default().writeData(for: video, toFile: url, options: options) { error in
                    defer { try? FileManager.default.removeItem(at: url) }
                    completion(Result {
                        if let error { throw error }
                        return try WallpaperImport.prepare(file: url, movie: true)
                    })
                }
            }
            return
        }
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        guard let type = types.first(where: { $0.conforms(to: .gif) })
                ?? types.first(where: { $0.conforms(to: .movie) })
                ?? types.first(where: { $0.conforms(to: .image) }) else {
            completion(.failure(WallpaperError.unreadable)); return
        }
        provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
            completion(Result {
                if let error { throw error }
                guard let url else { throw WallpaperError.unreadable }
                return try WallpaperImport.prepare(file: url, movie: type.conforms(to: .movie))
            })
        }
    }
}
