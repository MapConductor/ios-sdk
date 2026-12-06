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
import MapConductorPMTiles
import MapConductorVectorStyle
import SwiftUI

/**
 Reads PMTiles archives straight from a server, on whichever map is chosen.

 "Vector" draws a Protomaps basemap of Florence from a style whose source is
 a `pmtiles://` URL: handed to a map that draws styles itself, rasterised on
 the device for one that cannot. "Raster" shows USGS imagery of Mount Whitney
 through `PMTilesRasterLayer`. Both read only the ranges of the archive that
 the visible tiles need. android-sdk's `PMTilesPage` is the same page.

 "Download" keeps the area around the centre of the map on the device: for
 the vector archive an offline package (tiles, glyphs), for the raster one a
 small PMTiles archive cut out of the remote one. With "Airplane mode" on,
 only what was downloaded is drawn.

 For runs without a finger: `--pmtilesAirplane` starts in airplane mode, and
 `--pmtilesAutoDownload` presses Download once the map has settled, and
 `--pmtilesCenter <lat>,<lon>[,<zoom>]` starts somewhere else.
 */
struct PMTilesPage: View {
    let onToggleSidebar: () -> Void

    @State private var provider: MapProvider
    @State private var mode: Mode
    @State private var rasterMessage: String?
    @StateObject private var viewModel = PMTilesPageViewModel()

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

    enum Mode: String, CaseIterable, Identifiable {
        case vector
        case raster

        var id: String { rawValue }

        var label: String {
            switch self {
            case .vector: return "Vector (Florence)"
            case .raster: return "Raster (Mt. Whitney)"
            }
        }

        var caption: String {
            switch self {
            case .vector: return "MVT drawn on the device from a pmtiles:// source"
            case .raster: return "WebP tiles served as they are stored"
            }
        }

        var camera: MapCameraPosition {
            switch self {
            case .vector:
                return MapCameraPosition(
                    position: Self.launchCenter?.point ?? GeoPoint(latitude: 43.7696, longitude: 11.2558),
                    zoom: Self.launchCenter?.zoom ?? 14.0
                )
            case .raster:
                return MapCameraPosition(
                    position: Self.launchCenter?.point ?? GeoPoint(latitude: 36.5785, longitude: -118.2923),
                    zoom: Self.launchCenter?.zoom ?? 13.0
                )
            }
        }

        /// `--pmtilesCenter <lat>,<lon>[,<zoom>]` looks somewhere else, for a
        /// run that wants the edge of what was downloaded on screen.
        private static let launchCenter: (point: GeoPoint, zoom: Double?)? = {
            let args = ProcessInfo.processInfo.arguments
            guard let index = args.firstIndex(of: "--pmtilesCenter"), index + 1 < args.count else { return nil }
            let parts = args[index + 1].split(separator: ",").compactMap { Double($0) }
            guard parts.count == 2 || parts.count == 3 else { return nil }
            return (GeoPoint(latitude: parts[0], longitude: parts[1]), parts.count == 3 ? parts[2] : nil)
        }()

        /// `--pmtilesMode raster` starts on the imagery, for a run that wants it.
        static func fromLaunch() -> Mode {
            let args = ProcessInfo.processInfo.arguments
            if let index = args.firstIndex(of: "--pmtilesMode"), index + 1 < args.count,
               let mode = Mode(rawValue: args[index + 1])
            {
                return mode
            }
            return .vector
        }
    }

