# Design review: Openlist against Apple's Human Interface Guidelines

This review measures Openlist against Apple's Human Interface Guidelines using the
[apple-design skill](https://github.com/dickwu/apple-design-skill). The skill holds a copy
of the HIG pages, last pulled after Apple's September 2026 update. The review covers the Mac
app, the iPhone and iPad app, the widgets on both platforms, and the Live Activity. The work
followed the skill's order: **accessibility first, then platform conventions, then craft,
then polish**. It started at the foundations, the colour and type tokens every screen draws
with, and moved up to components and screens.

Citations name the HIG page and heading, for example `color.md › Best practices`. Contrast
figures are WCAG ratios computed from the tokens' sRGB values, not estimated from screenshots.

## Summary

> This review records an earlier appearance and interface. The Openlist 2030 redesign
> ([its plan](design/openlist-2030/PLAN.md)) has since replaced much of what it names: one
> flag in place of priority levels and their rings, the Today ring's menu bar panel in place
> of the menu bar extra, an icon-only dock, the Mac's details card in place of the inspector,
> and no Serif titles, Instrument Serif or bottom composer. The native accessibility checks
> below, and [Keeping it this way](#keeping-it-this-way), still apply.

Openlist's thesis is a calm, monochrome paper notebook for tasks and notes. Ink on neutral
paper carries everything, colour is kept for what it means (late, done, priority, a list's
own colour), and Instrument Serif gives each screen title its voice. People will remember
it for that serif title above quiet rows, and on iPhone for the floating dock with its ink
**+**. It is not a template. The surfaces carry no warm cast, the accent is the ink itself,
and the serif is used for titles only, so it avoids the cream, serif and terracotta default
the skill warns about.

Before this pass the rating was **Critical issues**:
- No colour had an Increase Contrast variant.
- Priority was shown by colour alone.
- Several text colours fell below 4.5:1.
- The Mac and widgets drew text below the platform minimum sizes.

Those are now fixed. What remains is structural Mac and iPhone chrome (see
[Recommended next](#recommended-next)), so the rating is now **Good**: nothing Critical, with
a few High items that are design decisions rather than defects.

## Critical (all fixed)

### No Increase Contrast anywhere
- **What**: No code in the app, widgets or Live Activity read `colorSchemeContrast`. Every
  colour was a hand-written light/dark pair.
- **Why**: `color.md › Best practices`: "If you define a custom color, make sure to supply
  light and dark variants, and an increased contrast option for each variant that provides a
  significantly higher amount of visual differentiation."
- **Fix**:
  - **iPhone, iPad and iOS widgets.** `OLColorPair` (`SharediOS/OLTokens.swift`) now holds
    four values per token. `uiColor` resolves from `traitCollection.accessibilityContrast`.
    Widgets pass `colorSchemeContrast` into `OLPalette`.
  - **Mac.** `NX.dynamic(light:dark:increasedLight:increasedDark:)` and
    `NXEditor.inkColor(light:dark:)` (`openlist/Next/NextTheme.swift`,
    `NextEditorTypography.swift`) resolve the high-contrast Aqua appearances through
    `NXContrast`. `NX.ink(_:)` is now one cached dynamic colour per strength, so every wash,
    hairline and symbol strengthens with the setting. Mac widgets take it through
    `WidgetStyle(contrast:)`.
- **Result**: with Increase Contrast on, words reach at least 7:1 on every surface, rings and
  symbols at least 4.5:1, and hairlines about 2.2:1 where they were 1.2:1.
  `DesignTokenTests.increasedContrastStrengthensEveryToken` keeps it that way.

### Priority by colour alone
- **What**: A task's priority was only the colour of its checkbox ring (red, amber, blue).
  VoiceOver said "Open".
- **Why**: `accessibility.md › Vision`: "Offer visual indicators, like distinct shapes or
  icons, in addition to color to help people perceive differences in function and changes in
  state."
- **Fix**: On both platforms the checkbox's value is now "Open, high priority" (and so on),
  and a late task says "Open, late". With Differentiate Without Color on, the ring keeps its
  colour but changes shape: medium dashes, low dots, high stays solid
  (`TaskPriority.ringDash(diameter:)` in `openlist/Model/Block.swift`). Widgets also say the
  priority, and that a task is overdue.

### Text and symbols below the contrast minimums
- **Why**: `accessibility.md › Vision`: "Up to 17 pts | All | 4.5:1".

| Token | Before | After |
| --- | --- | --- |
| iOS `starText` on `sunken` (light) | #A65700, 4.46:1 | #A45600, 4.54:1 |
| iOS `danger` on `dangerSoft` (light) | #C23A28, 4.43:1 | #C03928, 4.51:1 |
| iOS `amber` ring (light) | #C98A00, 2.68:1 | #B57C00, 3.04:1 |
| iOS `star` on `sunken` (light) | #CF7409, 2.88:1 | #C97109, 3.03:1 |
| Mac `greenText` on paper (light) | #23865B, 4.42:1 | #217F56, 4.50:1 |
| Mac `amberText` on paper (light) | #A87A06, 3.75:1 | #906905, 4.53:1 |
| Mac medium-priority ring | #E8A917 at 70%, about 1.6:1 | #A67200, at least 3:1 |
| Mac low-priority ring | #3A7BD8 at 70%, about 2.6:1 | full strength, at least 3:1 |
| Mac open checkbox ring | ink 30%, about 2.1:1 | ink 48%, 3:1, matching the iPhone's `lineStrong` |
| Mac widget `faint` words | ink 36%, 2.29:1 | ink 60%, 4.71:1 |
| Mac widget `sub` words | ink 58%, 4.41:1 | ink 66%, 5.79:1 |
| Mac widget weekday orange | #E0861F, 2.76:1 | #A65700, 5.27:1 |
| Live Activity Done | white on #3A9772, 3.59:1 | ink on #5CC796, 8.8:1 |

### Text below the platform minimum size
- **What**:
  - **Mac.** Eleven places drew words at 9 to 9.5 pt: calendar times, the hour gutters, the
    now pill, filter titles, the Inbox's day buttons and the Activity legend.
  - **Mac widgets.** Five places drew words at 9 to 9.5 pt.
- **Why**: `typography.md › Ensuring legibility`: "macOS | 13 pt | 10 pt".
- **Fix**: All of them are now 10 pt. SF Symbol glyphs were left as they were.

## Improvements

### High

- **The app had its own Light/Dark setting** (fixed). The Mac's Settings offered
  Light/Dark/System, and both apps honoured it.
  - **Why**: `dark-mode.md › Best practices`: "Avoid offering an app-specific appearance
    setting."
  - **Fix**: The menu is removed. A saved choice is cleared at launch so nobody is stuck in
    one appearance. A `-settings.appearance` launch argument still forces the appearance for
    UI tests and screenshots (`AppSettings.appearance`).
- **iPhone dock tabs had no labels** (fixed). The dock showed icons only.
  - **Why**: `tab-bars.md › Best practices`: "Include tab labels to help with navigation… Use
    single words whenever possible." Also: "Prefer filled symbols or icons for consistency
    with the platform."
  - **Fix**: Each tab now shows its symbol over a one-word label at the system tab bar's
    size. The selected tab's symbol is filled. The tabs stay at that size at every text size,
    and the Large Content Viewer shows them large, as the system tab bar does.
- **Fill painted under the dock's glass** (fixed). A surface fill at 80% sat under the
  dock's Liquid Glass.
  - **Why**: `layout.md › Visual hierarchy`: "Instead of applying a solid or semi-opaque
    background color beneath controls, use a scroll edge effect".
  - **Fix**: The fill is gone and the glass tint is stronger instead. With Reduce
    Transparency on, the dock becomes the opaque surface (`liquid-glass.md › Review
    checklist`, item 5).
- **Sidebar chosen by device type** (fixed). The iPad sidebar depended on
  `userInterfaceIdiom == .pad`.
  - **Why**: `layout.md › Size classes`: "Determine layout based on size classes, not device
    type or orientation."
  - **Fix**: The sidebar now appears whenever the window is regular width. That includes
    iPhone Duo's inner display.
- **Widgets in tinted and clear Home Screen modes** (fixed).
  - **What**: In accented mode, the Capture capsule swallowed its word, the progress bar's
    track and fill merged, and the done tick disappeared.
  - **Why**: `widgets.md › Appearances`.
  - **Fix**: An outlined capsule, a faint track with an accentable fill, and
    `checkmark.circle.fill`, whose tick is a cut-out.
- **The small Inbox widget's Capture opened the Inbox** (fixed).
  - **Why**: `widgets.md › Adding interactivity`: "Ensure that a widget interaction opens
    your app at the right location."
  - **Fix**: Capture is now a `Button(intent: OpenURLIntent(…))` instead of a `Link`, which a
    small widget ignores.
- **Dynamic Island when its width is limited** (fixed).
  - **Why**: `live-activities.md › Creating Live Activity layouts`: "adapt your compact and
    minimal presentations to fit inside a 28pt-diameter circle… adopt a leading view only".
  - **Fix**: When `isDynamicIslandLimitedInWidth` is true, the compact view shows a live
    progress ring and leaves the trailing side empty. The minimal view shows the same ring
    instead of a static stopwatch.

### Medium

- **Serif titles ignored Bold Text** (fixed). Instrument Serif has only one weight.
  - **Why**: `typography.md › Using custom fonts`: "respond when people turn on accessibility
    features, such as Bold Text".
  - **Fix**: `OLTitle` switches to the system's bold serif when `legibilityWeight == .bold`.
- **Mac Reduce Motion read once** (fixed). The Mac read the system's Reduce Motion only when
  something else changed.
  - **Fix**: `Workbench` now observes `accessibilityDisplayOptionsDidChangeNotification`.
- **Mac hit regions under 20 by 20 pt** (fixed).
  - **What**: The document's disclosure caret (16 pt), the line grip (14 by 16), Hours' add
    and remove buttons, and the menu bar extra's Quit button.
  - **Why**: `accessibility.md › Mobility`.
  - **Fix**: Each now has a target of at least 20 pt.
- **Mac widget checkbox was a 15 pt target** (fixed). It now has a 23 pt target, and the
  layout doesn't change.
- **iPhone widget checkbox** (fixed). It is now 30 by 34 pt, up from 26 by 30.
- **Cancel looked like the default button** (fixed). The Mac's custom confirmation sheet
  filled Cancel with the accent.
  - **Why**: `alerts.md › Buttons`: "you don't want to make a Cancel button the default
    button."
  - **Fix**: Cancel is never filled now. Empty Trash is the action the person chose, so
    Return confirms it and it isn't styled as destructive, as the same page asks.
- **I-beam pointer on the sidebar's Search button** (fixed). The button only opens Search.
  - **Why**: `pointing-devices.md › Pointers`.
  - **Fix**: It now shows the arrow.
- **iPhone widgets ignored Dynamic Type** (fixed). Words used fixed sizes.
  - **Why**: `widgets.md › Displaying text in widgets`.
  - **Fix**: Words now use text styles, capped where the layout holds. Medium Today rows
    open their task. Placeholders say "Open Openlist" instead of claiming an empty Inbox. A
    task's name on the Lock Screen is `privacySensitive()`.
- **Live Activity details** (fixed). The compact and minimal symbols now have VoiceOver
  labels that state "Working" or "Paused" rather than an action. Pause and Done are now
  12 pt apart, up from 8 (`accessibility.md › Mobility`).
- **Mac widgets' vibrant text** (fixed). Vibrant (in-background) text now uses opaque greys.
  - **Why**: `widgets.md › Vibrant`: "use opaque grayscale values, rather than opacities of
    white".

### Mac conventions

All of these are fixed.

- **Title-style capitalization** (Medium).
  - **What**: In-window buttons, the command palette and confirmation buttons used sentence
    case beside a title-case menu bar.
  - **Why**: `buttons.md › Content`: "Using title-style capitalization"; `menus.md ›
    Labels`.
  - **Fix**: They now use title style ("New Task", "Start Working", "Move To", "Restore and
    Quit"). Each palette command uses its menu bar name ("Mark as Done", "Plan for Today",
    "Find a Slot"). Settings row labels, hints and sentences keep sentence case.
- **Shortcut collisions** (Medium).
  - **Why**: `keyboards.md › Custom keyboard shortcuts`, and the standard shortcut table.
  - **Fix**:
    - ⌘E (Use Selection for Find) no longer means Inline Code. Format ▸ Inline Code and
      typed backticks remain.
    - ⇧⌘S (Save As) no longer stars. F still stars a row.
    - New Tasks by Voice moves from ⌥⌘V (Paste Style) to ⌥⌘R everywhere: the menu, the
      window's keys, Quick Add, the global-shortcut clash check and the docs.
- **Commands missing from the menu bar** (High).
  - **Why**: `the-menu-bar.md › App-specific menus`: "Even when commands are available
    elsewhere in your app, it's important to list them in the menu bar".
  - **Fix**:
    - A **List** menu now carries the list on show's own menu (move, duplicate, archive,
      Trash, pin, hours, triage). With no list on show, it stays with its items dimmed.
    - **View** gains Show/Hide Details (⌥⌘I, the system's inspector key) and the
      Calendar's Previous, Next and Jump to Today.
- **Errors in the bottom tray** (Medium).
  - **What**: Undo/redo, restore, reopen, erase and Work failures drained away in the
    bottom tray.
  - **Why**: `windows.md › Desktop`: "Avoid putting critical information or actions in a
    bottom bar".
  - **Fix**: They now go to the persistent notice under the toolbar
    (`Workbench.reportFailure`). The tray keeps successes with Undo.
- **Hold to erase** (Medium).
  - **What**: Mouse users erased with no confirmation, while keyboard and VoiceOver users
    were asked.
  - **Why**: `pointing-devices.md › Best practices`: "Provide a consistent experience in
    your app, whether people are using gestures, eyes, a pointing device, or a keyboard."
  - **Fix**: A click now asks, and a full hold still acts.

### iPhone and iPad

All of these are fixed.

- **Pointer and trackpad** (High, iPad).
  - **Why**: `pointing-devices.md`: controls should respond to the pointer.
  - **Fix**: The custom button styles take the system hover effects: a highlight for links
    and rows, and a lift for filled and round buttons. Chips, segments, dock tabs, the
    checkbox and sidebar rows have hover shapes matching what's drawn. A two-finger swipe
    opens a row's swipe actions.
- **A menu bar on iPad** (High).
  - **Why**: `the-menu-bar.md › iPadOS`.
  - **Fix**: File › New Task… ⌘N, Edit › Find ⌘F, View › Today, Inbox, Lists and Work
    (⌘1–⌘4), and In-App Settings… under the system's Settings item. ⌘, opens the system's
    Settings for the app, as on every iPad app.
- **Dynamic Type beyond the text** (Medium).
  - **Fix**: The Timeline's hour height, the field rows' label column and the icons in rows,
    chips and icon buttons scale with text size. Line limits lift at accessibility sizes, and
    icon buttons show the Large Content Viewer on a long press.
- **Timeline targets** (Medium).
  - **Fix**: Blocks are at least 28 pt tall, and blocks big enough get a 44 pt checkbox
    target. Smaller blocks keep VoiceOver's Complete action.
- **Today by colour alone** (Medium).
  - **Fix**: The Activity heatmap and the Timeline's week strip say ", Today" to VoiceOver,
    and the week strip marks today with a dot as well as a tint.
- **Confirmation where an action can't be undone, and nowhere else** (Medium).
  - **Fix**: A tap on Hold to Empty Trash asks. Moving a list to Trash from its page acts at
    once with Undo, so its dialog is gone. Swiping Capture down with a draft asks before
    discarding.
- **Sheets and covers** (Low).
  - **Fix**: Sheets that are short or full of fields have no grabber. Working closes with ✕,
    as Triage does.
- **Words** (Low).
  - **Fix**: Sentence case throughout ("Try again", "Keep for later", "My lists"). Each action
    has one name ("Plan for today", "Move to Trash"). Errors say "Couldn't …" and what to do
    next, without raw error text.
- **The tray with Switch Control** (Low).
  - **Fix**: The longer time before the tray goes now also applies under Switch Control, as
    it already did under VoiceOver.

After the pass, two changes were made at the owner's request:

- **Today shows only today.** The date header with its arrows and the week strip are gone.
  Other days live on the Timeline, which keeps its own day and week strip. "Look at tomorrow"
  on a clear day opens the Timeline on tomorrow.
- **Capture's caret stays at the end of what's typed.** The field was a clear text field
  under tinted `Text`, and the two wrapped differently, because `Text` moves a word down
  rather than leave it alone on the last line. Once a title wrapped, the caret landed inside
  the words on screen. The field is now one text view that draws the tints itself
  (`CaptureTextView.swift`).


## Craft notes

- **Point of view** (keep). The monochrome paper and ink, with colour only where it means
  something, is specific to a notebook-like task app and is applied with discipline. The
  serif lives in titles only. Controls, rows and data use the system font, the split
  `branding.md` recommends: "familiar components carry navigation and controls."
- **Signature element** (keep). The dock's capsule with the ink **+** beside it. Labelling
  the tabs added words, not decoration, and the capsule, glass and **+** are unchanged.
- **Remove one accessory** (Low). The Mac's sidebar footer holds New list, Trash and
  Settings. Trash already has a home in the navigation, and Settings belongs to the app menu
  (see below), so the footer could shrink to New list alone.

## What works (keep it)

- **Type.** Every iPhone type role maps to a system text style, so it follows Dynamic Type.
  At accessibility sizes, layouts stack text above trailing metadata
  (`OLRows.swift`, `OLCards.swift`, `OLTaskRow.swift`).
- **Undo instead of alerts.** Trashing and completing use the Undo tray rather than alerts
  (`alerts.md`: "Avoid displaying alerts for common, undoable actions"). Disabled controls
  explain themselves when tapped.
- **VoiceOver.** Checkboxes, swipe actions and drags all have accessibility actions, and
  every screen has an escape action. `OLIconButton` can't be built without a label.
- **The Mac menu bar.** It mirrors the toolbar and the row context menu. Toggled items keep
  accurate titles, and unavailable items are disabled rather than hidden.
- **44 pt targets on iPhone.** They come from padding, not from enlarged visuals.
- **Live Activity timing.** It counts on the system clock (`Text(timerInterval:)`,
  `ProgressView(timerInterval:)`), with no per-second updates.

## Recommended next

These follow the HIG but would change the product's structure, so they are recommendations
rather than part of this pass. Each one names the trade-off.

1. **A Mac Settings window** (High). Done: ⌘, and the sidebar's gear open a `Settings`
   scene whose toolbar tabs are General, Appearance, Calendar, Labels, Library and Agents,
   and which reopens on the last pane. `Workbench.go(.settings)` opens it through SwiftUI's
   `openSettings`; Edit Hours and the snapshot notice's Show in Settings open it on their
   pane. The `.settings` route remains only for the checks, which have no window to open.
   - **Why**: `settings.md › Desktop (macOS)`: "When people choose the Settings item in your
     app's or game's App menu, your custom settings window opens."
2. **System window chrome on the Mac** (High).
   - **What**: `.hiddenTitleBar`, the hand-drawn 52 pt toolbar, the moved traffic lights
     and the fixed 236 pt `HStack` sidebar.
   - **Cost**: Without system chrome the toolbar can't be customised or hidden, nothing dims
     when the window is inactive, and the sidebar can't be resized.
   - **Why**: `windows.md › Best practices`: "Avoid making custom window frames or controls".
   - **Path**: Move in stages to `NavigationSplitView`, `.toolbar(id:)` and
     `.inspector(isPresented:)`, keeping the paper look in the content.
3. **System navigation bars on iPhone** (High).
   - **What**: Screens hide the system bar and draw their own, with swipe-back restored
     through `SwipeBack.swift`.
   - **Cost**: That loses the bar's material and scroll-edge effect, the Back button's
     history menu, and iPhone Duo's side placement.
   - **Why**: `toolbars.md › Navigation`; `designing-for-iphone-duo.md › Vertical controls`.
   - **Path**: Keep the serif header in the content and move the buttons into `.toolbar`.
4. **iPhone Duo and the custom dock** (High, can't be verified without Device Hub).
   - **Why**: The system moves standard tab bars to the side on the outer display
     (`designing-for-iphone-duo.md › Vertical controls`). The dock is pinned to the bottom.
   - **Suggestion**: When the vertical size class is compact, fall back to the system
     `TabView` tab bar, with the **+** as a toolbar item.
5. **Mac sidebar depth** (Medium).
   - **What**: Sections, then lists, then child lists, which can go deeper than the two
     levels `sidebars.md › Best practices` suggests.
   - **Suggestion**: Start child lists collapsed.
6. **In-app Reduce motion toggles** (Medium, a deliberate deviation for now).
   - **Why**: `settings.md › Best practices` advises against copying system settings.
   - **Why keep them**: The toggles stay so people can calm Openlist without changing every
     app. The system setting is always honoured.
7. **Live Activity stale state** (Medium).
   - **What**: No `staleDate` is set and no summary is shown when a session ends
     (`live-activities.md › Starting, updating, and ending a Live Activity`).
   - **Suggestion**: Set `staleDate` to the session's end, show "Time's up" when stale, and
     end with "Done · 48 min" dismissed after 15 minutes.

## Platform notes

- **iPhone Duo.** The iPhone app follows size classes, keeps functions the same at every
  size, and uses no fixed widths or `UIScreen.main`. Its custom dock and top bars won't move
  to the side on the outer display (see 3 and 4 above). Check it in Xcode's Device Hub.
- **Capitalization.** On the Mac, buttons and menu items use Apple's title style
  (`buttons.md › Content`, `menus.md › Labels`), as the menu bar always did. The iPhone keeps
  sentence case as a deliberate house style, applied consistently, which `writing.md ›
  Adopt capitalization rules` allows.

## Keeping it this way

- New colours go through `OLColorPair` (iOS) or `NX.dynamic` (Mac) with increased-contrast
  values. `DesignTokenTests` checks the iPhone tokens' contrast in all four states.
- Words stay at least 11 pt on iPhone and 10 pt on the Mac, scale with Dynamic Type on
  iPhone and in iOS widgets, and never rely on colour alone.
- Motion on iPhone and iPad goes through `OLStyle`: `style.animation(_:)` for movement,
  which Reduce motion drops, and `style.fading(_:)` for changes that should still be seen.
  Symbol effects need nothing more, as the root, and the sheets, covers and iPad popover it
  presents, remove them under either Reduce motion.
  Keep the playful moments where they reward something (a tick, an add, a finished day),
  and keep what's seen tens of times a day small and under 300 ms.
- Re-run the skill's review (`SKILL.md › Review process`) on any new screen. Load
  `accessibility.md`, `layout.md`, `typography.md`, `color.md` and the platform page first.
