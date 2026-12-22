import SwiftUI
import UIKit

/// A row's swipes (`PhoneSwipeDate`, `PhoneSelect`): the row follows the
/// finger, rubber-banding past a short reach, over the glyph of what
/// letting go does; past the threshold the glyph fills in ink and scales
/// in with a tick, and letting go does it: by default right opens the date
/// sheet and left puts the page in selection with the row picked. Short of
/// it, the row springs back.
struct PhoneTaskSwipe: ViewModifier {
    let task: Block
    let background: Color
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @Environment(\.olSelectionScope) private var selectionScope
    @State private var offset: CGFloat = 0
    @State private var armed = false

    /// Ticked, dwelling or done, a row has nothing to swipe to.
    private var isOpen: Bool { !task.isCompleted && !env.actions.isClosing(task.id) }
    private var selecting: Bool { env.selection.isSelecting(in: selectionScope) }

    func body(content: Content) -> some View {
        let right = env.taskSwipes.right, left = env.taskSwipes.left
        ZStack {
            if offset != 0 {
                glyph(offset > 0 ? right : left)
                    .frame(maxWidth: .infinity, alignment: offset > 0 ? .leading : .trailing)
                    .padding(.horizontal, 6)
                    .transition(.opacity)
            }
            content
                .background(offset == 0 ? Color.clear : background)
                .offset(x: offset)
        }
        .contentShape(.rect)
        .gesture(HorizontalTaskPan(changed: drag, isEnabled: isOpen && !selecting))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task.swipe.\(task.displayTitle)")
        .accessibilityActions {
            if isOpen && !selecting {
                ForEach([right, left].filter(isAvailable)) { action in
                    Button(action.actionTitle(flagged: task.isFlagged)) { perform(action) }
                }
                // Selecting needs no swipe set to it: the row offers it.
                if right != .select && left != .select, selectionScope != nil {
                    Button("Select") { perform(.select) }
                }
                if right != .trash && left != .trash {
                    Button("Move to Trash") { env.actions.trash([task]) }
                }
            }
        }
        .onChange(of: task.isCompleted) { settle() }
    }

    /// What the swipe reveals: its glyph on a 44 pt disc, scaling up as the
    /// row goes and filling in ink once letting go would act.
    private func glyph(_ action: TaskSwipeAction) -> some View {
        let reach = min(1, abs(offset) / TaskSwipeMotion.follows)
        let destructive = action == .trash
        return Group {
            if action == .date {
                OLCalendarGlyph().frame(width: 19, height: 19)
            } else {
                Image(systemName: action == .star && task.isFlagged ? "flag.slash" : action.symbol)
                    .font(.system(size: 17, weight: .semibold))
            }
        }
            .foregroundStyle(armed ? (destructive ? OL.onDanger : OL.onAccent) : OL.icon)
            .frame(width: 44, height: 44)
            .background(armed ? (destructive ? OL.danger : OL.accent) : OL.sunken, in: .circle)
            .scaleEffect(style.reduceMotion ? 1 : armed ? 1 : 0.6 + 0.25 * reach)
            .opacity(style.reduceMotion ? (armed ? 1 : 0.6) : 0.4 + 0.6 * reach)
            .animation(style.fading(OLStyle.bouncy), value: armed)
            .accessibilityHidden(true)
    }

    private func isAvailable(_ action: TaskSwipeAction) -> Bool {
        action != .select || selectionScope != nil
    }

    private func perform(_ action: TaskSwipeAction) {
        switch action {
        case .date:
            env.navigator.openDateSheet([task.id])
        case .select:
            guard let selectionScope else { return }
            withAnimation(style.fading(OLStyle.snappy)) { env.selection.begin(in: selectionScope, with: task.id) }
        case .star:
            env.actions.setFlagged(!task.isFlagged, for: [task])
        case .complete:
            env.actions.tick(task)
        case .trash:
            env.haptics.play(.warning)
            env.actions.trash([task])
        }
    }

    private func drag(_ state: UIGestureRecognizer.State, translation: CGFloat, velocity: CGFloat) {
        switch state {
        case .began, .changed:
            let action = translation > 0 ? env.taskSwipes.right : env.taskSwipes.left
            guard isAvailable(action) else { return settle() }
            offset = TaskSwipeMotion.offset(for: translation)
            let next = TaskSwipeMotion.commits(translation)
            if next != armed {
                if next { env.haptics.play(.selection) }
                armed = next
            }
        case .ended:
            let action = translation > 0 ? env.taskSwipes.right : env.taskSwipes.left
            let acts = armed && TaskSwipeMotion.commits(translation) && isAvailable(action)
            settle()
            guard acts else { return }
            if action == .date {
                Self.openDateAfterSwipe(task.id, in: env, scope: selectionScope)
            } else {
                perform(action)
            }
        default:
            settle()
        }
    }

    /// Finish dispatching the pan before presenting. SwiftUI can miss a
    /// sheet requested inside UIKit's callback as the row springs back.
    /// A link, new selection or edit in the meantime takes precedence.
    @discardableResult
    static func openDateAfterSwipe(_ id: UUID, in env: PhoneEnvironment, scope: String?) -> Task<Void, Never> {
        let navigator = env.navigator
        let route = navigator.visibleRoute, tab = navigator.tab, arrivals = navigator.arrivals
        return Task { @MainActor in
            guard navigator.arrivals == arrivals, navigator.tab == tab, navigator.visibleRoute == route,
                  navigator.isQuiet, !env.selection.isSelecting(in: scope), !env.actions.isClosing(id),
                  let task = env.store.block(id: id), task.isTask, !task.isCompleted else { return }
            navigator.openDateSheet([id])
        }
    }

    /// Back where it was, on a spring.
    private func settle() {
        armed = false
        guard offset != 0 else { return }
        withAnimation(style.reduceMotion ? nil : OLStyle.snappy) { offset = 0 }
    }
}

extension View {
    func phoneTaskSwipe(_ task: Block, background: Color = OL.ground) -> some View {
        modifier(PhoneTaskSwipe(task: task, background: background))
    }
}
