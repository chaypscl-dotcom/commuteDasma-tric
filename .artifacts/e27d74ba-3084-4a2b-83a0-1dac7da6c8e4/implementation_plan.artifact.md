# CommuteDasma: Implementation Plan

Building a multi-modal transit navigation system for Dasmariñas City requires a robust architecture that combines spatial mapping, transit-specific routing, and an AI conversational layer.

## User Review Required

> [!IMPORTANT]
> **Data Strategy**: Since local transit data (tricycle routes, jeepney stops) isn't indexed in public APIs, we will start with a local JSON-based spatial graph for Dasmariñas core routes.
> **AI Choice**: We propose using **Google Gemini** (via `google_generative_ai` package) for the NLP module to handle Taglish/English queries. You will need an API Key.

## Proposed Changes

### 1. Data Layer & Models
We need to represent the physical transit infrastructure of Dasmariñas.

#### [NEW] [transit_models.dart](file:///E:/commutedasma/lib/models/transit_models.dart)
- `TransitStop`: Represents a terminal or loading area (e.g., SM Pala-Pala Terminal).
- `TransitRoute`: Defines paths, modes (Jeepney, Bus, UV, Tricycle), and segments.
- `FareRule`: Stores base fares and per-km rates for different modes.

#### [NEW] [dasma_transit_data.json](file:///E:/commutedasma/assets/data/dasma_transit_data.json)
- Initial digitized dataset of major Dasmariñas corridors (Aguinaldo Hwy, Governor's Dr, Salitran-Molino Rd).

---

### 2. Routing Engine
A custom engine to calculate multi-modal paths.

#### [NEW] [routing_service.dart](file:///E:/commutedasma/lib/services/routing_service.dart)
- Implementation of a weighted graph search (A* or Dijkstra).
- Weights will prioritize: Time, Cost, and Minimum Transfers.
- Multi-modal support: Logic to handle switching from Jeepney to Tricycle at specific hubs.

---

### 3. AI & Conversational Module
The "Conversational Taglish AI Chatbot" feature.

#### [NEW] [ai_chat_service.dart](file:///E:/commutedasma/lib/services/ai_chat_service.dart)
- Integrates Gemini to parse natural language queries.
- **Gazetteer Logic**: Maps slang (e.g., "Kadiwa", "Gate 1") to coordinates.
- Output: Structured JSON containing `origin`, `destination`, and `preferences`.

#### [NEW] [ai_chat_screen.dart](file:///E:/commutedasma/lib/screens/ai_chat_screen.dart)
- A chat interface for users to ask questions like "Magkano pamasahe from Unitop to DLSU-D for students?".

---

### 4. UI Enhancements
Connecting the map to the routing engine.

#### [MODIFY] [home_screen.dart](file:///E:/commutedasma/lib/home_screen.dart)
- Add a "Commute Results" panel to show step-by-step itineraries.
- Integrate Polyline layers to draw the calculated route on the map.
- Add a button to launch the AI Chatbot.

## Verification Plan

### Automated Tests
- **Unit Tests**: Test fare calculation logic for all modes (Regular/Student/PWD).
- **Routing Tests**: Verify the engine finds a path between two major hubs (e.g., Salitran to Pala-Pala).

### Manual Verification
- Test Taglish queries in the AI chat: "Pano pumunta sa Waltermart galing DBB-1?".
- Verify map markers and polylines align with Dasmariñas landmarks.
