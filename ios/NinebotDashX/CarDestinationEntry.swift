import MapKit
import SwiftUI

/// A phone-sized destination editor. CarPlay remains a live surface below this section.
struct CarDestinationEntry: View {
    let nearby: MKCoordinateRegion?
    let openRoute: (URL, @escaping (Bool) -> Void) -> Void

    @State private var draft = ""
    @State private var searchRequest: MKLocalSearch?
    @State private var matches: [Match] = []
    @State private var status = ""
    @State private var opening = false
    @FocusState private var editingAddress: Bool

    private var destination: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("输入地点名称或详细地址", text: $draft)
                    .focused($editingAddress)
                    .submitLabel(.search)
                    .onSubmit(search)
                    .onChange(of: draft) { _ in clearSearch() }
                if searchRequest != nil {
                    ProgressView().accessibilityLabel("正在搜索地点")
                } else {
                    Button("搜索", action: search)
                        .buttonStyle(.borderless)
                        .disabled(destination.isEmpty)
                }
            }

            if !matches.isEmpty {
                let map = matches.reduce(MKMapRect.null) { rect, result in
                    let point = MKMapPoint(result.coordinate)
                    return rect.union(MKMapRect(x: point.x - 700, y: point.y - 700, width: 1400, height: 1400))
                }
                Map(coordinateRegion: .constant(MKCoordinateRegion(map)), interactionModes: [], annotationItems: matches) {
                    MapMarker(coordinate: $0.coordinate)
                }
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("搜索结果位置图")

                ForEach(matches) { match in
                    Button {
                        clearSearch()
                        draft = match.destination
                        editingAddress = false
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(match.name)
                            if !match.address.isEmpty {
                                Text(match.address).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Menu {
                ForEach(NavigationProvider.allCases, id: \.self) { provider in
                    Button("用\(provider.name)地图") { planRoute(using: provider) }
                }
            } label: {
                Label("规划驾车路线", systemImage: "arrow.triangle.turn.up.right.diamond")
            }
            .buttonStyle(.borderless)
            .disabled(destination.isEmpty || opening)

            Text(status.isEmpty ? "在地图 App 确认路线并开始导航，再回到 DashX。" : status)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .onDisappear { clearSearch() }
    }

    private func clearSearch() {
        searchRequest?.cancel()
        searchRequest = nil
        matches = []
        status = ""
    }

    private func search() {
        guard !destination.isEmpty else { return }
        editingAddress = false
        clearSearch()
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = destination
        request.resultTypes = [.address, .pointOfInterest]
        if let nearby { request.region = nearby }
        let search = MKLocalSearch(request: request)
        searchRequest = search
        Task { @MainActor in
            do {
                let response = try await search.start()
                guard searchRequest === search else { return }
                searchRequest = nil
                matches = Array(response.mapItems.compactMap(Match.init).prefix(5))
                if matches.isEmpty { status = "没有找到地点，可直接用已输入的地址规划路线。" }
            } catch {
                guard searchRequest === search else { return }
                searchRequest = nil
                status = "地点搜索暂不可用，可直接用已输入的地址规划路线。"
            }
        }
    }

    private func planRoute(using provider: NavigationProvider) {
        guard !destination.isEmpty, !opening else { return }
        editingAddress = false
        clearSearch()
        opening = true
        openRoute(provider.carURL(destination: destination)) { opened in
            opening = false
            if !opened { status = "无法打开\(provider.name)地图，请确认已安装。" }
        }
    }

    private struct Match: Identifiable {
        let id = UUID()
        let name: String
        let address: String
        let destination: String
        let coordinate: CLLocationCoordinate2D

        init?(_ item: MKMapItem) {
            let place = item.placemark
            guard CLLocationCoordinate2DIsValid(place.coordinate) else { return nil }
            let street = [place.thoroughfare, place.subThoroughfare].compactMap { $0 }.joined()
            let area = [place.administrativeArea, place.locality, place.subLocality]
                .compactMap { $0 }.reduce(into: [String]()) { result, part in
                    if result.last != part { result.append(part) }
                }.joined()
            let address = area + street
            guard let name = item.name ?? (address.isEmpty ? nil : address) else { return nil }
            self.name = name
            self.address = name == address ? "" : address
            destination = area.isEmpty || name.hasPrefix(area) ? name : area + " " + name
            coordinate = place.coordinate
        }
    }
}
