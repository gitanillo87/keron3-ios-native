import SwiftUI
import UIKit

struct AccountsView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        List {
            Section {
                accountRow(.alldebrid)
                accountRow(.torbox)
                accountRow(.realdebrid)
            } header: {
                Text("Para reproducir")
            } footer: {
                Text("Se usa la primera cuenta vinculada en este orden: AllDebrid, TorBox, Real-Debrid. Puedes forzar una en Ajustes.")
            }

            Section("Seguimiento") {
                NavigationLink {
                    TraktAccountView()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Trakt")
                            Text(store.settings.traktEnabled ? (store.settings.traktUser.isEmpty ? "Vinculado" : store.settings.traktUser) : "Sin vincular")
                                .font(.caption)
                                .foregroundStyle(store.settings.traktEnabled ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                        }
                        Spacer()
                        if store.settings.traktEnabled {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    }
                }
            }

            Section("Listas / Extras") {
                NavigationLink {
                    MDBListAccountView()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MDBList")
                        Text(store.settings.mdblistKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Sin clave" : "Clave guardada")
                            .font(.caption)
                            .foregroundStyle(store.settings.mdblistKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.green))
                    }
                }
                NavigationLink {
                    PelisAccountView()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pelis")
                        Text(store.settings.pelisManifest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Sin configurar" : "Configurado")
                            .font(.caption)
                            .foregroundStyle(store.settings.pelisManifest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.green))
                    }
                }
            }
        }
        .navigationTitle("Cuentas")
    }
    private func accountRow(_ p: PlayProvider) -> some View {
        NavigationLink {
            AccountDetailView(provider: p)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.label).font(.body)
                    Text(store.accountStatus(p))
                        .font(.caption)
                        .foregroundStyle(store.isLinked(p) ? Color.green : Color.secondary)
                }
                Spacer()
                if store.isLinked(p) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
        }
    }
}

