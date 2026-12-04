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
                Text("La cuenta activa para reproducir es la primera vinculada en este orden: AllDebrid, TorBox, Real-Debrid. También puedes forzar una en Ajustes.")
            }

            Section("Seguimiento") {
                NavigationLink {
                    TraktAccountView()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Trakt").font(.body)
                            Text(store.settings.traktEnabled
                                 ? (store.settings.traktUser.isEmpty ? "Vinculado" : store.settings.traktUser)
                                 : "Sin vincular")
                                .font(.caption)
                                .foregroundStyle(store.settings.traktEnabled ? Color.green : Color.secondary)
                        }
                        Spacer()
                        Image(systemName: store.settings.traktEnabled ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(store.settings.traktEnabled ? Color.green : Color.secondary)
                    }
                }
            }

            Section("Extras") {
                NavigationLink {
                    MDBListAccountView()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("MDBList").font(.body)
                            Text(store.settings.mdblistKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Sin vincular" : "Vinculado")
                                .font(.caption)
                                .foregroundStyle(store.settings.mdblistKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.secondary : Color.green)
                        }
                        Spacer()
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
    @State private var user: String = ""

    var body: some View {
        Form {
            Section {
                Text("Trakt")
                    .font(.headline)
                Text(store.settings.traktEnabled
                     ? "Trakt está marcado como vinculado. Lo que veas se puede sincronizar con tu cuenta."
                     : "Trakt: lo que veas se apunta en tu cuenta y llega a tus otros aparatos. (La vinculación OAuth completa se puede añadir aquí).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Section("Estado") {
                Toggle("Trakt vinculado", isOn: $store.settings.traktEnabled)
                TextField("Usuario Trakt (opcional)", text: $store.settings.traktUser)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            if store.settings.traktEnabled {
                Section {
                    Button(role: .destructive) {
                        store.settings.traktEnabled = false
                        store.settings.traktUser = ""
                    } label: { Text("Desvincular Trakt") }
                }
            }
        }
        .navigationTitle("Trakt")
    }
}

struct MDBListAccountView: View {
    @EnvironmentObject var store: AppStore
    @State private var key: String = ""

    var body: some View {
        Form {
            Section {
                Text("MDBList")
                    .font(.headline)
                Text("Pega tu clave de MDBList para usar sus listas. La clave se guarda en este dispositivo.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Section("Clave") {
                SecureField("API key de MDBList", text: $store.settings.mdblistKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            if !store.settings.mdblistKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Section {
                    Button(role: .destructive) {
                        store.settings.mdblistKey = ""
                    } label: { Text("Quitar clave") }
                }
            }
        }
        .navigationTitle("MDBList")
    }
}


