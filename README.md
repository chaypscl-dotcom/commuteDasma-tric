# CommuteDasma

CommuteDasma is an offline-first jeepney routing and fare-estimation app for
Dasmariñas City, Cavite.

## Jeepney routing

Directional GeoJSON assets in `assets/jeepney_routes/` remain the source of
route geometry and route metadata. `JeepneyRoutingService` loads those files,
snaps access and egress within 500 m (retrying at 800 m when necessary), and
searches forward-only line slices with up to two jeepney transfers. Transfer
points are detected between route lines with a maximum 250 m walk.

There is no offline street graph in the current assets. Walking legs therefore
use a straight-line Haversine fallback at an estimated 75 m/min; dashed map
lines indicate these approximate paths rather than street-level directions.
The bundled transit JSON includes named stops/landmarks and is used only to
label nearby Para points; its legacy route geometries are not used by the
directional router. Route polylines retain their original directional
coordinates and lane offsets. Segment projection and 12 m densification improve
snapping and rendering without merging outbound and inbound features.

`TripOption`, `TripLeg`, and `FareBreakdown` hold the itinerary data.
`JeepneyFareCalculator` returns whole-peso fares per jeepney ride, and the
itinerary screen lets users choose regular, student, senior, or PWD fares.
Fares are cash estimates and may differ slightly from actual fares.

The active commute screen tracks GPS locally, snaps fixes to the active path,
shows Para proximity prompts, and lets the user nudge the alighting position.
“Simulate ride” plays the itinerary path without requiring a GPS ride. Map tiles
still require a network connection; route geometry, navigation progress, and
GPS tracking do not.

## Development

Run `flutter test` and `flutter analyze` from the repository root.
