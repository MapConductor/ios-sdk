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
import SwiftUI

/**
 Shows the tile table of a GeoPackage on whichever map is chosen.

 The file is aerial photographs of the area around Tokyo Station, 3 km
 square: 63 tiles at zooms 11-16 in a 2.4 MB GeoPackage, JPEG inside and PNG
 at the edges, where the photo ends. Made with GDAL from GSI's seamless aerial
 photo tiles, with an alpha band added (`gdalbuildvrt -addalpha`) so the edges
 are transparent rather than black. It ships with the app and is read where
 it lies, a page at a time; a remote file (`https://…/x.gpkg`) is read the
 same way with HTTP Range requests.

 react-sdk's and android-sdk's `GeoPackagePage` are the same page, with the
 same file.
 */
struct GeoPackagePage: View {
    let onToggleSidebar: () -> Void

    @State private var provider: MapProvider
    @State private var opacity: Double = 1.0
    @State private var message: String?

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
                    mapplsState: mapplsState
                ) {
                    if let file = Self.file {
                        GeoPackageRasterLayer(
                            url: file.path,
                            opacity: opacity,
                            attribution: Self.attribution,
                            onError: { error in
                                message = "the GeoPackage could not be shown: \(error)"
                            }
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("GeoPackage")
                        .font(.headline)
                    Text("Opacity: \(String(format: "%.2f", opacity))")
                        .font(.subheadline)
                    Slider(value: $opacity, in: 0.0 ... 1.0)
                        .accessibilityIdentifier("geopackage-opacity")
                    Text("Tiles read from a .gpkg on the device, a page at a time")
                        .font(.caption)
                        .foregroundColor(.secondary)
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
    }
}
