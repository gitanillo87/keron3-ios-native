import SwiftUI
import UIKit

struct LogView: View {
    @ObservedObject private var log = AppLog.shared
    @State private var copied = false

    var body: some View {
        List {
            Section {
                HStack {
                    Button("Copiar log") {
                        UIPasteboard.general.string = log.exportText()
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    }
                    Spacer()
                    if copied { Text("Copiado").foregroundStyle(.green).font(.caption) }
                }
                Button("Limpiar log", role: .destructive) { log.clear() }
            } footer: {
                Text("El log ayuda a diagnosticar problemas (cuentas, fuentes, reproducción). Puedes copiarlo y enviarlo.")
            }

            Section("Eventos (\(log.lines.count))") {
                if log.lines.isEmpty {
                    Text("No hay eventos todavía.").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(log.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle("Log")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: log.exportText()) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }
}