struct AccountDetailView: View {
    @EnvironmentObject var store: AppStore
    let provider: PlayProvider
    @State private var showPinFlow = false
    @State private var showKeyFlow = false
    @State private var checking = false
    @State private var message: String? = nil

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(provider.label).font(.title3.bold())
                    Text(store.accountStatus(provider))
                        .foregroundStyle(store.isLinked(provider) ? Color.green : Color.secondary)
                }.padding(.vertical, 4)
            }

            Section("Qué hace") {
                Text(aboutText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if store.isLinked(provider) {
                Section("Acciones") {
                    Button {
                        Task { await check() }
                    } label: {
                        HStack {
                            Text("Comprobar cuenta")
                            Spacer()
                            if checking { ProgressView() }
                        }
                    }
                    .disabled(checking)

                    Button(role: .destructive) {
                        store.clearAccount(provider)
                        message = "Cuenta desvinculada."
                    } label: {
                        Text("Desvincular")
                    }
                }
            } else {
                Section("Vincular") {
                    if provider == .alldebrid {
                        Button("Vincular con código (PIN)") { showPinFlow = true }
                        Button("Pegar clave manualmente") { showKeyFlow = true }
                    } else {
                        Button("Vincular pegando la clave") { showKeyFlow = true }
                    }
                    Link("Abrir \(provider.site)", destination: URL(string: provider.site)!)
                        .font(.footnote)
                }
            }

            if let message {
                Section {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(provider.label)
        .sheet(isPresented: $showPinFlow) {
            NavigationStack { AllDebridPinView() }
        }
        .sheet(isPresented: $showKeyFlow) {
            NavigationStack { KeyLinkView(provider: provider) }
        }
    }

    private var aboutText: String {
        switch provider {
        case .alldebrid:
            return store.isLinked(provider)
                ? "AllDebrid está vinculado. Se usa para reproducir enlaces y torrents. Puedes comprobar la cuenta o desvincularla."
                : "AllDebrid es la cuenta principal para reproducir. Vincúlala con un código en alldebrid.com/pin (recomendado) o pegando tu clave API."
        case .realdebrid:
            return store.isLinked(provider)
                ? "Real-Debrid está vinculado. Se usa para reproducir cuando sea la cuenta activa. Puedes comprobar la cuenta o desvincularla."
                : "Real-Debrid sirve para reproducir. Copia tu token API desde real-debrid.com/apitoken y pégalo aquí."
        case .torbox:
            return store.isLinked(provider)
                ? "TorBox está vinculado. Se usa para reproducir cuando sea la cuenta activa. Puedes comprobar la cuenta o desvincularla."
                : "TorBox sirve para reproducir. Copia tu API key desde torbox.app/settings y pégala aquí."
        }
    }

    private func check() async {
        checking = true
        message = nil
        let key = PlayAccount.key(for: provider, settings: store.settings)
        let result: KeyCheckResult
        switch provider {
        case .alldebrid: result = await AccountService.shared.verifyAllDebrid(apiKey: key)
        case .realdebrid: result = await AccountService.shared.verifyRealDebrid(apiKey: key)
        case .torbox: result = await AccountService.shared.verifyTorBox(apiKey: key)
        }
        checking = false
        switch result {
        case .ok(let who):
            store.setAccountKey(provider, key: key, user: who)
            message = "Cuenta correcta: \(who)"
        case .badKey:
            message = "La clave ya no vale. Vuelve a vincular la cuenta."
        case .noPremium:
            message = "La cuenta responde, pero no tiene premium activo."
        case .noNetwork:
            message = "No se pudo comprobar (sin red o error del servicio)."
        }
    }
}

// MARK: - AllDebrid PIN flow (como Android pin get/check)

struct AllDebridPinView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var pin: PinCode? = nil
    @State private var status: String = "Pidiendo código..."
    @State private var polling = false
    @State private var error: String? = nil
    @State private var done = false

    var body: some View {
        List {
            Section {
                Text("Vincular AllDebrid")
                    .font(.headline)
                Text("Entra en la web de AllDebrid, inicia sesión y escribe este código. La app lo detectará sola.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let pin {
                Section("Código") {
                    Text(pin.pin)
                        .font(.system(size: 34, weight: .bold, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 6)
                    if let url = URL(string: pin.userUrl) {
                        Link("Abrir \(pin.userUrl)", destination: url)
                    }
                    Button("Copiar código") {
                        UIPasteboard.general.string = pin.pin
                        status = "Código copiado. Pégalo en la web de AllDebrid."
                    }
                }
            }

            Section("Estado") {
                HStack(spacing: 12) {
                    if polling && !done { ProgressView() }
                    Text(status)
                        .foregroundStyle(done ? Color.green : Color.primary)
                }
                if let error {
                    Text(error).foregroundStyle(.red).font(.footnote)
                }
            }

            Section {
                Button("Pedir otro código") {
                    Task { await start() }
                }
                .disabled(polling && !done)
            }
        }
        .navigationTitle("AllDebrid PIN")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
        }
        .task { await start() }
        .onDisappear { polling = false }
    }

    private func start() async {
        polling = false
        done = false
        error = nil
        status = "Pidiendo código..."
        do {
            let p = try await AccountService.shared.adPinGet()
            pin = p
            status = "Esperando a que escribas el código en la web..."
            polling = true
            await poll(p)
        } catch {
            self.error = error.localizedDescription
            status = "No se pudo obtener el código."
        }
    }

    private func poll(_ pin: PinCode) async {
        let deadline = Date().addingTimeInterval(TimeInterval(max(60, pin.expiresIn)))
        while polling && Date() < deadline {
            do {
                if let apikey = try await AccountService.shared.adPinCheck(pin) {
                    // Guardar clave y obtener nombre de cuenta
                    let user = try? await AccountService.shared.adUser(apiKey: apikey)
                    let who: String
                    if let user {
                        who = AccountFormat.account(username: user.username, isPremium: user.isPremium, premiumUntil: user.premiumUntil)
                    } else {
                        who = AccountFormat.linked
                    }
                    store.setAccountKey(.alldebrid, key: apikey, user: who)
                    status = "Cuenta vinculada: \(who)"
                    done = true
                    polling = false
                    return
                }
            } catch {
                self.error = error.localizedDescription
                status = "El código ya no vale o hubo un error."
                polling = false
                return
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
        if polling {
            polling = false
            status = "El código ha caducado. Pide otro."
        }
    }
}

// MARK: - Generic key link flow (TorBox / RealDebrid, como KeyWizard Android)

struct KeyLinkView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let provider: PlayProvider

    @State private var keyInput: String = ""
    @State private var checking = false
    @State private var error: String? = nil
    @State private var info: String? = nil

    var body: some View {
        Form {
            Section("Vincular \(provider.label)") {
                Text("Copia tu clave API desde la web de \(provider.label) y pégala aquí.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Link("Abrir \(provider.site)", destination: URL(string: provider.site)!)
                SecureField("Clave API", text: $keyInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section {
                Button {
                    Task { await verifyAndSave() }
                } label: {
                    HStack {
                        Text("Verificar y guardar")
                        Spacer()
                        if checking { ProgressView() }
                    }
                }
                .disabled(checking || keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let error { Section { Text(error).foregroundStyle(.red) } }
            if let info { Section { Text(info).foregroundStyle(.green) } }
        }
        .navigationTitle(provider.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
        }
    }

    private func verifyAndSave() async {
        let clean = KeyForms.clean(keyInput)
        if provider == .torbox && !KeyForms.matches(KeyForms.torbox, clean) {
            error = "La clave de TorBox no tiene la forma esperada."; return
        }
        if provider == .realdebrid && !KeyForms.matches(KeyForms.realdebrid, clean) {
            error = "La clave de Real-Debrid no tiene la forma esperada."; return
        }
        checking = true; error = nil; info = nil
        let result: KeyCheckResult
        switch provider {
        case .torbox: result = await AccountService.shared.verifyTorBox(apiKey: clean)
        case .realdebrid: result = await AccountService.shared.verifyRealDebrid(apiKey: clean)
        case .alldebrid: result = await AccountService.shared.verifyAllDebrid(apiKey: clean)
        }
        checking = false
        switch result {
        case .ok(let who):
            store.setAccountKey(provider, key: clean, user: who)
            info = "Cuenta vinculada: \(who)"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dismiss() }
        case .badKey:
            error = "La clave no vale. Revisa que la has copiado completa."
        case .noPremium:
            // Guardamos igualmente si responde pero sin premium? Android pregunta "guardar igual"; aquí avisamos pero permitimos guardar.
            store.setAccountKey(provider, key: clean, user: "\(provider.label) · sin premium")
            info = "Clave guardada, pero la cuenta no tiene premium activo."
        case .noNetwork:
            // Permitir guardar igual (como Android "guardarIgual")
            store.setAccountKey(provider, key: clean, user: AccountFormat.linked)
            info = "No se pudo comprobar por red, pero la clave se ha guardado."
        }
    }
}

// MARK: - Trakt (simple, estructura preparada)

struct TraktAccountView: View {
    @EnvironmentObject var store: AppStore
    @State private var linking = false
    @State private var device: TraktDeviceCode? = nil
    @State private var status: String = ""
    @State private var error: String? = nil
    @State private var progress: Double = 1.0
    @State private var pollingTask: Task<Void, Never>? = nil
    @State private var showAdvanced = false

    var body: some View {
        Form {
            Section {
                Text(store.settings.traktEnabled
                     ? "Trakt esta vinculado. Lo que veas se puede sincronizar con tu cuenta."
                     : "Vincula Trakt para sincronizar lo que ves entre dispositivos.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if store.settings.traktEnabled {
                Section("Cuenta") {
                    HStack {
                        Text("Estado")
                        Spacer()
                        Text(store.settings.traktUser.isEmpty ? "Vinculado" : store.settings.traktUser)
                            .foregroundStyle(.green)
                    }
                    if store.settings.traktUser.isEmpty {
                        TextField("Usuario (opcional)", text: $store.settings.traktUser)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
                Section {
                    Button(role: .destructive) {
                        unlink()
                    } label: { Text("Desvincular Trakt") }
                }
            } else {
                if let device {
                    Section {
                        VStack(spacing: 12) {
                            Text(device.userCode)
                                .font(.system(size: 34, weight: .black, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .center)
                            Text("Escribelo en")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Link(device.verificationUrl.replacingOccurrences(of: "https://", with: ""), destination: URL(string: device.verificationUrl)!)
                                .font(.headline)
                            ProgressView(value: progress)
                                .tint(.accentColor)
                            Text(status)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.vertical, 8)
                    } header: {
                        Text("Codigo de vinculacion")
                    }
                    Section {
                        Button("Copiar codigo") {
                            UIPasteboard.general.string = device.userCode
                            status = "Codigo copiado. Pegalo en Trakt."
                        }
                        Link("Abrir \(device.verificationUrl)", destination: URL(string: device.verificationUrl)!)
                        Button("Cancelar", role: .cancel) { cancelLinking() }
                    }
                } else {
                    Section("Vincular") {
                        Button {
                            Task { await startLink() }
                        } label: {
                            HStack {
                                Text("Vincular con codigo")
                                Spacer()
                                if linking { ProgressView() }
                            }
                        }
                        .disabled(linking)

                        Link("Abrir trakt.tv/activate", destination: URL(string: "https://trakt.tv/activate")!)
                            .font(.footnote)
                    }
                }

                if let error {
                    Section { Text(error).foregroundStyle(.red).font(.footnote) }
                }

                Section {
                    DisclosureGroup("Avanzado", isExpanded: $showAdvanced) {
                        TextField("Client ID de Trakt (opcional)", text: $store.settings.traktClientId)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text("Solo si la app no trae Client ID configurado. Se usa para el flujo de codigo de dispositivo.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Trakt")
        .onDisappear { pollingTask?.cancel(); pollingTask = nil }
    }

    private func startLink() async {
        error = nil
        status = "Pidiendo codigo..."
        linking = true
        do {
            let d = try await TraktService.shared.deviceCode(settings: store.settings)
            device = d
            linking = false
            status = "Esperando confirmacion en Trakt..."
            progress = 1.0
            startPolling(d)
        } catch {
            linking = false
            self.error = error.localizedDescription
            status = ""
            appLog("Trakt: error deviceCode \(error.localizedDescription)")
        }
    }

    private func startPolling(_ d: TraktDeviceCode) {
        pollingTask?.cancel()
        pollingTask = Task {
            let total = max(1, d.expiresIn)
            let start = Date()
            var intervalNs: UInt64 = UInt64(max(1, d.interval)) * 1_000_000_000
            while !Task.isCancelled {
                let elapsed = Date().timeIntervalSince(start)
                let left = Double(total) - elapsed
                if left <= 0 {
                    await MainActor.run {
                        self.error = "El codigo ha caducado. Pide otro."
                        self.device = nil
                        self.status = ""
                    }
                    return
                }
                await MainActor.run { self.progress = max(0, left / Double(total)) }
                do {
                    let res = try await TraktService.shared.pollToken(deviceCode: d.deviceCode, settings: store.settings)
                    switch res {
                    case .approved(let access, let refresh, let expiresIn):
                        let expiresAt = Int64(Date().timeIntervalSince1970) + expiresIn
                        await MainActor.run {
                            store.settings.traktAccessToken = access
                            store.settings.traktRefreshToken = refresh
                            store.settings.traktExpiresAt = expiresAt
                            store.settings.traktEnabled = true
                            if store.settings.traktUser.isEmpty { store.settings.traktUser = "Vinculado" }
                            self.device = nil
                            self.status = "Cuenta vinculada."
                            self.error = nil
                        }
                        appLog("Trakt: vinculado OK")
                        return
                    case .pending:
                        break
                    case .slowDown:
                        intervalNs += 5_000_000_000
                    case .expired:
                        await MainActor.run {
                            self.error = "El codigo ha caducado. Pide otro."
                            self.device = nil
                            self.status = ""
                        }
                        return
                    case .denied:
                        await MainActor.run {
                            self.error = "Vinculacion denegada en Trakt."
                            self.device = nil
                            self.status = ""
                        }
                        return
                    }
                } catch {
                    await MainActor.run { self.status = "Esperando confirmacion en Trakt... (reintentando)" }
                    appLog("Trakt: poll error \(error.localizedDescription)")
                }
                try? await Task.sleep(nanoseconds: intervalNs)
            }
        }
    }

    private func cancelLinking() {
        pollingTask?.cancel(); pollingTask = nil
        device = nil
        status = ""
        error = nil
        linking = false
    }

    private func unlink() {
        cancelLinking()
        store.settings.traktEnabled = false
        store.settings.traktUser = ""
        store.settings.traktAccessToken = ""
        store.settings.traktRefreshToken = ""
        store.settings.traktExpiresAt = 0
        appLog("Trakt: desvinculado")
    }
}

struct MDBListAccountView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        Form {
            Section {
                Text("Pega tu clave de MDBList para usar sus listas.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Section("Clave API") {
                SecureField("Clave MDBList", text: $store.settings.mdblistKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Link("Abrir mdblist.com/preferences", destination: URL(string: "https://mdblist.com/preferences/")!)
            }
            if !store.settings.mdblistKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Section {
                    Button(role: .destructive) { store.settings.mdblistKey = "" } label: { Text("Quitar clave") }
                }
            }
        }
        .navigationTitle("MDBList")
    }
}

struct PelisAccountView: View {
    @EnvironmentObject var store: AppStore
    @State private var input: String = ""

    var body: some View {
        Form {
            Section {
                Text("Pega la direccion de PeLis (codigo o URL de pelis-addon.com). Es opcional.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Section("PeLis") {
                TextField("Codigo o URL de PeLis", text: $input)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                if !store.settings.pelisManifest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Guardado: \(store.settings.pelisManifest)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Button("Guardar") { save() }
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !store.settings.pelisManifest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(role: .destructive) {
                        store.settings.pelisManifest = ""
                        input = ""
                    } label: { Text("Quitar PeLis") }
                }
            }
        }
        .navigationTitle("PeLis")
        .onAppear {
            if input.isEmpty { input = store.settings.pelisManifest }
        }
    }

    private func save() {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        store.settings.pelisManifest = normalizePelis(raw)
        appLog("PeLis: direccion guardada")
    }

    private func normalizePelis(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = t.lowercased()
        if low.hasPrefix("stremio://") { t = "https://" + String(t.dropFirst("stremio://".count)) }
        else if low.hasPrefix("pelis-addon.com/") { t = "https://" + t }
        if !t.lowercased().contains("://") && !t.contains("/") && t.count >= 6 {
            t = "https://pelis-addon.com/" + t
        }
        if t.hasSuffix("/manifest.json") { t = String(t.dropLast("/manifest.json".count)) }
        return t
    }
}
