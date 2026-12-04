# Session B: Inbox, Triage, Capture

The ios-taste pass over the capture-and-clear loop: Capture puts a thought
in, the Inbox says how much is waiting and how stale it is, Triage deals
with it one card at a time. Tokens, type roles and components are
[`IOS_TASTE.md`](../IOS_TASTE.md)'s; what this session added is in
`OpenlistiOS/Design/OLInboxParts.swift`.

## Inbox (utility)

```swift
// 0.5s: A big number of what's waiting over a three-tone bar of how old it
// is, a gold Triage capsule under them, then quiet rows.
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
| How old they are | `OLCompositionBar` by the day each came in: today, yesterday, earlier. Collection gold → amber → copper (3, 2, 1): warmer as it ages, ending on the Inbox's own copper; never brick (0), which reads as late. A legend of counts, not shares: "2 today" says more than "33%" of six. With Increase Contrast, where those tones all turn pale, the bar is the Inbox's own (`InboxAgeBar`): taller, three steps of lightness about 2:1 apart ending on a rust, 2 pt of page between parts, each part's count printed inside it |
| Start triage | `.olPrimaryButton(block: true)`, the screen's one filled button |
| The rows | `OLCardRows` of `OLTaskRow`, unchanged: quiet, newest first, each with its age |

Should-have: "Review what you kept" as the outline secondary once
everything left was set aside; the snoozed group; the No date link.
Empty: `OLSkeletonState(.rows(3))`, the ghost of the rows that will be
there, not a disc and a sentence.

## Triage (dashboard)

```swift
// 0.5s: One task in large type on a warm gradient card as tall as its
// words, a gold segmented bar filling across the top, the choices under it
// and the decisions right under those, the gold Next at the right.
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
| The task | Hero card: the title at `.title` semibold on a mesh of the card's identity: the Inbox's copper from Work's amber (not `OLMeshFill(PhoneTab.inbox.identity)`, whose deep corner is collection 0's brick and read as late), or, once a list is picked or for a No date card, that list's own colour (`OLPosterBackground.tones`). The card becomes the decision: pick Home and it turns Home's green. It's as tall as what's on it (round 3 undid round 2's fixed 212/264 pt and the iPad's growth into spare height, which left a poster of empty gradient): the header, 24 pt, the title, its facts. On a phone it keeps two of the title's lines whatever its length, so a one-line task doesn't deal a shorter card and move the decisions; not at the accessibility sizes. Everything on it is ink, since grey and the accent's words don't hold contrast on every tone |
| Where and when | A second, plain card of choices, Move to and When, set out by its width (`TriageChoiceArrangement`): chips on a phone; at the accessibility sizes rows the column's width whose names wrap (`TriageChoiceRow`), so "Weekend in Kyoto" is never cut to "Weekend in Ky…"; 560 pt or wider (an iPad's 760 pt column) the Mac's card, the lists as rows with their open counts on the left and the next eight days as tiles on the right (`TriageDayGrid`, a dot for each task already due that day, up to four), with Pick a date under them; a No date card, with no lists beside them, lays all eight days across. Today's and tomorrow's tiles are named so for VoiceOver. Chips wrap in `TriageFlowLayout`, which never leaves one chip alone under a row of three or more (the calendar chip on a row of its own in an iPad's portrait column) |
| Progress | `OLSegmentedProgress`: one segment a card, filled in the ring's amber → gold, the current one marked, beside "2 of 6" |
| Decide | One row of named discs: Trash alone at the leading edge, in ink, set apart by position (the DNA: destructive by position, not red); Snooze and Already done (a plain disc, its tick in the status green) grouped at the trailing side with the forward action. Each disc is named under it (Trash, Snooze, Done, Skip), as Working names Stop, Pause and Done. Skip (leaves the card where it is for another pass) is a plain disc with its arrow in the accent's words; once a list or day is picked it becomes Next, the row's one filled disc: picking upgrades it. Its slot keeps the wider of the two names' room, so Snooze and Done never shift as it turns (round 3: the Skip capsule was narrower than Next's and the only decision without a name). The row stands right under the choices, where the eye already is, wherever the page holds the bar, the switch, the hand, the row and the tray's place under it (`TriageScreen.decisionsInline`, from measured heights, the keyboard left out); else (the accessibility sizes, a long Move to, a small phone) it waits at the thumb in a dock of solid page fading in over its top 16 pt, its names reaching into the home indicator's room as the dock's tab names do. On an iPad it's always under the choices |
| Finished | A closed gradient ring around the number reviewed, the serif title, then one tile per kind of decision (Filed, Dated, Done, Snoozed, Skipped, In Trash) with its count: all in one row where every tile holds its name on one line, else rows of three (two for four kinds), else one a row, measured, so no name breaks mid-word. The switch goes once the pass is done; its job passes to a link under the tiles to the other pass when it has cards ("4 without a date in your lists ›", "2 to triage in the Inbox ›"), worded as the Inbox's own. The primary action pinned at the thumb, or on an iPad right under the tiles with the whole summary at the top of the column, under the progress, no room left standing above the ring. A success haptic as it lands |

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
| Where it goes | The lists as chips, the Inbox with the tray glyph its tab wears. On a phone one line that scrolls sideways, leaving the few lines above the keyboard free; in a form sheet or popover 440 pt or wider (an iPad's) they wrap, the first nine and the one picked, every list behind More |

## Components added (`OpenlistiOS/Design/OLInboxParts.swift`)

| Component | What it is |
| --- | --- |
| `OLSegmentedProgress(done:total:showsCurrent:)` | A batch's progress, one segment a step, done ones in the ring gradient spread over the whole bar, the current in `lineStrong`; continuous past 24 steps. Hidden from VoiceOver: pair it with a count |
| `OLTokenChip(_:symbol:glyph:dot:fill:foreground:symbolTint:)` | A small capsule on any fill/words pair the tokens guarantee (a collection `fill` under ink, a soft status chip under its words) |
| `OLStatTile(_:title:symbol:tint:)` | A count in a small card: glyph, small rounded figure, name; one VoiceOver element ("Filed, 2") |
| `OLPrimaryLabel(_:symbol:block:)` | A filled primary button's words, white on the accent, muted when disabled. Needed inside `OLScreen`, whose column sets `foregroundStyle(OL.ink)`: that overrides `.borderedProminent`'s white, and ink on the accent is under 4:1. Worth folding into `olPrimaryButton()` itself |

Also, outside `Features/`: `Platform/CaptureTextView.swift` gained `textStyle` (the field at title 2) and `example` (a placeholder line in the prompt's grey, sized into the field's height; VoiceOver still hears "New task"). Capture is its only user.

## Known limits

- The Increase Contrast age bar's colours are the Inbox's own (`InboxAgeTone`), not tokens: the collection's `text` tones lighten to near-white in dark with Increase Contrast, which suits words, not three parts of a bar.
