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
    @Environment(\.layoutDirection) private var direction
    @Environment(\.olSelectionScope) private var selectionScope
    @State private var travel: CGFloat = 0
    private var offset: CGFloat { TaskSwipeMotion.offset(for: travel) }
    private var armed: Bool { TaskSwipeMotion.commits(travel) }

    /// Ticked, dwelling or done, a row has nothing to swipe to.
    private var isOpen: Bool { !task.isCompleted && !env.actions.isClosing(task.id) }
    private var selecting: Bool { env.selection.isSelecting(in: selectionScope) }

    func body(content: Content) -> some View {
        let right = env.taskSwipes.right, left = env.taskSwipes.left
        ZStack {
            if offset != 0 {
                let leading = (offset > 0) == (direction == .leftToRight)
                glyph(offset > 0 ? right : left)
                    .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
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
        .onChange(of: isOpen && !selecting) { settle() }
    }

    /// What the swipe reveals: its glyph on a 44 pt disc, scaling up as the
    /// row goes and filling in ink once letting go would act.
    private func glyph(_ action: TaskSwipeAction) -> some View {
        OLSwipeCue(progress: TaskSwipeMotion.progress(for: travel), armed: armed, destructive: action == .trash) {
            if action == .date {
                OLCalendarGlyph().frame(width: 19, height: 19)
            } else {
                Image(systemName: action == .star && task.isFlagged ? "flag.slash" : action.symbol)
            }
        }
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
            guard isOpen, !selecting, isAvailable(action) else { return settle() }
            if TaskSwipeMotion.commits(translation), !armed || translation.sign != travel.sign {
                env.haptics.play(.selection)
            }
            travel = translation
        case .ended:
            let action = translation > 0 ? env.taskSwipes.right : env.taskSwipes.left
            let acts = isOpen && !selecting && isAvailable(action)
                && TaskSwipeMotion.commits(translation, after: travel)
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
        guard travel != 0 else { return }
        withAnimation(style.animation(OLStyle.snappy)) { travel = 0 }
    }
}

extension View {
    func phoneTaskSwipe(_ task: Block, background: Color = OL.ground) -> some View {
        modifier(PhoneTaskSwipe(task: task, background: background))
    }
}
