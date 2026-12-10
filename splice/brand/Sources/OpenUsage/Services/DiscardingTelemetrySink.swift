/// This fork sends no analytics or crash reports.
@MainActor
final class DiscardingTelemetrySink: TelemetrySink {
    func capture(_ event: String, _ properties: [String: Any]) {}
    func flush() {}
}
