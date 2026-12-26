// Compare the application's font metrics with a rendered line, then
// exercise NextWordWrap's word floor, truncation and row layout.

import AppKit
import SwiftUI

/// The theme's namespace, which NextTextLine.swift extends.
enum NX {}

var failures = 0, checks = 0

@MainActor
func check(_ c: Bool, _ label: String, _ detail: @autoclosure () -> String = "") {
    checks += 1
    if !c { failures += 1; print("FAIL  \(label)\(detail().isEmpty ? "" : " — \(detail())")") }
}

/// How tall SwiftUI lays `view` out, rounded up to whole points as a
/// hosting view's fitting size is.
@MainActor
func height<V: View>(_ view: V) -> CGFloat {
    NSHostingView(rootView: view.fixedSize()).fittingSize.height
}

MainActor.assumeIsolated {
    // One line, at every half point the UI's text uses and the rows' 13.8,
    // in each weight and in SF Mono.
    let weights: [(Font.Weight, String)] = [(.regular, "regular"), (.medium, "medium"), (.semibold, "semibold"), (.bold, "bold")]
    for size in Array(stride(from: CGFloat(8), through: 23.5, by: 0.5)) + [13.8] {
        for (weight, name) in weights {
            let system = height(Text("Hg").font(.system(size: size, weight: weight)))
            check(system == NX.lineHeight(size), "\(size)pt \(name) line", "SwiftUI \(system), helper \(NX.lineHeight(size))")
            let mono = height(Text("Hg").font(.system(size: size, weight: weight, design: .monospaced)))
            check(mono == NX.lineHeight(size), "\(size)pt \(name) mono line", "SwiftUI \(mono), helper \(NX.lineHeight(size))")
        }
    }

    // The screen header's sans title, bold 27, past the half points above.
    let header = height(Text("Hg").font(.system(size: 27, weight: .bold)))
    check(header == NX.lineHeight(27), "27pt bold header line", "SwiftUI \(header), helper \(NX.lineHeight(27))")

    // A word floor is the widest word, ending at a space or after a dash, as
    // SwiftUI breaks: that word keeps to a line at the floor, which is never
    // more than a point or two over where SwiftUI would break inside it.
    for (text, word, size, semibold, kerning) in [("Weekend in Kyoto", "Weekend", CGFloat(13), false, CGFloat(0)),
                                                  ("Board presentation", "presentation", 13, true, 0),
                                                  ("10:00–10:30", "10:00–", 12, false, 0),
                                                  ("PLANNED NOW", "PLANNED", 11, true, 0.66)] {
        let weight: NSFont.Weight = semibold ? .semibold : .medium
        let floor = NX.wordFloor(text, size: size, weight: weight, kerning: kerning)
        @MainActor func wordLines(_ width: CGFloat) -> CGFloat {
            height(Text(word).font(.system(size: size, weight: semibold ? .semibold : .medium)).kerning(kerning)
                .lineHeight(.exact(points: size)).frame(width: width).fixedSize(horizontal: false, vertical: true)) / size
        }
        check(floor == NX.wordFloor(word, size: size, weight: weight, kerning: kerning) && floor < NX.wordFloor(text.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "–", with: ""), size: size, weight: weight, kerning: kerning),
              "\(text)'s floor is \(word)'s", "\(floor)")
        check(wordLines(floor).rounded() == 1 && wordLines(floor - 2.5).rounded() == 2, "\(word) keeps to a line at its floor, and just under it breaks",
              "\(wordLines(floor)) and \(wordLines(floor - 2.5)) lines at \(floor)")
    }
    // Under its floor a text keeps to one truncated line; at it, it wraps at words.
    let kyoto = NX.wordFloor("Weekend in Kyoto", size: 13, weight: .medium)
    @MainActor func name(_ width: CGFloat) -> CGFloat {
        height(Text("Weekend in Kyoto").font(.system(size: 13, weight: .medium)).lineHeight(.exact(points: 13))
            .nxWordFloor(kyoto).frame(width: width))
    }
    check(name(kyoto) == 26 && name(kyoto - 1) == 13 && name(400) == 13, "a floored name wraps at words, and truncates under its floor",
          "\(name(kyoto)), \(name(kyoto - 1)) and \(name(400))")

    // The Planned now banner's row, as NextCalendar lays it out: squeezed,
    // the title wraps first, then the label and time, none inside a word,
    // so even the 324pt page of the narrowest window keeps it a few lines
    // tall; at its widest it's the design's 48pt, 10 + 28 + 10.
    @MainActor func banner(_ title: String, width: CGFloat) -> CGFloat {
        let titleLine = 13 * 1.2
        return height(NXFlexRow(spacing: 12) {
            Circle().frame(width: 8, height: 8)
            Text("Planned now").font(.system(size: 11, weight: .semibold)).kerning(0.66).textCase(.uppercase)
                .lineHeight(.exact(points: 11)).offset(y: (11 - NX.lineHeight(11)) / 2)
                .nxWordFloor(NX.wordFloor("PLANNED NOW", size: 11, weight: .semibold, kerning: 0.66))
                .layoutPriority(1)
            Text(title).font(.system(size: 13, weight: .semibold))
                .lineHeight(.exact(points: titleLine)).offset(y: (titleLine - NX.lineHeight(13)) / 2)
                .nxWordFloor(NX.wordFloor(title, size: 13, weight: .semibold))
            Text("10:00–10:30").font(.system(size: 12, weight: .medium))
                .lineHeight(.exact(points: 12)).offset(y: (12 - NX.lineHeight(12)) / 2)
                .nxWordFloor(NX.wordFloor("10:00–10:30", size: 12, weight: .medium))
                .layoutPriority(1)
            HStack(spacing: 5) {
                Image(systemName: "play.fill").font(.system(size: 11)).frame(height: 14)
                Text("Start").font(.system(size: 12, weight: .semibold)).padding(.vertical, (12 - NX.lineHeight(12)) / 2)
            }
            .padding(EdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12))
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 12))
        .frame(width: width))
    }
    let long = "Prepare the quarterly board presentation and speaker notes"
    for width in [CGFloat(324), 384, 450, 520, 640] {
        let tall = banner(long, width: width)
        check(tall >= 48 && tall <= (20 + 4 * 13 * 1.2).rounded(.up), "a long Planned now title keeps the banner a few lines tall at \(width)pt", "\(tall)")
    }
    check(banner(long, width: 800) == 48 && banner("Draft Q3 OKRs", width: 450) == 48, "a Planned now title that fits keeps the banner 48pt")
    check(banner("Reimplementation of the importer", width: 324) == 48, "a word too wide for the narrowest banner truncates the title rather than breaking it")
}

print(failures == 0 ? "✅ \(checks) line-height checks passed" : "❌ \(failures)/\(checks) failed")
exit(failures == 0 ? 0 : 1)
