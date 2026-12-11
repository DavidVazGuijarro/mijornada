import Foundation
import Combine
import StoreKit

/// Compra única "Mi Jornada Pro" con StoreKit 2 (no consumible).
@MainActor
final class ProStore: ObservableObject {
    static let productID = "es.davidvazguijarro.mijornada.pro"

    @Published private(set) var isPro: Bool
    @Published private(set) var product: Product?
    @Published private(set) var isWorking = false
    @Published var errorMessage: String?

    private var updatesTask: Task<Void, Never>?

    /// Fase de pruebas: todo desbloqueado. Poner a `false` para volver a separar lo gratuito de lo Pro.
    /// Lo que se compra de verdad se sigue guardando aparte, así que la sincronización con iCloud solo se activa con una compra real.
    static let everythingFree = true

    init() {
        isPro = UserDefaults.standard.bool(forKey: Prefs.isProCached) || Self.everythingFree
        updatesTask = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                await self?.handle(result)
            }
        }
        Task { await refresh() }
    }

    /// Carga el precio y comprueba si ya hay compra.
    func refresh() async {
        do {
            let products = try await Product.products(for: [Self.productID])
            product = products.first
        } catch {
            // Sin conexión o producto no disponible: el precio simplemente no se muestra.
        }
        await updateEntitlements()
    }

    func buy() async {
        guard let product else {
            errorMessage = L("No se pudo cargar el producto. Inténtalo de nuevo en unos minutos.")
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                await handle(verification)
            case .pending:
                errorMessage = L("La compra está pendiente de aprobación.")
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await AppStore.sync()
        } catch {
            errorMessage = error.localizedDescription
        }
        await updateEntitlements()
        if !isPro && errorMessage == nil {
            errorMessage = L("No se encontró ninguna compra para restaurar.")
        }
    }

    // MARK: - Privado

    private func updateEntitlements() async {
        var pro = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                pro = true
            }
        }
        setPro(pro)
    }

    private func handle(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result else { return }
        if transaction.productID == Self.productID {
            setPro(transaction.revocationDate == nil)
        }
        await transaction.finish()
    }

    #if DEBUG
    /// Solo desarrollo: fuerza Pro sin comprar nada (se activa desde el panel de simulación).
    static let debugForceKey = "debugForcePro"

    func debugSetForced(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.debugForceKey)
        Task { await updateEntitlements() }
    }
    #endif

    private func setPro(_ value: Bool) {
        #if DEBUG
        let value = value || UserDefaults.standard.bool(forKey: Self.debugForceKey)
        #endif
        isPro = value || Self.everythingFree
        UserDefaults.standard.set(value, forKey: Prefs.isProCached)
    }
}
