import Observation
import UIKit
import UltronCore

/// Mostra o pedido e espera a pessoa. Sem tela aberta, a resposta é sempre não.
@MainActor @Observable
final class ConfirmCenter: Confirmer {
    private(set) var pending: ActionRequest?
    @ObservationIgnored private var waiting: CheckedContinuation<Bool, Never>?
    @ObservationIgnored var onAsk: ((ActionRequest) -> Void)?
    @ObservationIgnored var onClose: (() -> Void)?

    nonisolated func confirm(_ request: ActionRequest) async -> Bool { await ask(request) }

    private func ask(_ request: ActionRequest) async -> Bool {
        guard UIApplication.shared.applicationState != .background else { return false }
        if let pending { answer(false, to: pending.id) }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                if Task.isCancelled { return c.resume(returning: false) }
                waiting = c
                pending = request
                onAsk?(request)
            }
        } onCancel: {
            Task { @MainActor in self.answer(false, to: request.id) }
        }
    }

    func answer(_ yes: Bool, to id: UUID) {
        guard pending?.id == id else { return }
        pending = nil
        let w = waiting
        waiting = nil
        onClose?()
        w?.resume(returning: yes)
    }
}
