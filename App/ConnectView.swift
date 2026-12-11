import SwiftUI

struct BridgeConnectView: View {
    @ObservedObject var library: Library
    @StateObject private var discovery = Discovery()
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bridgeAddress") private var manualAddress = ""
    @State private var manual = false
    @State private var path: [Computer] = []
    @State private var support = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Abre Wallpaper Engine en Windows y deja el puente ejecutándose.")
                    Text("Tu PC aparecerá aquí si ambos dispositivos están en la misma red Wi-Fi y la detección automática está disponible.")
                        .foregroundStyle(Theme.secondary)
                    Button("Ayuda para vincular") { support = true }.buttonStyle(BlueButton(compact: true))
                    if let connected = library.connectedName {
                        NavigationLink { RemoteLibraryView(library: library) } label: {
                            Label("Ver vídeos de \(connected)", systemImage: "folder").frame(maxWidth: .infinity)
                        }.padding(.vertical, 12)
                    }
                    HStack {
                        Text("EQUIPOS DISPONIBLES").font(.caption).foregroundStyle(Theme.secondary)
                        Spacer()
                        ProgressView().scaleEffect(0.8)
                    }.padding(.top, 18)
                    ForEach(discovery.computers) { pc in
                        Button { path.append(pc) } label: { ComputerRow(pc: pc) }.buttonStyle(.plain)
                        Divider()
                    }
                    if discovery.computers.isEmpty {
                        Text(discovery.status).font(.subheadline).foregroundStyle(Theme.secondary).padding(.vertical, 10)
                    }
                    Button { manual.toggle() } label: { Label("Añadir PC por dirección IP", systemImage: "plus") }.padding(.top, 16)
                    if manual {
                        TextField("192.168.1.20:8765", text: $manualAddress)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(12).background(Theme.bar).clipShape(RoundedRectangle(cornerRadius: 5))
                        Button("Continuar") {
                            let raw = manualAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                            path.append(Computer(name: "Mi PC", address: raw.contains("://") ? raw : "http://" + raw))
                        }.buttonStyle(BlueButton(compact: true)).disabled(manualAddress.isEmpty)
                    }
                }.font(.system(size: 14)).padding(20)
            }.background(Theme.background).navigationTitle("Conectar con el PC").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cerrar") { dismiss() } } }
                .navigationDestination(for: Computer.self) { pc in PairView(pc: pc, library: library) }
        }.preferredColorScheme(.dark).tint(Theme.blue)
            .onAppear {
                discovery.start()
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--show-pin") {
                    path = [Computer(name: "PC de prueba", address: "http://192.168.1.20:8765")]
                }
                #endif
            }.onDisappear { discovery.stop() }
            .alert("Vincular con Windows", isPresented: $support) {
                Button("Entendido", role: .cancel) {}
            } message: {
                Text("Ejecuta el puente 0.2 en Windows, permite Python en la red privada y acepta el permiso de red local en el iPhone. Usa el PIN del puente, no el de Wallpaper Engine. Si el equipo no aparece, introduce la dirección que muestra el puente.")
            }
            .alert("Wallpaper Engine", isPresented: Binding(get: { library.message != nil }, set: { if !$0 { library.message = nil } })) {
                Button("Aceptar") { library.message = nil }
            } message: { Text(library.message ?? "") }
    }
}

struct ComputerRow: View {
    let pc: Computer
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(pc.name).font(.system(size: 18)).foregroundStyle(.white)
                Text(pc.displayAddress).font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Image(systemName: "laptopcomputer").font(.system(size: 27)).foregroundStyle(Theme.secondary)
        }.padding(.vertical, 14).contentShape(Rectangle())
    }
}

struct PairView: View {
    let pc: Computer
    @ObservedObject var library: Library
    @State private var pin = ""
    @FocusState private var focused: Bool
    @State private var paired = false

    var body: some View {
        VStack(spacing: 26) {
            ComputerRow(pc: pc)
            Text("Introduce el PIN que muestra Wallpaper Engine en tu PC.")
                .font(.system(size: 15)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            ZStack {
                HStack(spacing: 12) {
                    ForEach(0..<4) { index in
                        Text(index < pin.count ? String(Array(pin)[index]) : " ")
                            .font(.system(size: 25, weight: .medium, design: .monospaced))
                            .frame(width: 48, height: 56)
                            .background(Theme.background)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.blue, lineWidth: focused && index == pin.count ? 2 : 1))
                    }
                }.allowsHitTesting(false)
                TextField("", text: $pin)
                    .accessibilityLabel("PIN de cuatro dígitos")
                    .keyboardType(.numberPad).textContentType(.oneTimeCode).focused($focused)
                    .foregroundStyle(.clear).tint(.clear).opacity(0.025)
                    .frame(width: 230, height: 56)
                    .onChange(of: pin) { _, newValue in pin = String(newValue.filter { $0.isASCII && $0.isNumber }.prefix(4)) }
            }.onTapGesture { focused = true }
            Button {
                focused = false
                Task { paired = await library.pair(address: pc.address, pin: pin, name: pc.name) }
            } label: {
                if library.busy { ProgressView().tint(.white) }
                else { Text("Vincular equipo") }
            }.buttonStyle(BlueButton(compact: true)).disabled(pin.count != 4 || library.busy)
                .opacity(pin.count == 4 ? 1 : 0.45)
            Text("El PIN caduca a los 10 minutos. Puedes generar otro reiniciando el puente.")
                .font(.caption).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            Spacer()
        }.padding(.horizontal, 24).background(Theme.background)
            .navigationTitle("Vincular PC").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $paired) { RemoteLibraryView(library: library) }
            .onAppear { focused = true }
    }
}

struct RemoteLibraryView: View {
    @ObservedObject var library: Library
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Label(library.connectedName ?? "PC conectado", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green).padding(24)
                if library.busy { ProgressView("Transfiriendo…").padding() }
                if library.remote.isEmpty {
                    Text("No hay vídeos compatibles en la carpeta del puente.").foregroundStyle(Theme.secondary).padding(24)
                }
                ForEach(library.remote) { video in
                    HStack(spacing: 14) {
                        Image(systemName: "film").font(.title2).foregroundStyle(Theme.blue)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(video.name).lineLimit(2)
                            Text(ByteCountFormatter.string(fromByteCount: video.size, countStyle: .file)).font(.caption).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Button { Task { await library.download(video) } } label: {
                            Image(systemName: "arrow.down.circle").font(.title2)
                        }.disabled(library.busy).accessibilityLabel("Descargar " + video.name)
                    }.padding(20)
                    Divider()
                }
            }
        }.background(Theme.background).navigationTitle("Vídeos del PC").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button { Task { await library.reload() } } label: { Image(systemName: "arrow.clockwise") }.disabled(library.busy) }
    }
}
