# Implementation Plan

## Approach

Build bottom-up: models first, then view model with stub services, then views one at a time. Each step produces files I create; you add them to Xcode and we run `./scripts/build.sh` to verify before moving on.

The globe and Metal shader are the hardest pieces — they come last so the rest of the app works without them (placeholder rectangle until then).

## Implementation Order

### Phase 1 — Models (no dependencies, pure Swift)

**Step 1: `LocationInfo.swift`**
```
Models/LocationInfo.swift
```
- Struct with `id`, `name`, `latitude`, `longitude`, `timeZoneIdentifier`
- `Identifiable`, `Equatable`, `Codable`
- Computed `coordinate` and `timeZone` (optional)
- Static preview helpers: `.london`, `.tokyo`

**Step 2: `SearchField.swift` + `SearchResult.swift`**
```
Models/SearchField.swift
Models/SearchResult.swift
```
- `SearchField`: enum with `.home`, `.compare`
- `SearchResult`: struct with `id`, `title`, `subtitle`, `mapItemIdentifier`
- Both `Hashable`

**Build gate:** Add files to Xcode, run `./scripts/build.sh`. Three files, zero imports beyond Foundation and CoreLocation.

---

### Phase 2 — Service Protocols + Stubs

**Step 3: Service protocols**
```
Services/LocationService.swift
Services/CitySearchService.swift
```
- `LocationProviding` protocol + `LocationService` skeleton (empty implementations that compile)
- `CitySearchProviding` protocol + `CitySearchService` skeleton
- `StubLocationService` and `StubCitySearchService` at the bottom of each file — return hardcoded London/Tokyo data, no network

**Build gate:** `./scripts/build.sh`

---

### Phase 3 — View Model

**Step 4: `CompareViewModel.swift`**
```
ViewModels/CompareViewModel.swift
```
- `@Observable`, `@MainActor`
- All state properties from the architecture doc
- Init takes protocol params with production defaults
- `startLocationUpdates()` — consumes `locationStream`, reverse-geocodes, sets `homeLocation`
- `search(text:for:)` — calls search service, populates `searchResults`
- `selectResult(_:for:)` — resolves to `LocationInfo`, sets home or compare location, calls `save()`
- `scrub(to:)` / `resetToNow()` — update `selectedDate` and `isScrubbing`
- `save()` — writes to UserDefaults
- Computed formatters: `formattedHomeTime`, `formattedCompareTime`, `timeDifferenceLabel`
- Load saved locations in `init`

**Build gate:** `./scripts/build.sh`

**Test gate:** `./scripts/test.sh` — unit tests for time formatting, offset calculation, save/load round-trip using stub services.

---

### Phase 4 — Views (incremental, one at a time)

**Step 5: `ClockView.swift`**
```
Views/ClockView.swift
```
- Takes `time: Date`, `timeZone: TimeZone`, `locationName: String`
- Large formatted time label, smaller location label beneath
- `#Preview` with static data

**Step 6: `LocationSearchBar.swift`**
```
Views/LocationSearchBar.swift
```
- Takes `text: Binding<String>`, `placeholder: String`, `results: [SearchResult]`, `onSelect`, `onClear`
- `TextField` with clear button
- Conditional results list below
- `#Preview` with hardcoded results

**Step 7: `TimeScrubberView.swift`**
```
Views/TimeScrubberView.swift
```
- Takes `homeTimeZone: TimeZone`, `compareTimeZone: TimeZone?`, `selectedDate: Binding<Date>`, `isScrubbing: Binding<Bool>`
- Horizontal slider or `DragGesture` on a custom track
- Hour labels along the bottom
- Coloured daylight bars for each time zone
- `#Preview`

