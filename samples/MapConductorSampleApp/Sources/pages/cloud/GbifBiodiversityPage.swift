import MapConductorCore
import MapConductorForArcGIS
import MapConductorForGoogleMaps
import MapConductorForHERE
import MapConductorForLongdo
import MapConductorForMapKit
import MapConductorForMapLibre
import MapConductorForMapTiler
import MapConductorForMapbox
import MapConductorForMappls
import MapConductorForOpenMobileMaps
import MapConductorForTomTom
import MapConductorGeoJSON
import SwiftUI
import UIKit

/**
 Where plants and animals have been recorded in Japan, from GBIF's occurrence
 records in BigQuery, counted per geohash cell.

 The page never sees BigQuery: it asks a MapConductor query proxy for "birds,
 2024, counted per cell in this view", and the proxy answers from a
 pre-aggregated table where it can. The same sample as react's
 "Biodiversity in Japan (GBIF)".
 */
struct GbifBiodiversityPage: View {
    let onToggleSidebar: () -> Void

    /// The proxy's policy allows geohash precision 2–7 for this source.
    private static let minPrecision = 2
    private static let maxPrecision = 7
    /// All of Japan, asked for before the map reports what it shows.
    private static let japan: CloudQuery.BBox = [122, 24, 154, 46]

    enum Taxon: String, CaseIterable, Identifiable {
        case aves = "Aves", insecta = "Insecta", mammalia = "Mammalia"
        var id: String { rawValue }
        var label: String {
            switch self {
            case .aves: return "Birds"
            case .insecta: return "Insects"
            case .mammalia: return "Mammals"
            }
        }
    }

    enum Measure: String, CaseIterable, Identifiable {
        case records, species
        var id: String { rawValue }
        var label: String { self == .records ? "Records" : "Species" }
    }

    enum Period: String, CaseIterable, Identifiable {
        case year, month
        var id: String { rawValue }
        var label: String { self == .year ? "One year" : "One month, 2010–" }
    }

    struct SpeciesRow: Identifiable {
        let name: String
        let n: Int
        var info: GbifTaxa.Taxon?
        var id: String { name }
    }

    struct Selected {
        let position: GeoPoint
        let cell: String
        let value: Int
        /// Nil while the cell's species are being looked up.
        var species: [SpeciesRow]?
    }

    @State private var provider: MapProvider
    @StateObject private var layerState = GeoJSONLayerState()

    @StateObject private var googleState: GoogleMapViewState
    @StateObject private var mapLibreState: MapLibreViewState
    @StateObject private var mapKitState: MapKitViewState
    @StateObject private var mapboxState: MapboxViewState
    @StateObject private var arcGISState: ArcGISMapViewState
    @StateObject private var hereState: HereMapViewState
    @StateObject private var tomTomState: TomTomMapViewState
    @StateObject private var mapTilerState: MapTilerViewState
    @StateObject private var longdoState: LongdoViewState
    @StateObject private var openMobileMapsState: OpenMobileMapsViewState
    @StateObject private var mapplsState: MapplsViewState

    @State private var bbox: CloudQuery.BBox = GbifBiodiversityPage.japan
    @State private var zoom = 5.0
    @State private var taxon = Taxon.aves
    @State private var measure = Measure.records
    @State private var period = Period.year
    /// What the slider shows; `year` and `month` follow it once it settles.
    @State private var sliderValue = 2024.0
    @State private var year = 2024
    @State private var month = 5
    @State private var result: CloudQuery.Result?
    @State private var error: String?
    @State private var loading = false
    @State private var selected: Selected?
    @State private var cache: [String: CloudQuery.Result] = [:]
    @State private var settle: Task<Void, Never>?

