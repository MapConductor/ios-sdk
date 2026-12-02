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
import MapConductorVectorTile
import SwiftUI
import UIKit

/**
 What happens to the low-lying wards if the Arakawa floods at the maximum
 assumed scale.

 The same sample as react's "If the Arakawa Floods (PLATEAU)": the buildings
 of Project PLATEAU drawn over the provider's own map, and MLIT's projected
 flood area over them, one polygon per depth rank. The slider raises the
 water.
 */
struct ArakawaFloodPage: View {
    let onToggleSidebar: () -> Void

    @State private var provider: MapProvider
    @StateObject private var buildings = PlateauBuildings()
    /// No outlines: the ranks share their edges, which would draw as lines.
    @StateObject private var areaLayer = GeoJSONLayerState(
        layerStyle: GeoJSONTileRenderer.LayerStyle(strokeColor: .clear, fillColor: .clear, strokeWidth: 0)
    )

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

    @State private var area: [GeoJSONFeature] = []
    @State private var areaError: String?
    /// What the slider shows, and what the map was last drawn for. Every step
    /// re-rasterises the visible tiles, so the map waits for the slider to settle.
    @State private var sliderProgress = 1.0
    @State private var progress = 1.0
    @State private var settle: Task<Void, Never>?

    init(onToggleSidebar: @escaping () -> Void = {}) {
        self.onToggleSidebar = onToggleSidebar
        // Adachi, Katsushika, Edogawa and Koto, where most of the projected
        // flood area lies.
        let cameraPosition = MapCameraPosition(
            position: GeoPoint(latitude: 35.715, longitude: 139.835),
            zoom: 13.0
        )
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
                    mapplsState: mapplsState
                ) {
                    if let layer = buildings.layer {
                        RasterLayer(state: layer)
                    }
                    GeoJSONLayer(state: areaLayer, features: water)
                }

                panel
            }
        }
        .task {
            buildings.load()
            await loadArea()
        }
        .onDisappear {
            buildings.dispose()
        }
    }

    // Each place is under water once its depth passes the falling water line.
    private var water: [GeoJSONFeature] {
        let waterLine = (1 - progress) * Flood.fillRange
        return area.compactMap { feature in
            let rank = (feature.properties["rank"] as? NSNumber)?.intValue ?? 0
            let depthNow = (Flood.rankDepth[rank] ?? 0) - waterLine
            guard depthNow > 0 else { return nil }
            var flooded = feature
            flooded.fillColor = Flood.colour(depth: depthNow)
            return flooded
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("If the Arakawa floods (PLATEAU)")
                .font(.headline)
            HStack {
                Text("Flood progress")
                Spacer()
                Text("\(Int((sliderProgress * 100).rounded()))%")
                    .monospacedDigit()
            }
            .font(.subheadline)
            Slider(value: $sliderProgress, in: 0...1, step: 0.05)
                .accessibilityIdentifier("arakawa-progress")
                .onChange(of: sliderProgress) { _, next in
                    settle?.cancel()
                    settle = Task {
                        try? await Task.sleep(for: .milliseconds(250))
                        guard !Task.isCancelled else { return }
                        progress = next
                    }
                }
            ForEach(Array(Flood.stops.enumerated()), id: \.offset) { index, stop in
                let next = index + 1 < Flood.stops.count ? Flood.stops[index + 1].depth : nil
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(Color(stop.colour))
                        .frame(width: 14, height: 14)
                        .overlay(Rectangle().stroke(Color.black.opacity(0.25)))
                    Text(next.map { "\(stop.label) – \(Flood.metres($0)) m" } ?? "\(stop.label) m +")
                    Text("· \(stop.meaning)")
                        .foregroundColor(.secondary)
                }
                .font(.caption)
            }
            Text("At 100% the blue area is the flood MLIT projects for the Arakawa at the maximum assumed scale, shaded by depth. The build-up is simplified: the projection has no arrival times, so the deepest places, the lowest ground, are assumed to fill first.")
                .font(.caption2)
                .foregroundColor(.secondary)
            Text("Buildings: 3D city model (Project PLATEAU), Tokyo 23 wards (CityGML FY2020), MLIT; vector tiles by indigo-lab. Flood area: National Land Numerical Information (flood inundation areas), MLIT, CC BY 4.0, resampled for this sample.")
                .font(.caption2)
                .foregroundColor(.secondary)
            Text("\(water.count) of \(area.count) depth ranks under water")
                .font(.caption2)
                .foregroundColor(.secondary)
                .accessibilityIdentifier("arakawa-status")
            if let error = areaError ?? buildings.failure {
                Text(error)
                    .font(.caption2)
                    .foregroundColor(.red)
            }
        }
        .frame(maxWidth: 360, alignment: .leading)
        .padding(16)
        .background(Color(UIColor.systemBackground).opacity(0.95))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.2), radius: 8, x: 0, y: 4)
        .padding(.leading, 16)
        .padding(.bottom, 16)
    }

    private func loadArea() async {
        guard area.isEmpty else { return }
        guard let url = Bundle.main.url(forResource: "flood-l2", withExtension: "geojson", subdirectory: "arakawa") else {
            areaError = "arakawa/flood-l2.geojson is not in the app bundle"
            return
        }
        // 1.6 MB of polygons: parse off the main thread.
        let parsed = await Task.detached(priority: .userInitiated) { GeoJSONParser.parse(fileURL: url) }.value
        if parsed.isEmpty {
            areaError = "Could not read the flood area"
        }
        area = parsed
    }
}

