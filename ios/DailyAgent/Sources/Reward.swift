import AudioToolbox
import EventKit
import UIKit

/// Spec 30: the hit you feel on done. A haptic and a short system sound; bigger for the #1.
enum Reward {
    @MainActor static func play(big: Bool) {
        let g = UINotificationFeedbackGenerator()
        g.notificationOccurred(.success)
        AudioServicesPlaySystemSound(big ? 1025 : 1057)  // respects the silent switch
        if big {  // a second beat makes the #1 feel different
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
        }
    }
}

/// Spec 30: marks the matching Apple Reminder complete. Only completion, never edits or deletes.
/// If access is denied or the reminder is gone, done in js ai still stands.
enum ReminderCompleter {
    static func complete(_ id: String) async {
        let store = EKEventStore()
        guard (try? await store.requestFullAccessToReminders()) == true,
              let r = store.calendarItem(withIdentifier: id) as? EKReminder, !r.isCompleted else { return }
        r.isCompleted = true
        try? store.save(r, commit: true)
    }
}