    init(onToggleSidebar: @escaping () -> Void = {}) {
        self.onToggleSidebar = onToggleSidebar
        let cameraPosition = MapCameraPosition(position: GeoPoint(latitude: 36.5, longitude: 137.5), zoom: 5.0)
        _provider = State(initialValue: MapProvider.initial())
        _googleState = StateObject(wrappedValue: GoogleMapViewState(cameraPosition: cameraPosition))
        _mapLibreState = StateObject(
            wrappedValue: MapLibreViewState(mapDesignType: MapLibreDesign.DemoTiles, cameraPosition: cameraPosition)
        )
        _mapKitState = StateObject(
            wrappedValue: MapKitViewState(mapDesignType: MapKitMapDesign.Standard, cameraPosition: cameraPosition)
        )
        _mapboxState = StateObject(wrappedValue: MapboxViewState(cameraPosition: cameraPosition))
        _arcGISState = StateObject(
            wrappedValue: ArcGISMapViewState(mapDesignType: ArcGISDesign.OsmStandard, cameraPosition: cameraPosition)
        )
        _hereState = StateObject(
            wrappedValue: HereMapViewState(mapDesignType: HereMapDesign.NormalDay, cameraPosition: cameraPosition)
        )
        _tomTomState = StateObject(
            wrappedValue: TomTomMapViewState(mapDesignType: TomTomMapDesign.Standard, cameraPosition: cameraPosition)
        )
        _mapTilerState = StateObject(
            wrappedValue: MapTilerViewState(mapDesignType: MapTilerDesign.Streets, cameraPosition: cameraPosition)
        )
        _longdoState = StateObject(
            wrappedValue: LongdoViewState(mapDesignType: LongdoDesign.Normal, cameraPosition: cameraPosition)
        )
        _openMobileMapsState = StateObject(
            wrappedValue: OpenMobileMapsViewState(
                mapDesignType: OpenMobileMapsDesign.openStreetMap,
                cameraPosition: cameraPosition
            )
        )
        _mapplsState = StateObject(
            wrappedValue: MapplsViewState(mapDesignType: MapplsDesign.Default, cameraPosition: cameraPosition)
        )
    }

    private var precision: Int {
        CloudQuery.geohashPrecision(zoom: zoom, min: Self.minPrecision, max: Self.maxPrecision)
    }

    private var whereClause: [Any] {
        var filters: [Any] = [["==", ["get", "class"], taxon.rawValue]]
        if period == .year {
            filters.append(["==", ["get", "year"], year])
        } else {
            filters.append([">=", ["get", "year"], 2010])
            filters.append(["==", ["get", "month"], month])
        }
        return ["all"] + filters
    }

    private var requestBody: [String: Any] {
        [
            "source": "occurrences",
            "bbox": bbox,
            "where": whereClause,
            "aggregate": [
                "groupBy": [["geohash", precision]],
                "metrics": ["records": ["count"], "species": ["countDistinct", "species"]],
            ],
        ]
    }

    private var requestKey: String {
        (try? JSONSerialization.data(withJSONObject: requestBody, options: .sortedKeys))
            .map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private func value(_ feature: GeoJSONFeature) -> Int {
        (feature.properties[measure.rawValue] as? NSNumber)?.intValue ?? 0
    }

    private var maxValue: Int {
        max(1, result?.features.map(value).max() ?? 1)
    }

    /// Low to high; the count is spread on a log scale, since a few cells hold most records.
    private static let ramp: [(Int, Int, Int)] = [
        (255, 255, 204), (199, 233, 180), (127, 205, 187), (65, 182, 196), (29, 145, 192), (34, 94, 168), (12, 44, 132),
    ]

    private static func colour(_ value: Int, max: Int) -> UIColor {
        let t = max <= 1 ? 1 : log(Double(value)) / log(Double(max))
        let index = Swift.min(ramp.count - 1, Swift.max(0, Int((t * Double(ramp.count - 1)).rounded())))
        let (r, g, b) = ramp[index]
        return UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 190.0 / 255)
    }

    private var cells: [GeoJSONFeature] {
        guard let result else { return [] }
        let top = maxValue
        return result.features.map { feature in
            var cell = feature
            cell.fillColor = Self.colour(Swift.max(1, value(feature)), max: top)
            cell.strokeColor = UIColor(white: 0, alpha: 60.0 / 255)
            cell.strokeWidth = 0.5
            return cell
        }
    }

