# Building it natively

The apps are native, and the system draws most of them. Only the brand's own colours become assets. Surfaces, labels and controls come from the platform.

## SwiftUI (iOS 18 and later, macOS 26)

Set the app's accent colour once: an `AccentColor` colour set in the asset catalogue holding `tile`, light under Any Appearance and dark under Dark. Every system control then takes the tint without a modifier. Add colour sets for the other brand tokens in upper camel case (`TileInk`, `TileWash`, `Ember`, `EmberInk`, `EmberWash`, `Brass`, `BrassInk`, `BrassWash`, `Danger`, `DangerWash`, `Person1` to `Person6`), and the same sets to the widget's catalogue, since the widget is a separate target.

Do not make colour sets for the surfaces or the text. Use the system's:

| Token | SwiftUI |
| --- | --- |
| `plaster` | nothing: a `List` or `Form` draws it. Elsewhere `.background` |
| `plaster-raised` | `.background.secondary`, as the Board does today |
| `plaster-sunk` | `.fill.tertiary` |
| `ink` | `Color.primary` |
| `ink-muted` | `Brand.inkMuted`, the `InkMuted` colour set. `FooterText`, `SectionHeader` and `ValueRow` use it |
| `hairline` | `.separator`. Lists draw their own |
| `tile` | `Color.accentColor`, or nothing at all on a system control |
| destructive actions | `role: .destructive`, which brings the system's red; in a list or a form `DangerButton`, in `danger` |

Type is the system's text styles, so Dynamic Type works without extra code:

| Style | SwiftUI |
| --- | --- |
| `large-title` | `.navigationTitle("Today")`. The navigation bar draws it |
| `title-2`, `title-3`, `headline`, `body`, `callout`, `subheadline`, `footnote` | the text style of the same name; `title-2` is `.title2.bold()` |
| `caption-1`, `caption-2` | `.caption.weight(.medium)`, `.caption2.weight(.semibold)` |
| `code` | `.body.monospaced()` |
| times and counts | `.monospacedDigit()` |
| `display` | `Font.system(.largeTitle, weight: .semibold)` |
| `numeral` | `Font.system(.largeTitle, weight: .bold)` |
| `title-1` | `Font.system(.title, weight: .semibold)` |

Controls are the system's:

| Component here | SwiftUI |
| --- | --- |
| Confirm | `Button` with `.buttonStyle(.tile)`: the system's `.borderedProminent`, with a label that reads in dark and while it is off |
| Skip, Add event | `.buttonStyle(.bordered)` |
| Cancel, Not now | `.buttonStyle(.borderless)` or `role: .cancel` |
| Delete | `role: .destructive`, in a swipe action or a context menu |
| Off, Read only, Read and write | `Picker` with `.pickerStyle(.segmented)` |
| List rows | `List` with `Section`s; let the list style follow the platform |
| Adding and editing | `.sheet` with `.presentationDetents` |

The polish list. Each item is something Apple's own apps do and that people notice when it is missing:

- `.swipeActions` on event and reminder rows: tick off, delete.
- `.contextMenu` on every row, with the same actions as the swipe.
- `.refreshable` on Home, To do and the Board. The Board has it already.
- `.sensoryFeedback(.success, trigger:)` on Confirm and on ticking a chore; `.warning` on a refusal.
- `.symbolEffect(.bounce, value:)` on the To do circle when it is ticked, and `.contentTransition(.numericText())` on counts that change.
- `.searchable` on To do, and on lists once they exist.
- `.keyboardShortcut` for add (Command N), search (Command F) and each tab (Command 1 to 5) on iPad and Mac.
- On the Mac: a `Commands` block so every action is in the menu bar, a `Settings` scene, and `@SceneStorage` so windows reopen where they were.
- `.hoverEffect` on tappable cards on iPad.
- No launch screen artwork, no spinners for data that is on the device, and no custom transitions.
- An app icon in the light, dark and tinted appearances, built from the mark's two layers so the system can apply its own treatment.

House rules that still apply:

- `Shared/` builds for iOS and macOS. Prefer the SwiftUI styles above to `UIColor` and `NSColor`, and wrap anything platform-only in `#if os`.
- `Shared/Briefing/` is compiled into the widget. Colours used there must come from the widget's own asset catalogue.
- Keep `EmptyState`, `FooterText`, `SectionHeader` and `ValueRow` in place of the system views that fail the accessibility audit.
- A result or an error is a `NoticeRow` in the list or the `resultBanner` at the foot of the screen, not an alert. The bar is one for the whole app (`ResultDesk`): it goes by itself, hides while something is typed, and a new line takes the place of the last. A screen with rows or forms that add, tick off or delete has `saysWhatHappened` once. Every screen has one way out, at the top left and never turned off: `wayOut`, with Close on a sheet that only shows something, Cancel on a form, which asks before it drops what was typed, and Back named where iOS draws none. What a form is for is `saveButton`, which stays on and says what is missing. A long explanation goes behind `HowThisWorksLink`, and the footer keeps to a sentence.
- A row with a label and a value side by side stacks them at the accessibility text sizes (`dynamicTypeSize.isAccessibilitySize`), or the words break letter by letter on an iPhone.
- Glass comes from the system: `.glassEffect` for a floating control Inglenook draws (the Ask field). Nothing else. The result banner is solid, on `tile-wash`, so Undo reads over anything. The one primary button on a full-screen moment is `.tile`, not `.glassProminent`: a label on glass fails the contrast audit.
- The foot with Talk, on home, To do and the Board, is opaque in the page's colour, so it goes in `.safeAreaInset(edge: .bottom, spacing: 0)`, inside the navigation stack: around the stack, the end of a short screen sits under it.
- A header painted in the page's colour (`solidHeader`) hides the system's top scroll edge effect. Every Form and List has one through `lookPage()`. With both, the effect paints on below the bar and covers what is there.
- Any other control pinned over a list (the Ask field, Start on Sit with me) goes in `.safeAreaBar(edge: .bottom)`, not `.safeAreaInset`: the list then fades out under it as it does under the tab bar, and nothing reads through.

## Compose (Android, Material 3)

Generate the colour scheme from `tile` as the seed, then pin the roles below to the tokens so the four meanings look the same on every phone. Leave Material's neutral surface roles as generated.

| Token | Material 3 role |
| --- | --- |
| `tile`, `on-tile`, `tile-wash` | `primary`, `onPrimary`, `primaryContainer` |
| `ember`, `on-ember`, `ember-wash` | `tertiary`, `onTertiary`, `tertiaryContainer` |
| `danger`, `on-danger`, `danger-wash` | `error`, `onError`, `errorContainer` |
| `brass`, `brass-ink`, `brass-wash` | no Material role: add them as extended colours |
| `plaster`, `plaster-raised`, `plaster-sunk`, `ink`, `ink-muted`, `hairline` | Material's own `surface`, `surfaceContainerLowest`, `surfaceContainerHigh`, `onSurface`, `onSurfaceVariant`, `outlineVariant` |

- Turn dynamic colour from the wallpaper off: the four meanings must not shift with it.
- Use Material's components as they come: `NavigationBar` on phones and `NavigationRail` on tablets, `ModalBottomSheet`, `SegmentedButton`, `FilledTonalButton` for the plain button, `SwipeToDismissBox` on rows.
- Support the predictive back gesture and draw edge to edge.
- Serif styles use Source Serif 4, bundled with the app. Everything else is the system sans. Sizes are in `sp`, so they follow the system font scale.
