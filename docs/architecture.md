# Architecture — Time Zone Compare

## Guiding Principles

- **Single source of truth** — One `@Observable` view model owns all mutable state.
- **Thin views** — Views read state and call methods; no business logic in view bodies.
- **Protocol-based services** — Location and search services hide behind protocols so views never touch CLLocationManager or MKLocalSearchCompleter directly.
- **No third-party dependencies** — Apple frameworks only.

---

## Module Structure

All Swift files live under the `time-zone-compare/` target. Organised by folder group (flat within each group — no nested sub-packages).

```
time-zone-compare/
├── App/
│   └── TimeZoneCompareApp.swift        # @main entry point
│
├── Models/
│   ├── LocationInfo.swift              # Location value type
│   ├── SearchField.swift               # .home | .compare enum
│   └── SearchResult.swift              # City search result value type
│
├── ViewModels/
│   └── CompareViewModel.swift          # Central @Observable state
│
├── Views/
│   ├── CompareView.swift               # Root screen (replaces ContentView)
│   ├── ClockView.swift                 # Large time display
│   ├── GlobeView.swift                 # UIViewRepresentable wrapping SCNView
│   ├── LocationSearchBar.swift         # Text field + results list
│   └── TimeScrubberView.swift          # Scrubber + daylight bars
│
├── Services/
│   ├── LocationService.swift           # CLLocationManager + reverse geocoding
│   └── CitySearchService.swift         # MKLocalSearchCompleter + MKLocalSearch
│
├── Globe/
│   ├── GlobeController.swift           # Facade — single entry point for all globe mutations
│   ├── GlobeSceneBuilder.swift         # SceneKit scene setup (sphere, camera, lighting)
│   ├── GlobeOverlays.swift             # Pins, dashed arc geometry
│   └── DayNightShader.metal            # Fragment shader for terminator
│
└── Assets.xcassets/
    ├── earth_diffuse                   # Earth texture map
    └── earth_normal                    # (optional) normal map for relief
```

**19 files total.** Each file has a single responsibility. No file should exceed ~200 lines in the MVP.

> **Name note:** The scrubber view is called `TimeScrubberView`, not `TimelineView`, to avoid collision with SwiftUI's built-in `TimelineView` type.

### Why flat groups, not Swift packages?

For a single-target app this size, folder groups inside Xcode are sufficient. Introducing local SPM packages adds build complexity with no real benefit until the codebase grows beyond ~40 files.

---

## Data Model

### `LocationInfo`

```swift
struct LocationInfo: Identifiable, Equatable, Codable {
    let id: UUID
    let name: String                     // "Tokyo, Japan"
    let latitude: Double
    let longitude: Double
    let timeZoneIdentifier: String       // "Asia/Tokyo"

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Returns nil if the identifier is invalid. Callers must handle this —
    /// the view model treats nil as an error and shows a fallback message.
    var timeZone: TimeZone? {
        TimeZone(identifier: timeZoneIdentifier)
    }
}
```

`CLLocationCoordinate2D` and `TimeZone` aren't `Codable` out of the box, so the struct stores primitives and exposes computed properties. This keeps persistence trivial.

`timeZone` is optional rather than silently falling back to `.current`. If a persisted identifier becomes invalid (OS update, corrupted data), the view model detects it and prompts the user to re-select the location instead of showing wrong times.

### `SearchField`

```swift
enum SearchField: Hashable {
    case home
    case compare
}
```

Used to track which search box is active so the view model routes results correctly.

### `SearchResult`

```swift
struct SearchResult: Identifiable, Hashable {
    let id: UUID
    let title: String           // "Tokyo"
    let subtitle: String        // "Japan"
    let mapItemIdentifier: String  // MKMapItem token for resolve step
}
```

This is a plain value type — no MapKit imports. `CitySearchService` maps `MKLocalSearchCompletion` into `SearchResult` internally and stores the identifier needed to resolve full coordinates later. Views can display and diff this type without touching MapKit.

---

## State Management

### Single `@Observable` View Model

```
┌──────────────────────────────────────────────────┐
│              CompareViewModel                     │
│  (@Observable, owned by CompareView)             │
│                                                  │
│  State:                                          │
│   homeLocation: LocationInfo?                    │
│   compareLocation: LocationInfo?                 │
│   selectedDate: Date                             │
│   isScrubbing: Bool                              │
│   activeSearchField: SearchField?                │
│   homeSearchText: String                         │
│   compareSearchText: String                      │
│   searchResults: [SearchResult]                  │
│   isSearching: Bool                              │
│   errorMessage: String?                          │
│                                                  │
│  Computed:                                       │
│   formattedHomeTime: String                      │
│   formattedCompareTime: String                   │
│   timeDifferenceLabel: String                    │
│   globeFocusCoordinate: CLLocationCoordinate2D   │
│                                                  │
│  Methods:                                        │
│   startLocationUpdates() async                   │
│   search(text:for:) async                        │
│   selectResult(_:for:)                           │
│   clearCompareLocation()                         │
│   scrub(to:)                                     │
│   resetToNow()                                   │
│   save()                                         │
│                                                  │
└──────────────┬───────────────────────────────────┘
               │ owns (injected via init)
       ┌───────┴────────┐
       │                │
  LocationService   CitySearchService
  (protocol)        (protocol)
```