    var body: some View {
        DemoMapPageScaffold(provider: $provider, onToggleSidebar: onToggleSidebar) {
            ZStack(alignment: .bottomLeading) {
                SampleMapView(
                    provider: $provider,
                    googleState: googleState,
                    mapLibreState: mapLibreState,
                    mapKitState: mapKitState,
                    mapboxState: mapboxState,
                    arcGISState: arcGISState,
                    hereState: hereState,
                    tomTomState: tomTomState,
                    mapTilerState: mapTilerState,
                    longdoState: longdoState,
                    openMobileMapsState: openMobileMapsState,
                    mapplsState: mapplsState,
                    onMapClick: handleMapClick,
                    onCameraMoveEnd: handleCamera
                ) {
                    GeoJSONLayer(state: layerState, features: cells)

                    if let selected {
                        InfoBubble(position: selected.position, contentPadding: 10, cornerRadius: 6, tailSize: 10) {
                            SpeciesBubble(taxon: taxon, measure: measure, selected: selected)
                        }
                    }
                }

                if loading {
                    QueryingOverlay()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                panel
            }
        }
        .task(id: requestKey) {
            await runQuery()
        }
        .onAppear {
            layerState.onClick = { feature, position in
                DispatchQueue.main.async { selectCell(feature, at: position) }
            }
        }
    }

    // MARK: - Queries

    /// One request per view and setting; repeats come from the cache.
    private func runQuery() async {
        let key = requestKey
        if let hit = cache[key] {
            result = hit
            error = nil
            return
        }
        // The camera and the slider both settle in steps; wait for the last.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        do {
            let answer = try await CloudQuery.query(requestBody)
            guard !Task.isCancelled else { return }
            cache[key] = answer
            result = answer
            error = nil
        } catch {
            guard !Task.isCancelled, (error as? URLError)?.code != .cancelled else { return }
            self.error = error.localizedDescription
        }
    }

    /// Tapping a cell asks for its most-recorded species: a second query, on the raw table.
    private func selectCell(_ feature: GeoJSONFeature, at position: GeoPoint) {
        guard let cell = feature.properties["cell"] as? String, !cell.isEmpty else { return }
        selected = Selected(position: position, cell: cell, value: value(feature), species: nil)
        let body: [String: Any] = [
            "source": "occurrences",
            "bbox": CloudQuery.geohashBounds(cell),
            "where": ["all", whereClause, ["!=", ["get", "species"], NSNull()]],
            "aggregate": [
                "groupBy": [["get", "species"]],
                "metrics": ["n": ["count"]],
                "orderBy": [["n", "desc"]],
                "limit": 5,
            ],
        ]
        let cls = taxon.rawValue
        Task {
            @MainActor func update(_ rows: [SpeciesRow]) {
                guard selected?.cell == cell else { return }
                selected?.species = rows
            }
            do {
                let answer = try await CloudQuery.query(body)
                let rows = answer.rows.map { row in
                    SpeciesRow(
                        name: row["species"] as? String ?? "?",
                        n: (row["n"] as? NSNumber)?.intValue ?? 0
                    )
                }
                update(rows)
                // Plain names and pictures arrive a moment later from GBIF's species API.
                var described = rows
                await withTaskGroup(of: (Int, GbifTaxa.Taxon).self) { group in
                    for (index, row) in rows.enumerated() {
                        group.addTask { (index, await GbifTaxa.describe(row.name, cls: cls)) }
                    }
                    for await (index, info) in group {
                        described[index].info = info
                    }
                }
                update(described)
            } catch {
                update(selected?.species ?? [])
            }
        }
    }

    private func handleCamera(_ camera: MapCameraPosition) {
        zoom = camera.zoom
        if let sw = camera.visibleRegion?.bounds.southWest, let ne = camera.visibleRegion?.bounds.northEast {
            bbox = [sw.longitude, sw.latitude, ne.longitude, ne.latitude]
        }
    }

    private func handleMapClick(_ point: GeoPoint) {
        selected = nil
        layerState.processClick(geoPoint: point, pixelTolerance: 4, zoom: zoom)
    }

