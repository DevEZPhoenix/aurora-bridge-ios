import Foundation
import Darwin

struct Computer: Identifiable, Hashable {
    let name: String
    let address: String
    var id: String { address }
    var displayAddress: String { address.replacingOccurrences(of: "http://", with: "") }
}

@MainActor
final class Discovery: NSObject, ObservableObject, NetServiceBrowserDelegate, NetServiceDelegate {
    @Published var computers: [Computer] = []
    @Published var status = "Buscando equipos en tu red…"
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []

    func start() {
        browser.stop()
        services.forEach { $0.stop() }
        services = []
        computers = []
        browser.delegate = self
        browser.searchForServices(ofType: "_wallpaperengine._tcp.", inDomain: "local.")
    }

    func stop() { browser.stop(); services.forEach { $0.stop() } }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 8)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        services.removeAll { $0 == service }
        computers.removeAll { $0.name == service.name }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        status = "No se pudo buscar. Revisa el permiso de red local o añade la IP manualmente."
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        for data in sender.addresses ?? [] {
            let host: String? = data.withUnsafeBytes { raw in
                guard let address = raw.baseAddress?.assumingMemoryBound(to: sockaddr.self),
                      address.pointee.sa_family == sa_family_t(AF_INET) else { return nil }
                var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                guard getnameinfo(address, socklen_t(data.count), &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
                return String(cString: buffer)
            }
            if let host, sender.port > 0 {
                let pc = Computer(name: sender.name, address: "http://\(host):\(sender.port)")
                computers.removeAll { $0.id == pc.id }
                computers.append(pc)
                computers.sort { $0.name < $1.name }
                break
            }
        }
    }
}
