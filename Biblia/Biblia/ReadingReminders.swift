import SwiftUI
import UserNotifications

struct ReadingReminders: View {
    let activePlan: Bool
    @AppStorage("remind.verse") private var verse = false
    @AppStorage("remind.plan") private var plan = false
    @AppStorage("remind.minute") private var minute = 480
    @State private var message = ""

    var body: some View {
        Form {
            Toggle("Daily verse", isOn: $verse)
            Toggle("Active Reading Plan", isOn: $plan)
            DatePicker("Daily alarm", selection: Binding(get: {
                Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
            }, set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                minute = (parts.hour ?? 8) * 60 + (parts.minute ?? 0)
            }), displayedComponents: .hourAndMinute)
            if plan && !activePlan { Text("The design alarm starts when you have an ongoing plan.") }
            if !message.isEmpty { Text(message) }
        }
        .navigationTitle("Notifications")
        .task(id: "\(verse)-\(plan)-\(minute)-\(activePlan)") {
            do {
                if verse || plan {
                    let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                    message = allowed ? "" : "You can allow notifications for iPhone Settings."
                } else { message = "" }
                try Task.checkCancellation()
                try await Self.schedule(activePlan: activePlan)
            } catch is CancellationError {} catch { message = error.localizedDescription }
        }
    }

    static func schedule(activePlan: Bool) async throws {
        let defaults = LocalProfiles.store(LocalProfiles.current)
        let verse = defaults.bool(forKey: "remind.verse")
        let plan = activePlan && defaults.bool(forKey: "remind.plan")
        let center = UNUserNotificationCenter.current()
        let id = "biblia.daily.reminder"
        guard verse || plan else {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            return
        }
        let minute = defaults.object(forKey: "remind.minute") as? Int ?? 480
        let content = UNMutableNotificationContent()
        content.title = plan ? "Today’s reading" : "Daily verse"
        content.body = plan && verse ? "Today’s spell and the next part of your reading plan are waiting." : (plan ? "Continue with your reading plan." : "Read today’s verb.")
        content.sound = .default
        let time = DateComponents(hour: minute / 60, minute: minute % 60)
        let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
