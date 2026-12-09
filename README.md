# SmartBite
### Turn food photos into an ingredient list

SmartBite is an iOS prototype that identifies food ingredients from multiple photos. Users capture ingredients, review the images, and send them to a locally hosted vision-language model to produce a single ingredient list.

## What it does
- Captures multiple photos through a custom camera interface.
- Shows a thumbnail of the latest capture and a swipeable photo review screen.
- Sends the captured images together for ingredient identification.
- Requests unique ingredient names in structured JSON.
- Displays the returned ingredients in a SwiftUI list.

## Technical highlights
SmartBite combines native camera capture, image preprocessing, asynchronous networking, and structured AI response parsing. Before inference, images are resized using a 512-point maximum dimension and compressed as JPEGs, then encoded as Base64. The service requests JSON from Qwen through Ollama and extracts the `ingredients` array for display.

**Stack:** Swift, SwiftUI, UIKit, AVFoundation, Ollama, Qwen3-VL (`qwen3-vl:2b-instruct`), `URLSession`, JSONSerialization.

## How it works
1. Capture one or more photos of food ingredients.
2. Open the thumbnail to review the photo collection.
3. Continue to ingredient identification.
4. The app sends the images to Ollama's `/api/chat` endpoint.
5. The response is parsed and shown as an ingredient list.

The prompt asks the model to list each ingredient once and omit non-food objects. These are requested behaviors rather than measured accuracy guarantees.

## Project structure
- `SmartBite/CameraManager.swift` — camera permissions, capture session, and captured images.
- `SmartBite/CameraPreview.swift` — native live camera preview.
- `SmartBite/Views/CameraView.swift` — capture interface.
- `SmartBite/Views/ReviewPhotosView.swift` — paged photo review and analysis navigation.
- `SmartBite/ingredientIdentify.swift` — image processing, AI request, and response parsing.
- `SmartBite/Views/IngredientsView.swift` — ingredient list.
- `SmartBite.xcodeproj` — Xcode project.

## Running the prototype
**Requirements:** a Mac with Xcode supporting the project's iOS 26.5 deployment target, a compatible camera-equipped iOS device, and a reachable computer running Ollama.

1. Clone the repository and open `SmartBite.xcodeproj`.
2. Select your own signing team in Xcode.
3. Install Ollama and download the model:
   ```sh
   ollama pull qwen3-vl:2b-instruct
   ```
4. Run Ollama and make its API reachable from the device.
5. Replace the development server URL in `SmartBite/ingredientIdentify.swift` with `http://<host>:11434/api/chat`. If using the diagnostic helper in `IngredientsView.swift`, update its server URL too.
6. Check local-network permission and development HTTP transport settings for your environment.
7. Build and run on the device, allow camera access, capture photos, and open the review screen.

## Current status
An ingredient-identification prototype. The repository implements photo capture, review, and model-backed ingredient listing. Recipe generation, nutrition analysis, and persistent ingredient storage are not implemented. Model results can vary, and network/error presentation needs further refinement.

## Author
[Tiana Prem](https://github.com/tiana-prem)


## Edamam recipe search

Recipes now uses Edamam Recipe Search v2. Open Recipes → settings and enter the App ID and App key for your Enterprise Basic subscription. They are stored in the device Keychain, never in source control. Leave User ID blank unless Edamam has enabled active-user tracking for the application. The existing providers remain in source but are no longer selected by the recipe UI.

The fridge is shared across all three tabs and persists locally. Discovery considers the whole pantry, interleaving plausible dish families with substantive ingredient combinations independent of entry order. It makes up to three requests per user action; More recipes explores remaining combinations before paging existing searches. A submitted dish search uses the full entered phrase. Results are deduplicated by recipe URI, exclude standalone condiments/preparations by default, and must overlap the pantry. Explicit dish search allows preparations. Exact matches precede recipes missing one or two ingredients, then less complete matches; ties favor more ingredients on hand. This ranks fetched candidates, not the entire Edamam database. No pantry staples or quantities are assumed. Explicit aliases cover common flour, milk, cheese and rice names without merging almond flour or condensed milk into their ordinary counterparts. Structured food names are preferred; a conservative text parser handles Basic responses without them. Swap suggestions are never silently treated as exact matches. Successful partial results survive a failed request, and the failed query remains queued for retry.

Diet, allergen, cuisine, meal and cooking-time filters are applied server-side. Unknown cooking times are omitted. Saved recipes persist only URI and title; opening a saved item requests fresh recipe details. Long-press a saved item to remove it. Recipe details list ingredients and open the publisher's instructions in SFSafariViewController. Network responses use an ephemeral URLSession. Confirm your subscription's saved-data/account terms before distributing the app; public production distribution should use an authenticated backend for developer-owned credentials instead of requiring every user to enter the developer key.

Validation: simulator Debug build and a standalone Swift regression harness covering exact/near-match ordering, duplicate ingredients, conservative aliases, Basic response decoding, filter encoding, missing time, unsafe publisher URLs, and pagination. Initial integration was built without live credentials. The discovery follow-up includes simulator verification using the credentials already saved by the user.


## Meal discovery and pantry matching

Default discovery searches meal families supported by pantry ingredients (omelettes, frittatas, soups, casseroles, rice dishes, pasta, protein dishes and salads). It no longer sends bare ingredient queries or arbitrary pairs. Initial discovery runs up to 6 searches, interleaving families; More recipes continues three searches at a time, then provider pagination. An explicit dish search preserves the entered phrase.

Default results exclude standalone flavored butters, sauces, spreads, preparations, drinks and desserts. Title checks also apply when provider metadata incorrectly identifies a preparation as a main course. Explicit dish search can still find a requested preparation or dessert. These are provider results, not built-in sample recipes; retrieval and heuristic filtering cannot guarantee complete catalog coverage.

Every returned candidate is checked against the whole pantry; only the recipe's required ingredients need to be present. The default Meals tab shows complete matches first, followed by closest meals ordered by fewest missing ingredients, then most on hand. Can make remains a strict complete-match filter. Incomplete meals are explicitly labeled and list missing ingredients. No staples are assumed and quantities are not checked.

Tests cover the reported 18-item pantry, exhaustive small-pantry subsets, conservative aliases, meal-oriented search phrases and rejection of basil butter despite misleading metadata, while retaining meals served with sauces or butter. Live provider discovery for that pantry remains unverified until a signed-in run.

Recipe requests are serialized and spaced at least 7 seconds apart per app session. Identical in-flight requests are shared; successful responses are reused in memory for up to five minutes (never written to disk). HTTP 429 starts a cooldown of at least 60 seconds, respecting a numeric Retry-After header when supplied. Provider account limits may still require a longer wait or plan adjustment; this client pacing does not coordinate separate devices. Partial search results remain visible and failed queries stay queued for manual retry.

## Social feed and live updates

The Friends tab contains Feed, Requests, and Activity. Supabase Realtime refreshes posts and inline comments; profile pages and a friends directory live inside the tab. Apply `supabase/007_social_realtime.sql` before using requests/activity. See `SOCIAL_REALTIME_SETUP.txt` for setup and two-account verification. Notification preferences control new in-app activity, not APNs push. Ingredient reset requires confirmation.
