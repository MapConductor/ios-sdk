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
import MapConductorGeoPackage
import MapConductorVectorTile
import SwiftUI

/**
 Shows every layer of a GeoPackage on whichever map is chosen: its tile table
 with `GeoPackageRasterLayer`, its feature tables with `VectorTileLayer` and a
 `geopackage://` source (``GeoPackageFeaturesModel/style(path:tables:)``).

 The area around Tokyo Station in one 4.2 MB GeoPackage, two kinds of layer
 side by side in `gpkg_contents`:

 - `tokyo_station`, tiles: aerial photographs, 3 km square, zooms 11-16. GSI's
   seamless aerial photo tiles through GDAL, with an alpha band
   (`gdalbuildvrt -addalpha`) so the edges are transparent rather than black.
 - `building`, `road`, `railway`, `waterarea`, `label`, features in EPSG:4326,
   1.5 km square: GSI's experimental vector tiles at z16 through `ogr2ogr`,
   each with the R-tree GDAL writes.

 Tapping a feature shows its table and name in a bubble: `VectorTileLayer`'s
 `onClick` reads the feature under the tap from the same file.

 It ships with the app and is read where it lies, a page at a time; a remote
 file (`https://…/x.gpkg`) is read the same way with HTTP Range requests.

 react-sdk's and android-sdk's `GeoPackagePage` are the same page, with the
 same file.
 */
struct GeoPackagePage: View {
    let onToggleSidebar: () -> Void

    @State private var provider: MapProvider
    @State private var opacity: Double = 1.0
    @State private var message: String?
    @State private var hidden: Set<String> = []
    /// The feature last tapped, and where.
    @State private var selected: (feature: VectorTileFeature, position: GeoPoint)?
    @StateObject private var features = GeoPackageFeaturesModel()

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

    private static let file = Bundle.main.url(forResource: "tokyo-station", withExtension: "gpkg", subdirectory: "geopackage")

    private static let attribution = "地理院タイル"

    private static let camera = MapCameraPosition(
        position: GeoPoint(latitude: 35.6812, longitude: 139.7671),
        zoom: 15.0
    )

