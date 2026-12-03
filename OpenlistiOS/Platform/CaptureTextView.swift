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
    /// A line drawn in the empty field instead of `prompt`, tinted as its
    /// runs say: an example of what can be typed. VoiceOver still hears `prompt`.
    var example: [Run]?
    let onReturn: () -> Void

    func makeUIView(context: Context) -> FieldView {
        let view = FieldView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.returnKeyType = .next
        view.accessibilityLabel = prompt
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: FieldView, context: Context) {
        context.coordinator.parent = self
        view.font = Self.font(for: context.environment, style: textStyle)
        view.tintColor = OL.Pair.accent.uiColor
        view.placeholder = prompt
        if let example { view.setPlaceholder(example) }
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
        let line = (view.font ?? Self.font(for: context.environment, style: textStyle)).lineHeight
        return CGSize(width: width ?? fit.width, height: max(fit.height, ceil(prompt), ceil(line)))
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
        let ink = OL.Pair.ink.uiColor
        view.typingAttributes = [.font: font, .foregroundColor: ink]
        guard view.markedTextRange == nil else { return }
        let storage = view.textStorage
        let whole = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.setAttributes([.font: font, .foregroundColor: ink], range: whole)
        if runs.map(\.text).joined() == view.text {
            var location = 0
            for run in runs {
                let range = NSRange(location: location, length: (run.text as NSString).length)
                location += range.length
                var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: run.color]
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
        storage.endEditing()
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CaptureTextView

        init(parent: CaptureTextView) { self.parent = parent }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            // Return adds, as the field's Next key says; pasted lines reach
            // the screen, which makes rows of them.
            guard text == "\n" else { return true }
            parent.onReturn()
            return false
        }

        func textViewDidChange(_ view: UITextView) {
            guard let view = view as? FieldView else { return }
            let fromEnd = (view.text as NSString).length - view.selectedRange.location
            parent.text = view.text
            // The screen may keep something else: pasted lines become rows,
            // and one pasted line's break a space.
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

        var placeholder: String {
            get { placeholderLabel.text ?? "" }
            set {
                placeholderLabel.text = newValue
                placeholderLabel.font = font
                placeholderLabel.textColor = OL.Pair.muted.uiColor
                placeholderLabel.isHidden = !text.isEmpty
            }
        }

        /// The placeholder as runs, each in its colour: an example line.
        func setPlaceholder(_ runs: [Run]) {
            let font = font ?? .preferredFont(forTextStyle: .title3)
            let line = NSMutableAttributedString()
            for run in runs {
                var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: run.color]
                if run.mark == .underline {
                    attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    attributes[.underlineColor] = run.color
                }
                line.append(NSAttributedString(string: run.text, attributes: attributes))
            }
            placeholderLabel.attributedText = line
            placeholderLabel.isHidden = !text.isEmpty
            setNeedsLayout()
        }

        override init(frame: CGRect, textContainer: NSTextContainer?) {
            super.init(frame: frame, textContainer: textContainer)
            placeholderLabel.isAccessibilityElement = false
            placeholderLabel.numberOfLines = 0
            addSubview(placeholderLabel)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            placeholderLabel.frame = CGRect(origin: .zero, size: placeholderLabel.sizeThatFits(bounds.size))
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if wantsFocus, window != nil, !isFirstResponder { becomeFirstResponder() }
        }
    }
}
