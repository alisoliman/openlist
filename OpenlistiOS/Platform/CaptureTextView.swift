//
//  CaptureTextView.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

/// Capture's field: one text view that takes the typing and draws the
/// tokens' tints itself, so the caret and the words share one layout.
///
/// It was a clear SwiftUI field under tinted `Text`, and the two wrapped
/// differently: `Text` moves a word down rather than leave one alone on the
/// last line, the field doesn't, and the caret landed inside the words drawn.
struct CaptureTextView: UIViewRepresentable {
    /// A stretch of the text and how it's drawn.
    struct Run: Equatable {
        enum Mark: Equatable { case underline, strikethrough }
        let text: String
        let color: UIColor
        var mark: Mark?
        /// The token's wash, a rounded rectangle behind its words.
        var wash: UIColor?
        /// Set in semibold, as a token is.
        var bold = false
    }

    @Binding var text: String
    @Binding var isFocused: Bool
    /// The field's name to VoiceOver, and its placeholder unless `example` is given.
    let prompt: String
    /// The text's runs, in order; ignored while they don't spell `text`.
    let runs: [Run]
    /// The words' text style: title 3, or larger where the field is a
    /// screen's subject.
    var textStyle: UIFont.TextStyle = .title3
    /// A line drawn in the empty field instead of `prompt`, in the prompt's
    /// grey: an example of what can be typed. VoiceOver still hears `prompt`.
    var example: String?
    /// Room between wrapped lines, for the tokens' washes.
    var lineSpacing: CGFloat = 0
    /// The note scrolls beyond its last visible line. Return writes a
    /// newline there, while the title uses Return to add the task.
    var lineLimit: Int?
    /// Text put in at once with line breaks in it, as a paste is: the words
    /// to put in its place, or nil when the screen has taken its lines. The
    /// note has none, and keeps the lines as they are.
    var onLines: ((String) -> String?)?
    let onReturn: (() -> Void)?