Each search field has its own text property (`homeSearchText`, `compareSearchText`) so partial input is preserved when the user switches focus between fields.

### Ownership & Service Injection

```swift
@main
struct TimeZoneCompareApp: App {
    var body: some Scene {
        WindowGroup {
            CompareView()
        }
    }
}

struct CompareView: View {
    @State private var viewModel = CompareViewModel()
    // ...
}
```

`CompareViewModel` takes service protocols in its initialiser:

```swift
@Observable
final class CompareViewModel {
    init(
        locationService: any LocationProviding = LocationService(),
        searchService: any CitySearchProviding = CitySearchService()
    ) { ... }
}
```

Default arguments create production services. Previews and tests pass stubs:

```swift
#Preview {
    CompareView(viewModel: CompareViewModel(
        locationService: StubLocationService(),
        searchService: StubCitySearchService()
    ))
}
```

This means `CompareView` needs an init that accepts an optional view model for previews, while the default zero-arg init creates the production instance.

### How child views access state

| View | Receives |
|---|---|
| `ClockView` | `time: Date`, `timeZone: TimeZone`, `locationName: String` (value params) |
| `GlobeView` | `homeCoordinate`, `compareCoordinate`, `selectedDate` (value params — updates globe imperatively) |
| `LocationSearchBar` | `text: Binding<String>`, `results: [SearchResult]`, `onSelect` callback, `onClear` callback |
| `TimeScrubberView` | `homeTimeZone`, `compareTimeZone`, `selectedDate: Binding<Date>` |

Child views are **dumb** — they receive values and bindings, not the whole view model. This keeps previews simple and responsibilities clear.

### Task Lifecycle

Location streaming is started via a `.task` modifier on `CompareView`, not in `CompareViewModel.init()`. SwiftUI cancels the task automatically when the view is removed, preventing leaks.

```swift
struct CompareView: View {
    @State private var viewModel = CompareViewModel()

    var body: some View {
        // ...
        .task {
            await viewModel.startLocationUpdates()
        }
    }
}
```

`startLocationUpdates()` consumes the `AsyncStream<CLLocation>` from `LocationProviding`. When SwiftUI cancels the `.task`, the stream's continuation finishes and `CLLocationManager` stops.

### Timer for live clock

When the user is not scrubbing, `selectedDate` tracks real time. A SwiftUI `TimelineView(.everyMinute)` in `CompareView` updates `selectedDate` each minute. When `isScrubbing` is true, the timer write is suppressed until the user calls `resetToNow()`.

> The SwiftUI `TimelineView` is only used here as a scheduling mechanism — the custom scrubber component is named `TimeScrubberView` to avoid confusion.

---

## Navigation

**There is no navigation.** The MVP is a single screen (`CompareView`). No `NavigationStack`, no sheets, no tabs.

The only overlay is the search results list, which appears conditionally within `CompareView` when `activeSearchField != nil && !searchResults.isEmpty`. This is a simple `if` / overlay in the view body — no routing needed.

### Keyboard & Search Results Layout

When a search field is focused, the keyboard pushes up the content. The search results list must remain visible between the search field and the keyboard. Use `.safeAreaInset(edge: .bottom)` or anchor the search section near the bottom of the screen so results have room to appear above the keyboard without fighting the `ScrollView` content insets.

If future versions add settings or saved comparisons, a `NavigationStack` can wrap `CompareView` at that point.

---

## Persistence Strategy

### What to persist

| Data | Storage | Reason |
|---|---|---|
| Last home location | `UserDefaults` (single `Codable` value) | So the app shows something meaningful before location resolves on next launch |
| Last compare location | `UserDefaults` (single `Codable` value) | Restores previous comparison on relaunch |

### What NOT to persist

- `selectedDate` — always resets to `Date()` on launch.
- Search history — not needed for MVP.
- Globe rotation — resets to home location on launch.

### Implementation

```swift
extension UserDefaults {
    private enum Keys {
        static let homeLocation = "homeLocation"
        static let compareLocation = "compareLocation"
    }

    var savedHomeLocation: LocationInfo? {
        get { decode(LocationInfo.self, forKey: Keys.homeLocation) }
        set { encode(newValue, forKey: Keys.homeLocation) }
    }

    var savedCompareLocation: LocationInfo? {
        get { decode(LocationInfo.self, forKey: Keys.compareLocation) }
        set { encode(newValue, forKey: Keys.compareLocation) }
    }

    private func encode<T: Encodable>(_ value: T?, forKey key: String) {
        set(try? JSONEncoder().encode(value), forKey: key)
    }

    private func decode<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
```

The view model loads saved locations in `init`, but does **not** use `didSet` to write back. Instead, an explicit `save()` method writes both locations. This avoids a redundant write-back cycle during init when the properties are first populated from disk.