**Step 8: `CompareView.swift`** (replaces `ContentView.swift`)
```
Views/CompareView.swift
```
- Owns `@State viewModel` and `@State globeController`
- VStack layout: `ClockView` → globe placeholder (coloured `RoundedRectangle`) → search bars → `TimeScrubberView`
- `.task { await viewModel.startLocationUpdates() }`
- SwiftUI `TimelineView(.everyMinute)` for live clock
- Wires all child views to view model state
- Conditional search results overlay
- Error message label

**Step 9: Update `TimeZoneCompareApp.swift`**
- Change body to show `CompareView()` instead of `ContentView()`

**Build gate:** `./scripts/build.sh`. The app should launch in the simulator with a working clock, search fields, and timeline — globe is a placeholder.

---

### Phase 5 — Real Services

**Step 10: `LocationService.swift`** (fill in the skeleton)
- `CLLocationManager` delegate via `AsyncStream` continuation
- `requestPermission()` → `.requestWhenInUseAuthorization()`
- `reverseGeocode()` → `CLGeocoder` → build `LocationInfo`

**Step 11: `CitySearchService.swift`** (fill in the skeleton)
- `MKLocalSearchCompleter` delegate via async wrapper
- `search()` → map completions to `[SearchResult]`
- `resolve()` → `MKLocalSearch` → `CLGeocoder` → `LocationInfo`

**Build gate + manual test:** Run in simulator. Grant location, verify home city appears. Search for a city, select it, verify times update.

---

### Phase 6 — Globe

**Step 12: `GlobeController.swift` + `GlobeSceneBuilder.swift`**
- Create `SCNScene` with a textured sphere (earth_diffuse asset needed)
- Camera positioned to see the full globe
- Ambient + directional lighting
- `centerOn()` rotates the sphere node

**Step 13: `GlobeView.swift`**
- `UIViewRepresentable` wrapping `controller.scnView`
- `updateUIView` calls controller methods imperatively
- Drag gesture → `controller.applyRotation(delta:)`

**Step 14: `GlobeOverlays.swift`**
- Pin nodes (small spheres on the globe surface)
- Dashed arc geometry (great-circle path between two coordinates)

**Step 15: `DayNightShader.metal`**
- Fragment shader that darkens the night side based on sun position
- Sun position computed from `selectedDate`
- `GlobeController.updateDayNight(for:)` sets the uniform

**Step 16: Replace globe placeholder in `CompareView`**
- Swap `RoundedRectangle` for `GlobeView(controller: globeController, ...)`

**Build gate:** `./scripts/build.sh`. Full app with 3D globe.

---

### Phase 7 — Persistence + Polish

**Step 17: UserDefaults extension**
- Can live in `Models/LocationInfo.swift` or a small `Services/Persistence.swift`
- Wire `save()` calls in view model after every location mutation

**Step 18: Edge cases**
- Test half-hour offsets (India, Nepal)
- Test date-line crossings
- Test location permission denied flow

---

## File Creation Order (for adding to Xcode)

| Step | Files | Depends on |
|---|---|---|
| 1 | `LocationInfo.swift` | — |
| 2 | `SearchField.swift`, `SearchResult.swift` | — |
| 3 | `LocationService.swift`, `CitySearchService.swift` | Step 1–2 |
| 4 | `CompareViewModel.swift` | Step 1–3 |
| 5 | `ClockView.swift` | Step 1 |
| 6 | `LocationSearchBar.swift` | Step 2 |
| 7 | `TimeScrubberView.swift` | Step 1 |
| 8 | `CompareView.swift` | Step 4–7 |
| 9 | Update `TimeZoneCompareApp.swift` | Step 8 |
| 10–11 | Fill service skeletons | Step 3 |
| 12–16 | Globe files | Step 8 |
| 17 | Persistence | Step 4 |

## What's Deferred

- Earth texture assets (needed at step 12 — can use a solid colour sphere until then)
- Normal map (optional, skip for MVP)
- Inertial rotation on globe (nice-to-have, not in acceptance criteria)
- Search debouncing (add if search feels spammy, simple `Task.sleep` in view model)
