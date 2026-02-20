# MVP Specification — Time Zone Compare

## User Problem

People scheduling across time zones constantly do mental arithmetic: "If it's 3pm here, what time is it in Tokyo?" This is error-prone, especially across daylight-saving boundaries. They need a fast, visual way to compare two locations' clocks and scrub through the day to find overlapping hours.

## Use Cases

1. **Quick compare** — User opens the app, sees their local time, searches for a second city, and immediately sees the time difference.
2. **Meeting planning** — User scrubs the timeline to find a time that works in both locations (e.g. both within 9am–6pm).
3. **Travel awareness** — User rotates the 3D globe to visually understand where day/night falls and how far apart two locations are.
4. **Override home location** — User travelling abroad manually changes their "home" location to compare from a different base.

## Core Flows

### Flow 1 — Launch & Auto-detect

1. App launches, requests location permission.
2. Reverse-geocodes user coordinates to city name + time zone.
3. Displays local clock, globe centred on user location, and empty comparison state.

### Flow 2 — Search & Compare

1. User taps the second search box.
2. Types a city name; results appear as a list (MKLocalSearchCompleter).
3. User selects a result.
4. Globe animates to show both locations with a dashed arc connecting them.
5. Second clock appears; timeline populates with both time zones.

### Flow 3 — Scrub Timeline

1. User drags the scrubber on the timeline.
2. Both clocks update in real time to reflect the scrubbed hour.
3. Day/night shading on the globe updates to match the scrubbed time.

### Flow 4 — Change Home Location

1. User taps the first search box (pre-filled with current location).
2. Searches and selects a different city.
3. Home clock, globe position, and timeline update accordingly.

## Screens

### Single Screen — `CompareView`

The app is a single scrollable screen, top to bottom:

```
┌─────────────────────────────┐
│        12:34 PM             │  ← Large clock (home time)
│        London, UK           │  ← Home location label
├─────────────────────────────┤
│                             │
│       ┌───────────┐         │
│       │           │         │
│       │   3D      │         │  ← SceneKit globe, drag to rotate
│       │   Globe   │         │     Day/night shader
│       │           │         │     Dashed arc between pins
│       └───────────┘         │
│                             │
├─────────────────────────────┤
│  📍 London, UK         [x] │  ← Home location search box
│  🔍 Search a city...       │  ← Comparison location search box
├─────────────────────────────┤
│                             │
│  ◀ ━━━━━━━●━━━━━━━━━━━━ ▶  │  ← Draggable timeline scrubber
│   6am  9am  12pm  3pm  6pm │
│   LON  ███████████████      │  ← Daytime bar (home)
│   TYO     ██████████████    │  ← Daytime bar (comparison)
│                             │
└─────────────────────────────┘
```

**Overlay (conditional):** Search results list appears inline below the active search box when the user is typing.

## Data Model

```swift
/// A resolved location the user has picked
struct LocationInfo: Identifiable, Equatable {
    let id: UUID
    let name: String            // "Tokyo, Japan"
    let coordinate: CLLocationCoordinate2D
    let timeZone: TimeZone
}

/// Observable state driving the entire UI
@Observable
final class CompareViewModel {
    // Locations
    var homeLocation: LocationInfo?       // auto-detected or manually set
    var compareLocation: LocationInfo?    // user-searched

    // Timeline
    var selectedDate: Date               // current real time, or scrubbed time

    // Search
    var homeSearchText: String
    var compareSearchText: String
    var searchResults: [MKLocalSearchCompletion]
    var activeSearchField: SearchField?  // .home | .compare | nil

    // Globe
    var globeHeading: Double             // current rotation angle (drag gesture)

    // Derived
    var homeTime: Date { selectedDate }  // selectedDate in home TZ
    var compareTime: Date { selectedDate } // same instant, displayed in compare TZ
    var timeDifference: Int { ... }      // hours offset between the two zones
}

enum SearchField {
    case home, compare
}
```

### External Dependencies

| Dependency | Purpose |
|---|---|
| `CoreLocation` | User location + reverse geocoding |
| `MapKit` | `MKLocalSearchCompleter` for city search |
| `SceneKit` | 3D globe rendering |
| Metal shader | Day/night terminator on globe |
| `Foundation` `TimeZone` / `Calendar` | All time calculations |

No third-party dependencies.

## Acceptance Criteria

### Location Detection
- [ ] App requests location permission on first launch.
- [ ] Current city name and time zone are resolved and displayed within 2 seconds of granting permission.
- [ ] If permission denied, home search box is empty and editable; app remains functional.

### Globe
- [ ] 3D globe renders with an Earth texture.
- [ ] Globe centres on home location at launch.
- [ ] Drag gesture rotates the globe on its axis.
- [ ] Day/night terminator is visible via a custom shader, accurate to `selectedDate`.
- [ ] When a comparison location is selected, globe animates to show both pins.
- [ ] A dashed arc (great-circle path) connects the two location pins.

### Search
- [ ] Typing in either search box shows results from `MKLocalSearchCompleter`.
- [ ] Selecting a result resolves it to coordinates + `TimeZone` via `MKLocalSearch` + `CLGeocoder`.
- [ ] Home search box is pre-filled with detected location; clearing it allows manual entry.
- [ ] Comparison search box has placeholder text "Search a city...".

### Clock Display
- [ ] Large clock above the globe shows time formatted for the home time zone.
- [ ] Location name displayed beneath the clock.
- [ ] When a comparison location is selected, its time is visible (on the timeline or as a second label).

### Timeline
- [ ] Timeline spans a 24-hour window centred on the current hour.
- [ ] Horizontal bars indicate daylight hours (~6am–6pm) for each location.
- [ ] Dragging the scrubber updates `selectedDate`, both clocks, and the globe shader in real time.
- [ ] Releasing the scrubber keeps the selected time (does not snap back).

### Performance
- [ ] Globe renders at 60 fps on iPhone 15.
- [ ] Timeline scrubbing updates clocks with no perceptible lag.

### Edge Cases
- [ ] Handles half-hour and 45-minute offset time zones (e.g. India +5:30, Nepal +5:45).
- [ ] Handles locations on the date line (time difference > 12h or negative day offset).
- [ ] Works offline after initial location detection (search requires network).