/// The flood projection's ranks and how the page colours them.
private enum Flood {
    /// A representative final depth (m) for each rank: 0–0.5, 0.5–3, 3–5, 5–10, 10–20 m.
    static let rankDepth: [Int: Double] = [1: 0.25, 2: 1.75, 3: 4, 4: 7.5, 5: 15]

    /**
     How the water fills in. The projection gives each place only its final
     depth, not when the water arrives, so the page assumes that the deepest
     places are the lowest ground and fill first: at progress p a place is
     under water once its final depth passes (1 - p) × fillRange.
     */
    static let fillRange = 6.0

    struct Stop {
        let depth: Double
        let rgb: (Int, Int, Int)
        let meaning: String

        var colour: UIColor {
            UIColor(red: CGFloat(rgb.0) / 255, green: CGFloat(rgb.1) / 255, blue: CGFloat(rgb.2) / 255, alpha: 1)
        }

        var label: String { Flood.metres(depth) }
    }

    /// Water depth at a building, shallow to deep, with what it means for a house.
    static let stops = [
        Stop(depth: 0, rgb: (0xc6, 0xdb, 0xef), meaning: "up to the knees"),
        Stop(depth: 0.5, rgb: (0x6b, 0xae, 0xd6), meaning: "over the ground floor"),
        Stop(depth: 3, rgb: (0x21, 0x71, 0xb5), meaning: "up to the second floor"),
        Stop(depth: 5, rgb: (0x08, 0x30, 0x6b), meaning: "over the second floor"),
    ]

    static func metres(_ depth: Double) -> String {
        depth == depth.rounded() ? String(Int(depth)) : String(depth)
    }

    /// The colour for a water depth, interpolated between the legend's stops.
    static func colour(depth: Double) -> UIColor {
        var i = 0
        while i < stops.count - 1 && depth > stops[i + 1].depth { i += 1 }
        let a = stops[i]
        let b = stops[min(i + 1, stops.count - 1)]
        let t = b.depth == a.depth ? 0 : min(1, max(0, (depth - a.depth) / (b.depth - a.depth)))
        func mix(_ x: Int, _ y: Int) -> CGFloat {
            (Double(x) + Double(y - x) * t).rounded() / 255
        }
        return UIColor(
            red: mix(a.rgb.0, b.rgb.0),
            green: mix(a.rgb.1, b.rgb.1),
            blue: mix(a.rgb.2, b.rgb.2),
            alpha: 170.0 / 255
        )
    }
}

/**
 The buildings of Tokyo's 23 wards from Project PLATEAU, served by indigo-lab
 as Mapbox Vector Tiles and rasterised here: the town the water spreads
 through.

 The style is written here rather than fetched. It has no labels, so only the
 ground half of the provider is mounted.
 */
@MainActor
private final class PlateauBuildings: ObservableObject {
    @Published private(set) var layer: RasterLayerState?
    @Published private(set) var failure: String?

    private let routeId = "sample-plateau-\(UUID().uuidString)"
    private var provider: VectorTileProvider?

    private static let style = """
    {
      "version": 8,
      "sources": {
        "plateau": {
          "type": "vector",
          "tiles": ["https://indigo-lab.github.io/plateau-tokyo23ku-building-mvt-2020/{z}/{x}/{y}.pbf"],
          "minzoom": 10,
          "maxzoom": 16,
          "attribution": "3D都市モデル（Project PLATEAU）東京都23区（CityGML 2020年度） / indigo-lab"
        }
      },
      "layers": [
        { "id": "wash", "type": "background", "paint": { "background-color": "rgba(255,255,255,0.45)" } },
        { "id": "buildings", "type": "fill", "source": "plateau", "source-layer": "bldg",
          "paint": { "fill-color": "#8a8a8a", "fill-opacity": 0.55 } }
      ]
    }
    """

    func load() {
        guard provider == nil else { return }
        do {
            let tileSize = VectorTileProvider.defaultTileSize
            let created = try VectorTileProvider(
                styleJSON: Self.style,
                tileSize: tileSize,
                assetCacheDirectory: FileManager.default
                    .urls(for: .cachesDirectory, in: .userDomainMask)
                    .first?
                    .appendingPathComponent("plateau")
            )
            provider = created
            let server = TileServerRegistry.get()
            server.register(routeId: routeId, provider: created.groundTiles)
            layer = RasterLayerState(
                source: .urlTemplate(
                    template: server.urlTemplate(routeId: routeId, tileSize: tileSize, cacheKey: "0"),
                    tileSize: tileSize,
                    maxZoom: 22,
                    attributionRules: created.attributions().map { AttributionRule(attribution: $0) }
                ),
                zIndex: 0
            )
        } catch {
            failure = "\(error)"
        }
    }

    func dispose() {
        TileServerRegistry.get().unregister(routeId: routeId)
        provider?.closeAsync()
        provider = nil
        layer = nil
    }
}