    func makeUIView(context: Context) -> FieldView {
        let view = FieldView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.isScrollEnabled = lineLimit != nil
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.returnKeyType = onReturn == nil ? .default : .next
        view.accessibilityLabel = prompt
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: FieldView, context: Context) {
        context.coordinator.parent = self
        view.font = Self.font(for: context.environment, style: textStyle)
        view.tintColor = OL.Pair.accent.uiColor
        view.placeholder = example ?? prompt
        view.lineSpacing = lineSpacing
        view.reducesMotion = context.environment.olStyle.reduceMotion
        if view.text != text { Self.replace(view, with: text, keepingFromEnd: 0) }
        Self.style(view, runs: runs)
        view.wantsFocus = isFocused
        if isFocused != view.isFirstResponder {
            // After this update: the view may not be in its window yet.
            DispatchQueue.main.async {
                guard view.wantsFocus != view.isFirstResponder else { return }
                if view.wantsFocus { view.becomeFirstResponder() } else { view.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: FieldView, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let bounds = CGSize(width: width ?? .greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        let fit = view.sizeThatFits(bounds)
        // An empty field is as tall as the placeholder it draws.
        let prompt = view.text.isEmpty ? view.placeholderLabel.sizeThatFits(bounds).height : 0
        let font = view.font ?? Self.font(for: context.environment, style: textStyle)
        let height = max(fit.height, ceil(prompt), ceil(font.lineHeight))
        // TextKit includes leading on each line. Omitting it clips the first
        // visible line when a long note scrolls to the caret.
        let limit = lineLimit.map { ceil((font.lineHeight + font.leading) * CGFloat($0)) } ?? height
        return CGSize(width: width ?? fit.width, height: min(height, limit))
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    /// Title 3, as the field was, or `style`, at the text size and weight in effect.
    static func font(for environment: EnvironmentValues, style: UIFont.TextStyle = .title3) -> UIFont {
        let traits = UITraitCollection { traits in
            traits.preferredContentSizeCategory = UIContentSizeCategory(environment.dynamicTypeSize)
            traits.legibilityWeight = environment.legibilityWeight == .bold ? .bold : .regular
        }
        return .preferredFont(forTextStyle: style, compatibleWith: traits)
    }

    /// Sets the text the screen kept, the caret `keepingFromEnd` characters
    /// before its end.
    static func replace(_ view: FieldView, with text: String, keepingFromEnd fromEnd: Int) {
        view.text = text
        let length = (text as NSString).length
        view.selectedRange = NSRange(location: max(0, length - fromEnd), length: 0)
        view.placeholderLabel.isHidden = !text.isEmpty
        view.invalidateIntrinsicContentSize()
    }

    /// Tints the runs in place, leaving the text and the selection as they
    /// are; not while a word is being composed, which has its own marks.
    static func style(_ view: FieldView, runs: [Run]) {
        let font = view.font ?? .preferredFont(forTextStyle: .title3)
        let bold = UIFont.systemFont(ofSize: font.pointSize, weight: .semibold)
        let ink = OL.Pair.ink.uiColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = view.lineSpacing
        view.typingAttributes = [.font: font, .foregroundColor: ink, .paragraphStyle: paragraph]
        guard view.markedTextRange == nil else { return }
        let storage = view.textStorage
        let whole = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.setAttributes([.font: font, .foregroundColor: ink, .paragraphStyle: paragraph], range: whole)
        var washes: [FieldView.Wash] = []
        if runs.map(\.text).joined() == view.text {
            var location = 0
            for run in runs {
                let range = NSRange(location: location, length: (run.text as NSString).length)
                location += range.length
                if let wash = run.wash {
                    // A token and the next one a space away ("mon 9am") are
                    // one wash, as the design draws them.
                    if let last = washes.last, last.color == wash,
                       last.range.location + last.range.length + 1 == range.location,
                       (view.text as NSString).substring(with: NSRange(location: range.location - 1, length: 1)) == " " {
                        let merged = NSRange(location: last.range.location, length: range.location + range.length - last.range.location)
                        washes[washes.count - 1] = .init(range: merged, text: last.text + " " + run.text, color: wash)
                    } else {
                        washes.append(.init(range: range, text: run.text, color: wash))
                    }
                }
                var attributes: [NSAttributedString.Key: Any] = [.font: run.bold ? bold : font, .foregroundColor: run.color,
                                                                 .paragraphStyle: paragraph]
                switch run.mark {
                case .underline:
                    attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    attributes[.underlineColor] = run.color
                case .strikethrough:
                    attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                    attributes[.strikethroughColor] = run.color
                case nil: break
                }
                storage.setAttributes(attributes, range: range)
            }
        }
        // Room for each wash's padding: the letter before it and its own
        // last letter stand a little further off.
        for wash in washes {
            if wash.range.location > 0 {
                storage.addAttribute(.kern, value: FieldView.washPadding, range: NSRange(location: wash.range.location - 1, length: 1))
            }
            storage.addAttribute(.kern, value: FieldView.washPadding,
                                 range: NSRange(location: wash.range.location + wash.range.length - 1, length: 1))
        }
        storage.endEditing()
        view.washes = washes
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CaptureTextView

        init(parent: CaptureTextView) { self.parent = parent }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            // Return adds, as the field's Next key says, or starts a line in
            // the note.
            if text == "\n" {
                guard let onReturn = parent.onReturn else { return true }
                onReturn()
                return false
            }
            guard text.contains(where: \.isNewline), let onLines = parent.onLines else { return true }
            guard let view = view as? FieldView, let words = onLines(text) else { return false }
            let rest = (view.text as NSString).length - NSMaxRange(range)
            CaptureTextView.replace(view, with: (view.text as NSString).replacingCharacters(in: range, with: words), keepingFromEnd: rest)
            textViewDidChange(view)
            return false
        }

        func textViewDidChange(_ view: UITextView) {
            guard let view = view as? FieldView else { return }
            let fromEnd = (view.text as NSString).length - view.selectedRange.location
            parent.text = view.text
            // The screen may keep something else.
            let kept = parent.text
            if kept != view.text { CaptureTextView.replace(view, with: kept, keepingFromEnd: fromEnd) }
            CaptureTextView.style(view, runs: parent.runs)
            view.placeholderLabel.isHidden = !view.text.isEmpty
        }

        func textViewDidBeginEditing(_ view: UITextView) {
            if !parent.isFocused { parent.isFocused = true }
        }

        func textViewDidEndEditing(_ view: UITextView) {
            if parent.isFocused { parent.isFocused = false }
        }
    }

    /// The text view, with the prompt drawn where the text starts.
    final class FieldView: UITextView {
        /// Whether the screen wants the keyboard here, once in a window.
        var wantsFocus = false
        let placeholderLabel = UILabel()
        var lineSpacing: CGFloat = 0

        /// A token's wash: where it is, its words, and its colour.
        struct Wash: Equatable {
            let range: NSRange
            let text: String
            let color: UIColor
        }

        /// The tokens' washes, drawn behind the words as rounded
        /// rectangles; a new one fades in as it's recognised.
        var washes: [Wash] = [] {
            didSet { if washes != oldValue { setNeedsLayout() } }
        }
        /// The app's Reduce motion (`OLStyle.reduceMotion`): the system's or
        /// a launch's own; a new wash then simply appears.
        var reducesMotion = false
        private var washLayers: [String: CAShapeLayer] = [:]
        /// A wash's padding either side of its words.
        static let washPadding: CGFloat = 6

        var placeholder: String {
            get { placeholderLabel.text ?? "" }
            set {
                placeholderLabel.text = newValue
                placeholderLabel.font = font
                placeholderLabel.textColor = Self.exampleColor
                placeholderLabel.isHidden = !text.isEmpty
                setNeedsLayout()
            }
        }

        /// The prompt's grey at its standard value even with Increase
        /// Contrast, which lifts `muted` near the ink in dark (0xD8D8D8 on
        /// white words) and would make the example read as typed: still
        /// over 4.5:1 on the sheet, and plainly not the words themselves.
        static let exampleColor = UIColor { traits in
            OLColorPair.uiColor(OL.Pair.muted.hex(for: traits.userInterfaceStyle == .dark ? .dark : .light))
        }

        override init(frame: CGRect, textContainer: NSTextContainer?) {
            super.init(frame: frame, textContainer: textContainer)
            placeholderLabel.isAccessibilityElement = false
            placeholderLabel.numberOfLines = 0
            addSubview(placeholderLabel)
            // Relayout reuses each recognised token's layer and resolves its
            // colour again. Appearance changes should not replay the fade.
            let traits = UITraitCollection.systemTraitsAffectingColorAppearance
                + [UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self, UITraitLayoutDirection.self]
            registerForTraitChanges(traits) { (field: FieldView, _) in
                field.setNeedsLayout()
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            placeholderLabel.frame = CGRect(origin: .zero, size: placeholderLabel.sizeThatFits(bounds.size))
            drawWashes()
        }

        /// Each wash a rounded rectangle 7 pt round, `washPadding` wider than
        /// its words each side, a line at a time, under the text.
        private func drawWashes() {
            var kept: Set<String> = []
            var seen: [String: Int] = [:]
            for wash in washes {
                guard let start = position(from: beginningOfDocument, offset: wash.range.location),
                      let end = position(from: start, offset: wash.range.length),
                      let range = textRange(from: start, to: end) else { continue }
                let rects = selectionRects(for: range).map(\.rect).filter { $0.width > 0 && $0.height > 0 && !$0.isNull }
                guard !rects.isEmpty else { continue }
                let path = UIBezierPath()
                let lineHeight = font?.lineHeight ?? 24
                for rect in rects {
                    let height = min(rect.height, lineHeight + 2)
                    // Its words' last letter carries the padding after it.
                    let box = CGRect(x: rect.minX - Self.washPadding,
                                     y: rect.minY + (rect.height - lineSpacing - height) / 2 + 0.5,
                                     width: rect.width + Self.washPadding, height: height)
                    path.append(UIBezierPath(roundedRect: box, cornerRadius: 7))
                }
                let index = seen[wash.text, default: 0]
                seen[wash.text] = index + 1
                let key = "\(wash.text)#\(index)"
                kept.insert(key)
                let layer: CAShapeLayer
                if let existing = washLayers[key] {
                    layer = existing
                } else {
                    layer = CAShapeLayer()
                    self.layer.insertSublayer(layer, at: 0)
                    washLayers[key] = layer
                    if !reducesMotion {
                        let fade = CABasicAnimation(keyPath: "opacity")
                        fade.fromValue = 0
                        fade.toValue = 1
                        fade.duration = 0.2
                        layer.add(fade, forKey: "wash")
                    }
                }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.path = path.cgPath
                layer.fillColor = wash.color.resolvedColor(with: traitCollection).cgColor
                CATransaction.commit()
            }
            for (key, layer) in washLayers where !kept.contains(key) {
                layer.removeFromSuperlayer()
                washLayers[key] = nil
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if wantsFocus, window != nil, !isFirstResponder { becomeFirstResponder() }
        }
    }
}
