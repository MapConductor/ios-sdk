import Foundation
import MapConductorCore
import UIKit

/**
 Rectangles around Tokyo Station.

 The orange rectangle follows its two corner markers: dragging one assigns
 new bounds to the same `RectangleState`, which reshapes it in place. The
 grid to the east is one `Rectangles` of 100 cells; tapping a cell toggles
 its colour. android-sdk's `RectanglePage` is the same page.
 */
@MainActor
final class RectanglePageViewModel: ObservableObject {
    @Published private(set) var message = "drag SW/NE, or tap a cell of the grid"

    let initCameraPosition = MapCameraPosition(
        position: GeoPoint(latitude: 35.6812, longitude: 139.7671),
        zoom: 14.0
    )

    let area: RectangleState
    let swMarker: MarkerState
    let neMarker: MarkerState
    let grid: [RectangleState]

    private static let cellOff = UIColor(red: 0x25 / 255, green: 0x63 / 255, blue: 0xEB / 255, alpha: 0.2)
    private static let cellOn = UIColor(red: 0x25 / 255, green: 0x63 / 255, blue: 0xEB / 255, alpha: 0.8)
    /// The cells that are on.
    private var on: Set<String> = []

    init() {
        let orange = UIColor(red: 0xEA / 255, green: 0x58 / 255, blue: 0x0C / 255, alpha: 1)
        let sw = GeoPoint(latitude: 35.6745, longitude: 139.7580)
        let ne = GeoPoint(latitude: 35.6855, longitude: 139.7720)
        area = RectangleState(
            bounds: GeoRectBounds(southWest: sw, northEast: ne),
            id: "area",
            strokeColor: orange,
            strokeWidth: 3,
            fillColor: orange.withAlphaComponent(0.2)
        )
        swMarker = Self.corner("rect-sw", "SW", UIColor(red: 0x1D / 255, green: 0x4E / 255, blue: 0xD8 / 255, alpha: 1), sw)
        neMarker = Self.corner("rect-ne", "NE", UIColor(red: 0xB9 / 255, green: 0x1C / 255, blue: 0x1C / 255, alpha: 1), ne)

        let step = 0.0009
        let navy = UIColor(red: 0x1E / 255, green: 0x3A / 255, blue: 0x8A / 255, alpha: 1)
        grid = (0..<100).map { i in
            let row = i / 10
            let col = i % 10
            let south = 35.6705 + Double(row) * step
            let west = 139.7740 + Double(col) * step
            return RectangleState(
                bounds: GeoRectBounds(
                    southWest: GeoPoint(latitude: south, longitude: west),
                    northEast: GeoPoint(latitude: south + step * 0.9, longitude: west + step * 0.9)
                ),
                id: "cell-\(row)-\(col)",
                strokeColor: navy,
                strokeWidth: 1,
                fillColor: Self.cellOff
            )
        }

        area.onClick = { [weak self] event in
            self?.message = String(
                format: "area tapped at %.4f, %.4f", event.clicked.latitude, event.clicked.longitude
            )
        }
        for cell in grid {
            cell.onClick = { [weak self] event in self?.toggle(event.state) }
        }
        for marker in [swMarker, neMarker] {
            marker.onDrag = { [weak self] in self?.cornerMoved($0) }
            marker.onDragEnd = { [weak self] in self?.cornerMoved($0) }
        }
    }

    private func toggle(_ cell: RectangleState) {
        let isOn = on.remove(cell.id) == nil
        if isOn { on.insert(cell.id) }
        cell.fillColor = isOn ? Self.cellOn : Self.cellOff
        message = "cell \(cell.id) \(isOn ? "on" : "off")"
    }

    /// Reshapes the same rectangle: its bounds are assigned, not replaced.
    private func cornerMoved(_ dragged: MarkerState) {
        guard let sw = area.bounds.southWest, let ne = area.bounds.northEast else { return }
        let point = GeoPoint(latitude: dragged.position.latitude, longitude: dragged.position.longitude)
        let (a, b) = dragged.id == "rect-sw" ? (point, ne) : (sw, point)
        area.bounds = GeoRectBounds(
            southWest: GeoPoint(latitude: min(a.latitude, b.latitude), longitude: min(a.longitude, b.longitude)),
            northEast: GeoPoint(latitude: max(a.latitude, b.latitude), longitude: max(a.longitude, b.longitude))
        )
    }

    /// A draggable corner of the orange rectangle.
    private static func corner(_ id: String, _ label: String, _ color: UIColor, _ position: GeoPoint) -> MarkerState {
        MarkerState(
            position: position,
            id: id,
            icon: DefaultMarkerIcon(fillColor: color, strokeColor: .white, label: label, labelTextColor: .white),
            clickable: false,
            draggable: true
        )
    }
}
