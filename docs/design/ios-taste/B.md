# Session B: Inbox, Triage, Capture

The ios-taste pass over the capture-and-clear loop: Capture puts a thought
in, the Inbox says how much is waiting and how stale it is, Triage deals
with it one card at a time. Tokens, type roles and components are
[`IOS_TASTE.md`](../IOS_TASTE.md)'s; what this session added is in
`OpenlistiOS/Design/OLInboxParts.swift`.

## Inbox (utility)

```swift
// 0.5s: A big number of what's waiting over a bar of how old it is, ink
// growing stronger as it ages, a filled Triage capsule under them, then
// quiet rows. On an iPad, the rows on the left and the first one's triage
// card on the right.
```

**Who.** Someone who has been capturing all day (the +, the widget, the
share sheet, voice) and opens the Inbox in a lull: on the sofa in the
evening, on a train, between meetings. They have a minute or two and want
the pile gone, or at least smaller.

**What they feel.** Efficient and calm, with a nudge when things have sat
too long. Not alarmed: nothing in the Inbox is late, it's just unsorted.

**Goals.** Primary: start triage. Secondary: tick or open one row, file
several at once (Select), see what's snoozed and when it's back, reach the
lists' tasks without a date. Pain point: an Inbox that grows quietly until
it's a second to-do list nobody reads.

**Features → components.**

| Must-have | Component |
| --- | --- |
| How many are waiting | Hero figure (`.olHeroFont()`, ink: utility mode), unit "to triage" in small caps |
| How old they are | `OLCompositionBar` by the day each came in: today, yesterday, earlier, in ink at three strengths (0.3, 0.65, 1), so the oldest is the strongest in light, dark and Increase Contrast alike (round 4: the warm tones flipped in dark, earlier the faintest). Not red, which means late, and nothing in the Inbox is late. A legend of counts, not shares: "2 today" says more than "33%" of six. With Increase Contrast the bar is the Inbox's own (`InboxAgeBar`): taller, 2 pt of page between parts, each part's count printed inside it, ink on the faint part and the page on the two stronger, 4.5:1 or more on each |
| Start triage | `.olPrimaryButton(block: true)`, the screen's one filled button |
| The rows | `OLCardRows` of `OLTaskRow`, unchanged: quiet, newest first, each with its age |

Should-have: "Review what you kept" as the outline secondary once
everything left was set aside; the snoozed group; the No date link.