    init(onToggleSidebar: @escaping () -> Void = {}) {
        self.onToggleSidebar = onToggleSidebar
        let camera = Self.camera
        _provider = State(initialValue: MapProvider.initial())
        _googleState = StateObject(wrappedValue: GoogleMapViewState(cameraPosition: camera))
        _mapLibreState = StateObject(
            wrappedValue: MapLibreViewState(mapDesignType: MapLibreDesign.OsmBrightJa, cameraPosition: camera))
        _mapKitState = StateObject(
            wrappedValue: MapKitViewState(mapDesignType: MapKitMapDesign.Standard, cameraPosition: camera))
        _mapboxState = StateObject(wrappedValue: MapboxViewState(cameraPosition: camera))
        _arcGISState = StateObject(
            wrappedValue: ArcGISMapViewState(mapDesignType: ArcGISDesign.OsmStandard, cameraPosition: camera))
        _hereState = StateObject(
            wrappedValue: HereMapViewState(mapDesignType: HereMapDesign.NormalDay, cameraPosition: camera))
        _tomTomState = StateObject(
            wrappedValue: TomTomMapViewState(mapDesignType: TomTomMapDesign.Standard, cameraPosition: camera))
        _mapTilerState = StateObject(
            wrappedValue: MapTilerViewState(mapDesignType: MapTilerDesign.Streets, cameraPosition: camera))
        _longdoState = StateObject(
            wrappedValue: LongdoViewState(mapDesignType: LongdoDesign.Normal, cameraPosition: camera))
        _openMobileMapsState = StateObject(
            wrappedValue: OpenMobileMapsViewState(
                mapDesignType: OpenMobileMapsDesign.openStreetMap, cameraPosition: camera))
        _mapplsState = StateObject(
            wrappedValue: MapplsViewState(mapDesignType: MapplsDesign.Default, cameraPosition: camera))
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
                    // Heard before the layer's onClick: a tap on nothing closes the bubble.
                    onMapClick: { _ in selected = nil }
                ) {
                    // Kept mounted and hidden rather than removed, so showing it
                    // again reads nothing; the features stay above it by zIndex.
                    if let file = Self.file, let tileTable {
                        GeoPackageRasterLayer(
                            url: file.path,
                            table: tileTable,
                            opacity: opacity,
                            visible: !hidden.contains(tileTable),
                            attribution: Self.attribution,
                            onError: { error in
                                message = "the GeoPackage could not be shown: \(error)"
                            }
                        )
                    }
                    if let file = Self.file, !shownFeatureTables.isEmpty {
                        VectorTileLayer(
                            style: GeoPackageFeaturesModel.style(path: file.path, tables: shownFeatureTables),
                            zIndex: 1,
                            onDiagnostics: { lines in
                                if let line = lines.last(where: { $0.contains("GeoPackage") || $0.contains("could not") }) {
                                    message = line
                                }
                            },
                            onClick: { feature, position in selected = (feature, position) }
                        )
                    }
                    if let selected {
                        InfoBubble(position: selected.position, contentPadding: 8) {
                            GeoPackageFeatureInfo(feature: selected.feature)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("GeoPackage")
                        .font(.headline)
                    Text("Aerial photo opacity: \(String(format: "%.2f", opacity))")
                        .font(.subheadline)
                    Slider(value: $opacity, in: 0.0 ... 1.0)
                        .accessibilityIdentifier("geopackage-opacity")
                    Text("Layers in gpkg_contents")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    ForEach(features.contents, id: \.tableName) { content in
                        Toggle(
                            "\(content.tableName) (\(content.dataType))",
                            isOn: Binding(
                                get: { !hidden.contains(content.tableName) },
                                set: { shown in
                                    if shown { hidden.remove(content.tableName) } else { hidden.insert(content.tableName) }
                                }
                            )
                        )
                        .font(.caption)
                        .accessibilityIdentifier("geopackage-layer-\(content.tableName)")
                    }
                    Text("One .gpkg read a page at a time: tiles as they are stored, features cut into vector tiles on the device")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if let featureMessage = features.message {
                        Text(featureMessage)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                    if Self.file == nil {
                        Text("tokyo-station.gpkg is not in the app bundle")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                    if let message {
                        Text(message)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
                .padding(16)
                .frame(maxWidth: 360, alignment: .leading)
                .background(Color(UIColor.systemBackground).opacity(0.95))
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.2), radius: 8, x: 0, y: 4)
                .padding(.leading, 16)
                .padding(.bottom, 16)
            }
        }
        .task {
            guard let file = Self.file else { return }
            await features.open(path: file.path)
        }
    }

    /// The tile table of the file, from gpkg_contents.
    private var tileTable: String? {
        features.contents.first { $0.dataType == "tiles" }?.tableName
    }

    /// The feature tables to draw, in gpkg_contents order.
    private var shownFeatureTables: [String] {
        features.contents.map(\.tableName).filter { features.featureTables.contains($0) && !hidden.contains($0) }
    }
}

/// A tapped feature: its table, and its name when it has one.
private struct GeoPackageFeatureInfo: View {
    let feature: VectorTileFeature

    /// The attribute that reads as the feature's name: GSI's `knj` (a
    /// label's text) or a `name`; nil when it has neither.
    private var name: String? {
        for property in feature.properties where ["knj", "name"].contains(property.name.lowercased()) {
            if case let .text(text) = property.value, !text.isEmpty { return text }
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(feature.sourceLayer) #\(feature.id.map(String.init) ?? "-")")
                .font(.caption.bold())
            if let name {
                Text(name).font(.caption)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("geopackage-feature-info")
    }
}