```swift
// Called after selectResult(_:for:), clearCompareLocation(), etc.
func save() {
    UserDefaults.standard.savedHomeLocation = homeLocation
    UserDefaults.standard.savedCompareLocation = compareLocation
}
```

Two small JSON blobs in UserDefaults — no Core Data, no SwiftData, no files.

---

## Service Protocols

```swift
protocol LocationProviding: Sendable {
    func requestPermission()
    var locationStream: AsyncStream<CLLocation> { get }
    func reverseGeocode(_ location: CLLocation) async throws -> LocationInfo
}

protocol CitySearchProviding: Sendable {
    func search(query: String) async throws -> [SearchResult]
    func resolve(_ result: SearchResult) async throws -> LocationInfo
}
```

`CompareViewModel` depends on these protocols. In production, `LocationService` and `CitySearchService` conform to them. In previews and tests, stubs return canned data.

`resolve(_:)` uses the `mapItemIdentifier` stored in `SearchResult` to call `MKLocalSearch` and `CLGeocoder`, returning a fully resolved `LocationInfo`. The MapKit dependency stays inside `CitySearchService` — no MapKit types leak into models or views.

---

## Globe Architecture

The `Globe/` folder is a self-contained rendering subsystem. `GlobeController` is the single facade — `GlobeView` talks only to it.

```
GlobeView (UIViewRepresentable)
    │
    └── GlobeController (class, not @Observable)
            │
            ├── GlobeSceneBuilder   — creates SCNScene, sphere, camera, lights
            ├── GlobeOverlays       — pin nodes, dashed arc geometry
            └── DayNightShader      — Metal fragment shader uniforms
```

### `GlobeController`

```swift
final class GlobeController {
    let scnView: SCNView              // created once, reused across SwiftUI updates

    func centerOn(_ coordinate: CLLocationCoordinate2D, animated: Bool)
    func showArc(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D)
    func removeArc()
    func updateDayNight(for date: Date)
    func applyRotation(delta: CGSize)  // drag gesture
}
```

Key rules:
- `SCNView` is created once in `GlobeController.init()` and returned in `makeUIView`. It is **never recreated** by SwiftUI.
- `GlobeView.updateUIView` calls `GlobeController` methods imperatively. No SwiftUI body diffing drives the scene.
- The day/night shader uniform is updated via direct `SCNNode.geometry.firstMaterial` property writes — these go straight to SceneKit's render thread, bypassing SwiftUI entirely.

### `GlobeView` as `UIViewRepresentable`

```swift
struct GlobeView: UIViewRepresentable {
    let controller: GlobeController
    let homeCoordinate: CLLocationCoordinate2D?
    let compareCoordinate: CLLocationCoordinate2D?
    let selectedDate: Date

    func makeUIView(context: Context) -> SCNView {
        controller.scnView   // reuse the single instance
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        controller.updateDayNight(for: selectedDate)
        // ... update pins, arc, etc.
    }
}
```

The `GlobeController` instance is held as `@State` in `CompareView` so it survives SwiftUI view re-evaluation:

```swift
struct CompareView: View {
    @State private var viewModel = CompareViewModel()
    @State private var globeController = GlobeController()
    // ...
}
```

### Throttling during scrub

During timeline scrubbing, `selectedDate` changes on every drag frame. Clock labels are cheap to update, but globe shader + arc recalculations are not. `GlobeView.updateUIView` should throttle expensive operations:

- **Day/night shader** — update at most once per second during scrubbing (the terminator moves slowly).
- **Pin positions / arc** — only update when locations change, not on date changes.
- **Clock labels** — update on every frame (text diffing is fast).

---

## Threading Model

- **Main actor** — `CompareViewModel` and all views run on `@MainActor`.
- **Async services** — `LocationService` and `CitySearchService` do their work in async methods. Results are delivered on `@MainActor` via `await`.
- **SceneKit** — Renders on its own thread. `GlobeController` sets node properties on the main thread via `updateUIView`; SceneKit picks them up on its render loop.
- **Metal shader** — Runs on the GPU. Uniform values (sun position, time) are set on `SCNMaterialProperty` from the main thread.

No manual `DispatchQueue` usage. No Combine.

---

## Error Handling

Errors are shown inline, never as alerts. The view model exposes an optional `errorMessage: String?` that `CompareView` displays as a subtle text label when non-nil.

| Failure | Behaviour |
|---|---|
| Location permission denied | Home search box is empty and editable. No error banner — this is a normal state. |
| Reverse geocoding fails | `errorMessage` = "Couldn't detect your city. Search manually." Home search box is editable. |
| City search network error | `errorMessage` = "Search unavailable. Check your connection." Results list is empty. |
| `SearchResult` resolve fails | `errorMessage` = "Couldn't load that location. Try another." Selection is discarded. |
| Invalid `timeZoneIdentifier` from persistence | Saved location is discarded. Home search box reverts to empty/auto-detect. |

`errorMessage` is cleared automatically when the user starts a new search or selects a new result.

No retry loops. No automatic retry. The user corrects by searching again or waiting for connectivity.