**On a wide window (an iPad's, either way up).** The Inbox triages in
place (`InboxTriagePane`, round 4): the rows in a column on the left, a
phone's measure (45% of the page, 340–420 pt), a hairline, and on the right
the picked row's triage card, the same card, choices and decisions Triage
deals (`TriageCard`, `TriageDecisions`), its top level with the first row's
top (round 5: centred in the column, it started halfway down the page,
beside nothing), the decisions one cluster under the choices. The first
row's place is measured in the rows' own column (`FirstRowTop`), so it holds
still as they scroll. The first row still to triage is
picked as the page opens, a tap on a row picks it (lit in the selection
wash) rather than opening it, and each decision moves on to the next row
down still to triage, then round to the first. Decisions are made on the
Inbox's own pass, so the hero's count, Undo and a later Triage agree. With
none left, the finished pass stands in the column (the ring, the tally,
Review what you skipped). Triage one by one and Review what you skipped
leave the rows' column there: the card does their job. The split needs
341 pt of rows and 400 of card (`InboxScreen.splitWidth`); a task opened in
a column beside the page takes that room, and the Inbox is one column
again. The No date link still opens Triage's No date pass as a page; the
iPhone and a compact window are unchanged.
Empty: `OLSkeletonState(.rows(3))`, the ghost of the rows that will be
there, not a disc and a sentence.

## Triage (dashboard)

```swift
// 0.5s: One task in large type on a card as tall as its words, faintly
// tinted with its list's colour, a segmented bar filling across the top,
// the choices under it and the decisions at the thumb, Next filled at the
// right.
```

**Who.** The same person, now committed: thumb on the screen, a decision
every few seconds, one card at a time. Anything that makes them read
instead of decide slows the pass.

**What they feel.** Focused while it runs (one thing on screen, nothing
else asking), then accomplished: the pass is done and they can see what
they decided.

**Goals.** Primary: decide this card: where it goes, when, or that it's
done, gone, or for later. Secondary: fix its title, open its details,
switch to the No date pass. Pain point: losing track of how far through
the pile you are, and a destructive button sitting where the thumb rests.

**Features → components.**

| Must-have | Component |
| --- | --- |
| The task | Hero card: the title at `.title` semibold on the page's own card, faintly tinted from its top in the list's colour as a list's page is (`TriageWash`, at the page's own strength, `OLListWash.strength`, eased out to nothing at the card's foot: a tint, not a fill). An Inbox card is a plain card until a list is picked; a No date card wears its own list's. The header is one quiet line in the secondary ink at the meta size, sentence case: the list's emoji, then where it is and how long it has waited ("🏔 Weekend in Kyoto · 3 days ago", "Captured 4 days ago" after the Inbox's tray). The emoji is the line's first character, so at the accessibility sizes it wraps as a sentence does, back to the card's edge. Round 5 (owner decision O2: all words are ink) took it out of the list's colour and the small capitals, which were the loudest words on the card. Round 4 replaced the full-bleed mesh of the list's poster tones, the loudest colour in the app. The card still becomes the decision: pick Home and it takes Home's wash. It's as tall as what's on it (round 3 undid round 2's fixed 212/264 pt and the iPad's growth into spare height, which left a poster of empty gradient): the header, 24 pt, the title, its facts. On a phone it keeps two of the title's lines whatever its length, so a one-line task doesn't deal a shorter card and move the decisions; not at the accessibility sizes. The title and its facts are ink |
| Where and when | A second, plain card of choices, Move to and When, set out by its width (`TriageChoiceArrangement`): chips on a phone; at the accessibility sizes rows the column's width whose names wrap (`TriageChoiceRow`), so "Weekend in Kyoto" is never cut to "Weekend in Ky…"; 560 pt or wider (an iPad's 760 pt column) the Mac's card, the lists as rows with their open counts on the left and the next eight days as tiles on the right (`TriageDayGrid`, a dot for each task already due that day, up to four), with Pick a date under them; a No date card, with no lists beside them, lays all eight days across. Today's and tomorrow's tiles are named so for VoiceOver. Chips wrap in `TriageFlowLayout`, which never leaves one chip alone under a row of three or more (the calendar chip on a row of its own in an iPad's portrait column) |
| Progress | `OLSegmentedProgress`: one segment a card, filled in the ring's amber → gold, the current one marked, beside "2 of 6" |
| Decide | `TriageDecisions`, one row of named discs: Trash in ink, set apart by position (the DNA: destructive by position, not red); Snooze and Already done (a plain disc, its tick in the status green) grouped with the forward action. On a phone Trash stands alone at the leading edge, the rest at the trailing side; on an iPad (and beside the Inbox's rows) the four are one cluster centred under the choices, Trash 24 pt off the other three (12 pt apart), rather than 800 pt across the column. Each disc is named under it (Trash, Snooze, Done, Skip), as Working names Stop, Pause and Done. Skip (leaves the card where it is for another pass) is a plain disc with its arrow in the accent's words; once a list or day is picked it becomes Next, the row's one filled disc: picking upgrades it. Its slot keeps the wider of the two names' room, so Snooze and Done never shift as it turns (round 3: the Skip capsule was narrower than Next's and the only decision without a name). On a phone the row waits at the thumb on every card (round 4: it stood under the choices where they were short enough, so it jumped up the screen on a No date card), in a dock of solid page fading in over its top 16 pt, its names reaching into the home indicator's room as the dock's tab names do. On an iPad it's always under the choices, and the progress bar (with × and "1 of 6"), the switch, the card, its choices and the cluster stand as one block in the middle of the page (`TriageCentring`), the card right under the bar that counts it; lifted only where the block is too tall to leave the tray's room under it. Round 5: with the bar at the page's top and the rest centred under it, about 160 pt of nothing stood between the bar and the card |
| Finished | A closed ring around the number reviewed, the serif title, then one centred line of what each decision took (`TriageTallyLine`) in the age legend's manner: the decision's glyph, its count in ink, its word in grey ("1 filed  1 dated  1 done  1 snoozed  1 skipped  1 in Trash"), decisions none took left out, wrapping between entries, never inside one; one VoiceOver line. Round 4 replaced six cards that each said "1". The switch goes once the pass is done; its job passes to a link under the tiles to the other pass when it has cards ("4 without a date in your lists ›", "2 to triage in the Inbox ›"), worded as the Inbox's own. The primary action pinned at the thumb, or on an iPad right under the tally, the bar, the ring and the tally one block centred in the page as a card is. A success haptic as it lands |

## Capture (utility sheet)

```swift
// 0.5s: One line of large type, coloured chips under it for what it
// understood, and a gold Add capsule in the corner; the keyboard below.
```

**Who.** Someone mid-something who just remembered a thing: walking, in a
meeting, cooking. They tap +, type a line, and want it gone from their head
in under five seconds, trusting the date and list were understood.

**What they feel.** Fast and sure. The sheet should feel like the system's
own: a field, a clear Add, nothing to read.

**Goals.** Primary: type and add. Secondary: check or change what the
tokens were read as (date, list, priority, label, estimate, repeat); pick a
list; add a note; say it instead. Pain point: a date read wrongly that you
only notice later, and forms that slow a two-second thought down.

**Features → components.**

| Must-have | Component |
| --- | --- |
| The task | The field at `.title2` (22, up from 20): the sheet's hero |
| What Add saves | `OLTokenChip`s in palette colours, each a menu: the date and repeat on Today's gold (collection 3), the estimate on Work's amber (collection 2), priority in its status colour (high on `dangerSoft`), a list with its own glyph, a label with its own dot |
| Add | A filled primary capsule (`.olPrimaryButton()`), the sheet's one, with Cancel as a link |
| Empty | The field's prompt is a real example from the person's own lists ("Pay the water bill fri !high @Home"), all in the prompt's grey as the Mac's Quick Add draws it: what can be typed, shown, not explained. Tinted tokens would read as words already typed; they're for real input. The grey is `muted`'s standard value even with Increase Contrast, whose `muted` (0xD8D8D8 in dark) is nearly the ink and made the example read as typed; the standard grey still holds over 4.5:1 on the sheet |
| Where it goes | The lists as chips, the Inbox with the tray glyph its tab wears. On a phone one line that scrolls sideways, leaving the few lines above the keyboard free; in a form sheet or popover 440 pt or wider (an iPad's) they wrap, the first nine and the one picked, every list behind More. At the accessibility sizes they wrap anywhere (round 5: a sideways line showed one chip and a half, cut at the sheet's edge), and show only the list it goes to and More, as the field and its chips leave about a line over the keyboard; and the sheet scrolls, as tall as it holds as far as there's room, so nothing is cut off over the keyboard |

## Components added (`OpenlistiOS/Design/OLInboxParts.swift`)

| Component | What it is |
| --- | --- |
| `OLSegmentedProgress(done:total:showsCurrent:)` | A batch's progress, one segment a step, done ones in the ring gradient spread over the whole bar, the current in `lineStrong`; continuous past 24 steps. Hidden from VoiceOver: pair it with a count |
| `OLTokenChip(_:symbol:glyph:dot:fill:foreground:symbolTint:)` | A small capsule on any fill/words pair the tokens guarantee (a collection `fill` under ink, a soft status chip under its words) |
| `OLPrimaryLabel(_:symbol:block:)` | A filled primary button's words, white on the accent, muted when disabled. Needed inside `OLScreen`, whose column sets `foregroundStyle(OL.ink)`: that overrides `.borderedProminent`'s white, and ink on the accent is under 4:1. Worth folding into `olPrimaryButton()` itself |

Also, outside `Features/`: `Platform/CaptureTextView.swift` gained `textStyle` (the field at title 2) and `example` (a placeholder line in the prompt's grey, sized into the field's height; VoiceOver still hears "New task"). Capture is its only user.

Also in `Features/`: `Triage/TriageDecisions.swift` holds what both Triage and the Inbox's pane deal with: `TriageDecider` (what each decision does, on its pass), `TriageDecisions` (the discs, a row or a cluster) and `TriageSheets` (Pick a date, More's lists and Snooze's date, landing on the card they were opened on); `Inbox/InboxTriagePane.swift` is the Inbox's right-hand column.

## Known limits

- The age bar's strengths are opacities of `OL.ink` over the page, so the parts and their counts hold their contrast for ink near black or near white on a near-white or near-black page; a coloured page would need them checked again.
- Beside the Inbox's rows a row's VoiceOver hint still says "Opens the task" (`OLTaskChipRow`'s), where a tap shows its card.
