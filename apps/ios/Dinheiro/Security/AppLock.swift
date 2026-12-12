import LocalAuthentication

@MainActor
final class AppLock {
    private let context = LAContext()

    static func authenticate() async -> Bool {
        await AppLock().evaluate()
    }

    private func evaluate() async -> Bool {
        defer { context.invalidate() }
        guard !Task.isCancelled, context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            return false
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                context.evaluatePolicy(.deviceOwnerAuthentication,
                                       localizedReason: "Desbloquear os dados do Dinheiro") { success, _ in
                    continuation.resume(returning: success)
                }
            }
        } onCancel: {
            Task { @MainActor in self.context.invalidate() }
        }
    }
}
