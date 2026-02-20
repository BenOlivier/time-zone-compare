# ADR-003: Data Model Strategy — Codable Value Types with Primitive Storage

## Status

Accepted

## Context

The app works with two kinds of data: locations the user has selected (home + comparison) and transient search results. We need to decide how to model these, how to persist them, and how to keep framework types (CoreLocation, MapKit) from leaking into views.

Options considered:

1. **Codable structs storing primitives** — `LocationInfo` stores `latitude: Double`, `longitude: Double`, `timeZoneIdentifier: String`. Computed properties expose `CLLocationCoordinate2D` and `TimeZone`. Persisted as JSON in UserDefaults.
2. **Codable structs wrapping framework types** — store `CLLocationCoordinate2D` and `TimeZone` directly, with custom `Codable` conformance.
3. **SwiftData / Core Data models** — `@Model` classes with managed persistence.
4. **No persistence** — re-detect location on every launch, don't remember the comparison.

## Decision

**Option 1: Codable structs with primitive fields.** Two model types:

- `LocationInfo` — resolved location with coordinates and time zone identifier.
- `SearchResult` — city name and an opaque `mapItemIdentifier` string for the resolve step.

Both are value types (`struct`), `Identifiable`, `Equatable`, and `Codable` with zero custom encoding.

Persistence is two JSON blobs in `UserDefaults` (home location + compare location), written by an explicit `save()` method on the view model.

## Rationale

**Why primitives over framework types:**
- `CLLocationCoordinate2D` is not `Codable` or `Equatable`. Storing `latitude`/`longitude` as `Double` gives us both conformances for free with zero boilerplate.
- `TimeZone` is not `Codable`. Storing the identifier as a `String` makes encoding/decoding trivial.
- Computed properties (`coordinate`, `timeZone`) provide the framework types where needed. The cost is a property access, not a conversion.

**Why `timeZone` returns `TimeZone?` (not a fallback):**
- A silent fallback to `.current` would show plausible but wrong times if a persisted identifier becomes invalid. An optional forces callers to handle the failure — the view model discards the saved location and asks the user to re-select.

**Why `SearchResult` stores `mapItemIdentifier` (not `MKLocalSearchCompletion`):**
- `MKLocalSearchCompletion` is a class, not `Hashable`, not `Codable`, and imports MapKit. Storing it would force MapKit into models and break `Hashable` conformance.
- `mapItemIdentifier` is a plain `String` that `CitySearchService` uses internally to call `MKLocalSearch`. MapKit stays inside the service layer.

**Why UserDefaults over SwiftData:**
- We persist exactly two small objects. SwiftData introduces a model container, migration strategy, and `@Model` class semantics — all overhead for two JSON blobs.
- UserDefaults is synchronous, requires no setup, and works in previews and unit tests without a backing store.
- If the app later needs to persist search history or favourites (a list of `LocationInfo`), migrating to SwiftData is straightforward: the struct fields map directly to `@Model` properties.

**Why not no persistence:**
- Without persistence, the app shows a blank state on every cold launch until location resolves (~1-2 seconds). Saving the last locations means the previous comparison appears instantly while fresh data loads in the background.

**Why explicit `save()` over `didSet`:**
- `didSet` on `homeLocation` / `compareLocation` fires during `init` when loading saved values from disk, causing a redundant write-back. An explicit `save()` method called after user-initiated changes avoids this.

## Consequences

- **Models are plain, testable, and framework-free.** Any file can import and use `LocationInfo` without pulling in CoreLocation or MapKit.
- **Persistence is trivial.** Two `JSONEncoder().encode()` calls. No migration path needed for MVP.
- **Optional `timeZone` adds a nil check.** Every consumer of `LocationInfo.timeZone` must handle the `nil` case. This is a small cost for correctness.
- **`SearchResult` cannot be persisted meaningfully.** The `mapItemIdentifier` is a session token from MapKit, not a stable identifier. Search results are transient by design — this is fine for MVP but means "recent searches" would need a different storage approach if added later.
- **Upgrade path is clear.** If the data model grows, `LocationInfo` fields map 1:1 to SwiftData `@Model` properties. The migration is mechanical, not architectural.