    init(onToggleSidebar: @escaping () -> Void = {}) {
        self.onToggleSidebar = onToggleSidebar
        let initialMode = Mode.fromLaunch()
        let camera = initialMode.camera
        _mode = State(initialValue: initialMode)
        _provider = State(initialValue: MapProvider.initial())
        _googleState = StateObject(wrappedValue: GoogleMapViewState(cameraPosition: camera))
        _mapLibreState = StateObject(
            wrappedValue: MapLibreViewState(mapDesignType: MapLibreDesign.DemoTiles, cameraPosition: camera))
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
            ZStack(alignment: .bottom) {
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
                    switch mode {
                    case .vector:
                        for layer in viewModel.layers {
                            RasterLayer(state: layer)
                        }
                    case .raster:
                        // The cut-out archive when there is one; offline
                        // without one there is nothing to show.
                        if let url = viewModel.rasterURL {
                            PMTilesRasterLayer(
                                url: url,
                                attribution: "USGS",
                                onError: { error in
                                    rasterMessage = "the archive could not be opened: \(error)"
                                }
                            )
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        ForEach(Mode.allCases) { entry in
                            Button(entry.label) { mode = entry }
                                .font(.caption)
                                .buttonStyle(.bordered)
                                .tint(mode == entry ? .accentColor : .gray)
                                .accessibilityIdentifier("pmtiles-\(entry.rawValue)")
                        }
                    }
                    HStack(spacing: 8) {
                        Button(viewModel.progress == nil ? "Download" : "Downloading\u{2026}") {
                            download()
                        }
                        .font(.caption)
                        .buttonStyle(.borderedProminent)
                        .disabled(viewModel.progress != nil || viewModel.airplane)
                        .accessibilityIdentifier("pmtiles-download")
                        Button(viewModel.airplane ? "\u{2708} Airplane mode ON" : "\u{2708} Airplane mode") {
                            viewModel.airplane.toggle()
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                        .tint(viewModel.airplane ? .accentColor : .gray)
                        .accessibilityIdentifier("pmtiles-airplane")
                        Button("Clear") { viewModel.clear(vector: mode == .vector) }
                            .font(.caption)
                            .buttonStyle(.bordered)
                            .disabled(
                                viewModel.progress != nil
                                    || (mode == .vector ? viewModel.offlinePackage == nil : viewModel.rasterOffline == nil)
                            )
                    }
                    Text(mode.caption)
                        .font(.caption2)
                        .foregroundColor(Color(red: 0x47 / 255, green: 0x55 / 255, blue: 0x69 / 255))
                    Text(viewModel.progress ?? viewModel.kept(vector: mode == .vector) ?? "nothing downloaded")
                        .font(.caption2)
                        .foregroundColor(Color(red: 0x47 / 255, green: 0x55 / 255, blue: 0x69 / 255))
                        .accessibilityIdentifier("pmtilesOffline")
                    Text(mode == .vector ? viewModel.status : "raster")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("pmtilesStatus")
                    if let message = viewModel.downloadMessage ?? (mode == .vector ? viewModel.message : rasterMessage) {
                        Text(message)
                            .font(.caption2)
                            .foregroundColor(Color(red: 0xB9 / 255, green: 0x1C / 255, blue: 0x1C / 255))
                    }
                }
                .padding(8)
                .background(Color(UIColor.systemBackground).opacity(0.95))
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.2), radius: 8, x: 0, y: 4)
                .padding(.horizontal, 8)
                .padding(.bottom, 28)
            }
        }
        .task(id: "\(provider)-\(mode)-\(directSupport != nil)-\(preferredTileSize ?? 0)-\(viewModel.airplane)-\(viewModel.offlinePackage?.manifest.createdAt ?? 0)") {
            await viewModel.show(
                vector: mode == .vector,
                support: directSupport,
                preferredTileSize: preferredTileSize
            )
        }
        // The archives cover a city and a mountain; going to each is part of
        // switching to it.
        .task(id: "\(provider)-\(mode)") {
            rasterMessage = nil
            currentState.moveCameraTo(cameraPosition: mode.camera, durationMillis: 0)
            // The Florence archive is a whole basemap, so the map's own is put
            // away for it -- on the maps that draw a style themselves the
            // archive becomes their basemap; elsewhere it is drawn on top of a
            // blank map. The imagery covers one mountain, and sits on the
            // map's basemap.
            if directSupport == nil {
                showProviderBasemap(currentState, visible: mode == .raster)
            }
        }
        // `--pmtilesAutoDownload`: Download, once the map has settled on the
        // mode's camera.
        .task(id: "auto-\(mode)") {
            guard ProcessInfo.processInfo.arguments.contains("--pmtilesAutoDownload"),
                  !viewModel.airplane
            else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            download()
        }
        .onDisappear {
            viewModel.dispose()
            showProviderBasemap(currentState, visible: true)
        }
    }

    /// Keeps the area around the map's centre, for the archive on screen.
    private func download() {
        let vector = mode == .vector
        let center = GeoPoint(
            latitude: currentState.cameraPosition.position.latitude,
            longitude: currentState.cameraPosition.position.longitude
        )
        Task { await viewModel.download(vector: vector, center: center) }
    }

    private var directSupport: VectorStyleSupport? {
        currentRegistry.get(VectorStyleSupportKey.self)
    }

    private var preferredTileSize: Int? {
        currentRegistry.get(RasterTilePreferenceKey.self)?.preferredTileSize
    }

    private var currentState: any MapViewStateProtocol & AnyObject {
        switch provider {
        case .googleMaps: return googleState
        case .mapLibre: return mapLibreState
        case .mapKit: return mapKitState
        case .mapbox: return mapboxState
        case .arcGIS, .arcGIS2D: return arcGISState
        case .here: return hereState
        case .tomTom: return tomTomState
        case .mapTiler: return mapTilerState
        case .longdo: return longdoState
        case .openMobileMaps: return openMobileMapsState
        case .mappls: return mapplsState
        }
    }

    private var currentRegistry: MutableMapServiceRegistry {
        switch provider {
        case .googleMaps: return googleState.serviceRegistry
        case .mapLibre: return mapLibreState.serviceRegistry
        case .mapKit: return mapKitState.serviceRegistry
        case .mapbox: return mapboxState.serviceRegistry
        case .arcGIS, .arcGIS2D: return arcGISState.serviceRegistry
        case .here: return hereState.serviceRegistry
        case .tomTom: return tomTomState.serviceRegistry
        case .mapTiler: return mapTilerState.serviceRegistry
        case .longdo: return longdoState.serviceRegistry
        case .openMobileMaps: return openMobileMapsState.serviceRegistry
        case .mappls: return mapplsState.serviceRegistry
        }
    }
}
