import GoogleMaps
import MapConductorForHERE
import MapConductorForTomTom
import MapConductorForMapTiler
import MapConductorCore
import MapConductorForGoogleMaps
import MapConductorForMapLibre
import MapConductorForMapKit
import MapConductorForMapbox
import MapConductorForArcGIS
import MapConductorForLongdo
import MapConductorForOpenMobileMaps
import MapConductorForMappls
import SwiftUI
import UIKit

struct PolygonClickMapPage: View {
    let onToggleSidebar: () -> Void

    @State private var provider: MapProvider
    @StateObject private var viewModel: PolygonClickPageViewModel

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

    init(onToggleSidebar: @escaping () -> Void = {}) {
        self.onToggleSidebar = onToggleSidebar
        let vm = PolygonClickPageViewModel()
        _viewModel = StateObject(wrappedValue: vm)
        _provider = State(initialValue: MapProvider.initial())
        _googleState = StateObject(wrappedValue: GoogleMapViewState(cameraPosition: vm.initCameraPosition))
        _mapLibreState = StateObject(
            wrappedValue: MapLibreViewState(
                mapDesignType: MapLibreDesign.DemoTiles,
                cameraPosition: vm.initCameraPosition
            )
        )
        _mapKitState = StateObject(
            wrappedValue: MapKitViewState(
                mapDesignType: MapKitMapDesign.Standard,
                cameraPosition: vm.initCameraPosition
            )
        )
        _mapboxState = StateObject(
            wrappedValue: MapboxViewState(
                cameraPosition: vm.initCameraPosition
            )
        )
        _arcGISState = StateObject(
            wrappedValue: ArcGISMapViewState(
                mapDesignType: ArcGISDesign.OsmStandard,
                cameraPosition: vm.initCameraPosition
            )
        )
        _hereState = StateObject(
            wrappedValue: HereMapViewState(
                mapDesignType: HereMapDesign.NormalDay,
                cameraPosition: vm.initCameraPosition
            )
        )
        _tomTomState = StateObject(
            wrappedValue: TomTomMapViewState(
                mapDesignType: TomTomMapDesign.Standard,
                cameraPosition: vm.initCameraPosition
            )
        )
        _mapTilerState = StateObject(
            wrappedValue: MapTilerViewState(
                mapDesignType: MapTilerDesign.Streets,
                cameraPosition: vm.initCameraPosition
            )
        )
        _longdoState = StateObject(
            wrappedValue: LongdoViewState(
                mapDesignType: LongdoDesign.Normal,
                cameraPosition: vm.initCameraPosition
            )
        )
        _openMobileMapsState = StateObject(
            wrappedValue: OpenMobileMapsViewState(
                mapDesignType: OpenMobileMapsDesign.openStreetMap,
                cameraPosition: vm.initCameraPosition
            )
        )
        _mapplsState = StateObject(
            wrappedValue: MapplsViewState(
                mapDesignType: MapplsDesign.Default,
                cameraPosition: vm.initCameraPosition
            )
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
                    mapplsState: mapplsState,
                    onMapClick: viewModel.onMapClicked
                ) {
                    { () -> MapViewContent in
                        var content = MapViewContent()
                        content.polygons = california.map { points in
                            Polygon(
                                points: points,
                                strokeColor: UIColor.red.withAlphaComponent(0.7),
                                strokeWidth: 3.0,
                                fillColor: UIColor.blue.withAlphaComponent(0.4),
                                onClick: viewModel.onPolygonClicked
                            )
                        }
                        if let marker = viewModel.markerState {
                            content.markers = [Marker(state: marker)]
                            content.infoBubbles = [
                                InfoBubble(marker: marker) {
                                    Text(viewModel.message)
                                        .foregroundColor(.black)
                                        // UI テスト（OverlayClickUITests）が読む。
                                        .accessibilityIdentifier("polygonClickResult")
                                }
                            ]
                        }
                        return content
                    }()
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Polygon Example")
                        .font(.headline)
                        .foregroundColor(.primary)

                    Text("Tap inside & outside the polygon!")
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    // 実機テストがカスケードの配送先を読むための出力。
                    // InfoBubble の中身ではなくここを読む（InfoBubble の描画が
                    // 効いているかどうかとは独立に、配送だけを見たいため）。
                    Text(viewModel.cascadeReadout)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("cascadeReadout")
                }
                .padding(16)
                .background(Color(UIColor.systemBackground).opacity(0.95))
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.2), radius: 8, x: 0, y: 4)
                .padding(.leading, 16)
                .padding(.bottom, 16)
            }
        }
    }
}
