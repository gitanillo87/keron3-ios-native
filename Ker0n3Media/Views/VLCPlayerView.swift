import SwiftUI
import UIKit
#if canImport(VLCKitSPM)
import VLCKitSPM
#elseif canImport(MobileVLCKit)
import MobileVLCKit
#endif

#if canImport(VLCKitSPM) || canImport(MobileVLCKit)
struct VLCPlayerView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var player: VLCMediaPlayer = VLCMediaPlayer()
    @State private var isPlaying = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCPlayerRepresentable(player: player)
                .ignoresSafeArea()

            VStack {
                HStack {
                    Button { player.stop(); dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white)
                    }
                    Spacer()
                    Button("Copiar enlace") {
                        UIPasteboard.general.string = url.absoluteString
                    }
                    .font(.caption)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.white.opacity(0.2)).clipShape(Capsule())
                    .foregroundStyle(.white)
                }
                .padding()

                Spacer()

                HStack(spacing: 30) {
                    Button {
                        if player.isPlaying { player.pause() } else { player.play() }
                        isPlaying = player.isPlaying
                    } label: {
                        Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 52))
                    }
                }
                .foregroundStyle(.white)
                .padding(.bottom, 30)
            }
            .padding()
        }
        .onAppear {
            let media = VLCMedia(url: url)
            player.media = media
            player.drawable = nil
            player.play()
            isPlaying = true
            appLog("VLCPlayer: play \(url.absoluteString.prefix(120))")
        }
        .onDisappear {
            player.stop()
        }
    }
}

struct VLCPlayerRepresentable: UIViewRepresentable {
    let player: VLCMediaPlayer

    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.backgroundColor = .black
        player.drawable = v
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        if (player.drawable as? UIView) !== uiView {
            player.drawable = uiView
        }
    }
}
#endif
