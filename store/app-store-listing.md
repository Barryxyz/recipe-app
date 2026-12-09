# App Store listing (draft)

Draft for App Store Connect (F5.3). Character counts are checked against Apple's limits. The
privacy policy and terms links must stay in the description (subscription apps).

| Field | Text | Length |
|---|---|---|
| **App name** | Spoil Not: Fridge to Recipe | 27/30 |
| **Subtitle** | Scan food, cook before it goes | 30/30 |
| **Keywords** | `pantry,waste,expiry,expiration,tracker,meal ideas,grocery,shopping list,leftovers,ingredient,planner` | 100/100 |
| **Promotional text** | Snap your fridge, see what's about to expire, and get recipes that use it up first. Less waste, fewer "what's for dinner?" moments. | 131/170 |

Keywords don't repeat words already in the name or subtitle (Apple indexes those anyway).

## Description (2276/4000)

```
Spoil Not keeps track of the food you already have and helps you cook it before it goes bad.

SCAN YOUR FRIDGE
Take a photo of a shelf and your food is listed for you, with amounts and expiry dates filled in. Check the list, fix anything, and save. You can also add items by hand from a list of about 1,000 common foods.

SEE WHAT EXPIRES FIRST
Your pantry, fridge and freezer are sorted by what needs using soonest. Get one daily reminder before food expires. Staples like salt, oil and spices stay in a separate list with no dates to manage.

RECIPES FROM WHAT YOU HAVE
Get recipe ideas built around what's in your kitchen, starting with what expires first. Choose the meal, time, cuisine and servings. Recipes leave out the allergies and diets you set, and show what you have and what's missing.

COOK, SHOP AND SHARE
• Tap "Cooked this" and the ingredients you used come out of your pantry.
• Add what's missing to a shopping list sorted by aisle, then move what you bought into your pantry.
• Save recipes, write your own, scale servings, and see approximate nutrition.
• Share a recipe with a link anyone can open, or export it as a PDF.
• Works offline: your pantry, saved recipes and shopping list are on your phone.

NO SIGN-UP
There's no account to create, and no email or name needed. Sign in with Apple if you like, so your pantry comes back on a new phone. Delete everything at any time in Settings.

FREE AND PREMIUM
Your pantry, saved recipes, shopping list, reminders and sharing are free. Scanning and recipe ideas are part of a monthly or yearly subscription. The yearly plan starts with a 2-week free trial.

Subscriptions renew automatically until cancelled. Payment is charged to your Apple ID at confirmation, and you can manage or cancel anytime in Settings → Apple ID → Subscriptions at least 24 hours before the end of the current period.

Good to know: scanning and recipe ideas use AI from Anthropic. Photos are used to identify food and aren't stored. Nutrition is approximate. Always check that meat, poultry, fish and eggs reach safe temperatures, and read ingredient labels if you have allergies.

Privacy policy: https://fridge-share.fridge-app.workers.dev/privacy
Terms of use: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
```

## Other fields
- **Primary category:** Food & Drink. **Secondary:** Lifestyle.
- **Age rating:** 4+. Answer **None** / **No** to every question, including: unrestricted web
  access (No: the only links open the privacy and support pages), user-generated content / messaging
  (No: there's no feed or chat; a shared recipe is only seen by people given its link), gambling,
  contests and medical treatment information (No).
- **Support URL:** https://fridge-share.fridge-app.workers.dev/support (FAQ + contact email fridgefoodscanner@gmail.com)
- **Privacy policy URL:** https://fridge-share.fridge-app.workers.dev/privacy
- **Copyright:** 2026 Barry Chin

## App Review notes
```
No sign-in is needed: the app creates an anonymous account on first launch. Sign in with Apple
is optional (Settings, or the first screen) and only keeps data across reinstalls and devices.

Scanning, recipe ideas and nutrition estimates need a Spoil Not Premium subscription (monthly or
yearly; the yearly plan has a 2-week free trial). Sandbox purchases from the review build are
accepted, so please subscribe from Settings > Spoil Not Premium (or the "See plans" button shown
before scanning) to test them. Everything else (pantry, saved recipes, shopping list, reminders,
sharing) is free.

To test a scan, any photo of groceries or an open fridge works (camera or photo library).
Scanning and recipe ideas send data to Anthropic's AI only after the user agrees on the consent
screen shown before first use. Photos are not stored.

Settings > Delete account removes all data straight away (and revokes Sign in with Apple).
```

## Screenshots (once the app is final)
Required sizes: 6.9" (iPhone 16 Pro Max) and 6.5". Suggested five, each with a one-line caption:
1. Scan: "Snap a shelf. Your food is listed for you."
2. Pantry: "See what expires first."
3. Recipe ideas: "Recipes from what you already have."
4. Recipe detail: "Know what you have and what's missing."
5. Shopping list: "Add what's missing, sorted by aisle."

## App Privacy labels (App Store Connect → App Privacy)
Matches the privacy policy (updated 2026-12-07). **Tracking: No** (no ads, no data brokers, no
third-party analytics SDKs). "Linked to you" means tied to the account id, even though the account
is anonymous.

| Data type (Apple's name) | What it is in Spoil Not | Purpose | Linked to you |
|---|---|---|---|
| Identifiers → **User ID** | the account id; the Apple user identifier if signed in with Apple | App Functionality | Yes |
| Purchases → **Purchase History** | subscription plan, renewal date, Apple transaction id | App Functionality | Yes |
| User Content → **Photos or Videos** | fridge photos, sent to Anthropic to identify food, not stored by the app (Anthropic deletes API inputs within 30 days) | App Functionality | No |
| User Content → **Other User Content** | pantry, saved and written recipes, shopping list, preferences | App Functionality | Yes |
| Health & Fitness → **Health** | food allergies the user chooses to enter (used to leave ingredients out of recipes) | App Functionality | Yes |
| Usage Data → **Product Interaction** | counts of actions (scans, saved recipes, …), no food names or text | Analytics | Yes |

**Not collected:** contact info (no name, email or phone; Sign in with Apple requests neither),
location (only the time-zone name, which Apple doesn't count as location), contacts, browsing or
search history, diagnostics (no crash-reporting SDK), financial info (Apple handles payment),
sensitive info, other data.

Two judgment calls, both made the cautious way: photos are listed although they're only processed
(Anthropic keeps API inputs up to 30 days, so "not collected" would be hard to defend), and allergies
are listed as Health rather than only as "Other User Content".
