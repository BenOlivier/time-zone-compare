# ADR-001: State Management — Single @Observable View Model

## Status

Accepted

## Context

The app has one screen with tightly coupled state: two locations, a shared selected date, search text for two fields, search results, and a scrubbing flag. Every piece of state affects multiple child views (clock, globe, timeline, search bars). We need to choose how to structure and own this state.

Options considered:

1. **Single `@Observable` view model owned by the root view** — one `CompareViewModel` holds all state, child views receive values and bindings.
2. **Multiple `@Observable` models** — separate observable objects for search, timeline, and globe, composed together or passed independently.
3. **Pure `@State` / `@Binding` in views** — no view model class, state lives directly in SwiftUI view structs.
4. **TCA (The Composable Architecture)** — third-party unidirectional data flow.

## Decision

**Option 1: Single `@Observable` view model.**

`CompareView` owns a `CompareViewModel` via `@State`. Child views receive only the values and bindings they need — never the whole view model. Services are injected via protocol parameters with production defaults.

```swift
struct CompareView: View {
    @State private var viewModel = CompareViewModel()
}
```

## Rationale

**Why single view model:**
- The state is small (~10 properties) and interconnected. Scrubbing the timeline updates the clock, the globe shader, and the daylight bars simultaneously. Splitting this across multiple objects creates synchronisation complexity with no benefit at this scale.
- `@Observable` (Observation framework) tracks property-level access. Only views that read `selectedDate` re-evaluate when it changes — the granularity is sufficient without splitting into sub-models.
- One object is straightforward to test: inject stub services, call methods, assert state.

**Why not multiple models:**
- Adds coordination overhead. `selectedDate` would need to live in one model and be observed by two others, requiring either shared references or a pub-sub mechanism. Premature for ~10 properties.
- If the view model grows past ~20 properties, this decision should be revisited. The escape hatch is extracting a `SearchState` or `TimelineState` as composed `@Observable` objects inside the main view model.

**Why not pure @State/@Binding:**
- Business logic (geocoding, search debouncing, time formatting) doesn't belong in view bodies. A view model provides a clear home for it.
- Previews need stub data. With pure view state, every preview must reconstruct the full state graph manually.

**Why not TCA:**
- Violates the "no third-party dependencies" constraint.
- The app has one screen with no navigation. Unidirectional architecture adds ceremony (reducers, actions, effects) that doesn't pay for itself here.

## Consequences

- **All mutable state lives in one place.** Easy to reason about, easy to debug.
- **Risk: view model grows.** If features are added (favourites, multiple comparisons), the single class becomes a god object. Mitigation: extract composed sub-models when any concern exceeds ~5 properties.
- **Child views stay dumb.** They receive value types and closures, making them reusable and independently previewable.
- **Service injection via init.** Previews pass `StubLocationService()` / `StubCitySearchService()`. Tests do the same.
- **Task lifecycle tied to SwiftUI.** Location streaming starts in a `.task` modifier, not in `init()`. SwiftUI handles cancellation.
