# CommuteDasma

CommuteDasma is an offline-first jeepney routing and fare-estimation app for
Dasmariñas City, Cavite.

## Jeepney routing

Directional GeoJSON assets in `assets/jeepney_routes/` remain the source of
route geometry and route metadata. `JeepneyRoutingService` loads those files,
snaps access and egress to every LineString segment. Search radius starts at
500 m, expands to 1,000 m when fewer than two candidate itineraries exist,
and reaches 2,500 m for subdivision destinations. It searches forward-only
line slices, prioritizes direct and one-transfer trips, and uses two transfers
only when no simpler transit route reaches the destination. It ranks up to 30
candidates by estimated commuter effort, groups overlapping corridor options,
and returns the best three. Transfer points are detected within 250 m.
Pure walking is returned only when the street walking distance is 1,000 m or
less. Final egress legs over 800 m are labeled with an alight-at-highway-stop
warning and a local-tricycle availability note.

Walking legs use `WalkingRouteService` and a configurable pedestrian-routing
endpoint (default: OpenStreetMap's routed-foot OSRM service). Detailed street
geometry, road distance, and duration are cached by rounded endpoint
coordinates and drawn as dashed polylines. Set
`WALKING_ROUTER_BASE_URL` with `--dart-define` to use another compatible
OSRM endpoint. The app sends walking-leg endpoints to this service when online.
To inspect an example, select the SM City Dasmariñas area as the origin and a
nearby residential street as the destination, then view the route card's mini
map and walking-step distances.

No offline walkable street graph is bundled. An optional offline graph resolver
can be injected into `WalkingRouteService`; until one is supplied, offline
walking uses a clearly marked 1.3x detour estimate rather than a straight
two-point line. The dashed path is an estimate, not guaranteed street geometry.
The bundled transit JSON includes named stops/landmarks and is used only to
label nearby Para points; its legacy route geometries are not used by the
directional router. Route polylines retain their original directional
coordinates and lane offsets. Segment projection and 12 m densification improve
snapping and rendering without merging outbound and inbound features.

`TripOption`, `TripLeg`, and `FareBreakdown` hold the itinerary data.
Effort ranking weights walking more heavily than riding and adds explicit
transfer and fare costs, with an additional penalty for each transfer after
the first; near-identical routes are grouped with alternate placards shown on
the primary itinerary card.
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
