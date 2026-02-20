# ADR-002: Navigation Approach — No Navigation Stack

## Status

Accepted

## Context

The MVP is a single-screen app: clock, globe, two search fields, and a timeline scrubber, all visible at once. We need to decide whether to introduce a navigation framework now or defer it.

Options considered:

1. **No navigation** — single `CompareView` with conditional overlays for search results.
2. **`NavigationStack` from day one** — wrap the root view in a stack even though there's only one destination.
3. **Sheet-based search** — present city search as a modal sheet.
4. **`NavigationSplitView`** — two-column layout (iPad consideration).

## Decision

**Option 1: No navigation.** The app is a single `CompareView`. Search results appear as an inline overlay controlled by `activeSearchField` state. No `NavigationStack`, no sheets, no tabs.

## Rationale

**Why no navigation stack:**
- There is exactly one screen. A `NavigationStack` with zero push destinations adds a navigation bar (or requires hiding it), consumes layout space, and introduces a tool bar container that can interfere with custom layouts — all for no benefit.
- Adding `NavigationStack` later is trivial: wrap `CompareView`, done. Removing one that's been baked into layout assumptions is harder. Defer until there's a second destination.

**Why not sheet-based search:**
- The spec calls for inline search results below the text field, not a separate screen. A sheet hides the globe and clock, breaking the "see everything at once" design intent.
- Sheets on iOS have drag-to-dismiss, detents, and gesture conflicts with the globe's drag-to-rotate. Avoiding sheets avoids these problems entirely.

**Why not NavigationSplitView:**
- The MVP targets iPhone only. Split views are an iPad concern. If iPad support is added later, the single-screen layout can be wrapped in a split view at that point — the child views don't need to change.

**Search results overlay approach:**

```swift
// Inside CompareView body
VStack {
    LocationSearchBar(...)
    if activeSearchField != nil && !searchResults.isEmpty {
        SearchResultsList(...)
    }
}
```

This is a simple conditional view, not a navigation event. No routing, no coordinator, no state machine.

## Consequences

- **Simplest possible layout.** One view, no navigation container overhead, no back-button edge cases.
- **Keyboard management is our problem.** Without a sheet to handle keyboard avoidance, we must handle it ourselves. The search section should be anchored so results appear between the field and the keyboard. `.safeAreaInset(edge: .bottom)` or bottom-anchored layout is required.
- **Adding screens later requires wrapping.** When settings, favourites, or onboarding are added, `CompareView` gets wrapped in a `NavigationStack`. This is a small, localised change — child views are unaffected because they don't reference any navigation APIs.
- **No deep linking.** Acceptable for MVP. If needed later, a `NavigationStack` with path-based routing can be introduced without reworking child views.
