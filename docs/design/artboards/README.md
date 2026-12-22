# Artboards

The design for each screen, one HTML file per artboard. Open a file in a browser,
or render them all to images with Google Chrome installed:

```sh
./docs/design/render.sh        # writes PNGs to build/design
```

Names starting with `Mac` are the Mac's screens and `Phone` the iPhone's. `Main`
is the Mac's Today, `Pad` is the iPad's Today, and `Widgets` covers the widgets,
Live Activity and Dynamic Island. Comments in the code use these names to say
which design they follow.

The app has moved on in places. Where they differ, the app and
[the design guide](../../DESIGN.md) are right. The largest changes since are
Upcoming as a place of its own, Inbox beside Today, and the iPhone's five-tab dock.

`MacInbox` and `OneClickDate` are templates for interactive prototypes, so text in
`{{braces}}` is filled in by the script at the end of each file.