    // MARK: - Panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Biodiversity in Japan (GBIF)")
                .font(.headline)
            if CloudQuery.endpoint == nil {
                Text("This page needs a MapConductor query proxy. Set MC_CLOUD_ENDPOINT in Config/Secrets.xcconfig.")
                    .font(.caption)
                    .foregroundColor(.red)
            }
            Picker("Taxon", selection: $taxon) {
                ForEach(Taxon.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("gbif-taxon")
            Picker("Measure", selection: $measure) {
                ForEach(Measure.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Period", selection: $period) {
                ForEach(Period.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: period) { _, next in
                sliderValue = Double(next == .year ? year : month)
            }
            HStack {
                Text(period == .year ? "Year" : "Month")
                Spacer()
                Text(period == .year
                     ? String(Int(sliderValue))
                     : Calendar(identifier: .gregorian).monthSymbols[Int(sliderValue) - 1])
                    .monospacedDigit()
            }
            .font(.subheadline)
            Slider(value: $sliderValue, in: period == .year ? 1980...2025 : 1...12, step: 1)
                .accessibilityIdentifier("gbif-slider")
                .onChange(of: sliderValue) { _, next in
                    settle?.cancel()
                    settle = Task {
                        try? await Task.sleep(for: .milliseconds(150))
                        guard !Task.isCancelled else { return }
                        if period == .year { year = Int(next) } else { month = Int(next) }
                    }
                }
            Text(status)
                .font(.caption)
                .foregroundColor(error == nil ? .secondary : .red)
                .accessibilityIdentifier("gbif-status")
            Text("Occurrence data: GBIF.org. Counts follow where people look as much as where species live.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: 360, alignment: .leading)
        .padding(16)
        .background(Color(UIColor.systemBackground).opacity(0.95))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.2), radius: 8, x: 0, y: 4)
        .padding(.leading, 16)
        .padding(.bottom, 16)
    }

    private var status: String {
        if let error { return error }
        if loading { return "Querying…" }
        guard let result else { return "" }
        var text = "\(result.features.count.formatted()) cells · geohash \(precision) · max \(maxValue.formatted())"
            + " · \(String(format: "%.1f", result.bytesBilled / 1e6)) MB"
        if result.approximate.contains(measure.rawValue) { text += " · species counts are estimates" }
        return text
    }
}

private struct SpeciesBubble: View {
    let taxon: GbifBiodiversityPage.Taxon
    let measure: GbifBiodiversityPage.Measure
    let selected: GbifBiodiversityPage.Selected

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(taxon.label) · \(measure.label): \(selected.value.formatted())")
                .font(.system(size: 13, weight: .semibold))
            Text("Most recorded here")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            if let species = selected.species {
                ForEach(species) { row in
                    HStack(spacing: 8) {
                        Group {
                            if let icon = row.info?.icon {
                                Image(uiImage: icon).resizable()
                            } else {
                                Color.clear
                            }
                        }
                        .frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            if let common = row.info?.commonName {
                                Text(common).font(.system(size: 13, weight: .semibold))
                                Text(row.name).font(.system(size: 11)).italic().foregroundColor(.secondary)
                            } else {
                                Text(row.name).font(.system(size: 13)).italic()
                            }
                        }
                        Spacer(minLength: 8)
                        Text(row.n.formatted())
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                }
            } else {
                Text("Looking up species…").font(.system(size: 13))
            }
            Text("Names: GBIF species API")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        }
        .frame(width: 240, alignment: .leading)
    }
}

/// Shown over the middle of the map while BigQuery answers. It appears after
/// 150 ms so that a quick answer does not flash, and it takes no touches, so the
/// map can still be moved, which starts the next query.
private struct QueryingOverlay: View {
    @State private var visible = false

    var body: some View {
        ZStack {
            if visible {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Querying BigQuery…").font(.callout)
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
                .background(Color(UIColor.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 2)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("gbif-querying")
            }
        }
        .allowsHitTesting(false)
        .task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            visible = true
        }
    }
}
