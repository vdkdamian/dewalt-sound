import DeWaltSoundKit
import SwiftUI

struct Player: View {
    let track: NowPlaying
    let controller: RadioSession
    let perform: CommandPerformer
    @Binding var expanded: Bool

    var body: some View {
        Button { expanded = true } label: {
            HStack(spacing: 12) {
                artwork(size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.headline).font(.subheadline.bold())
                    Text(track.detail).font(.caption).foregroundStyle(.secondary)
                }.lineLimit(1)
                Spacer()
                Image(systemName: "speaker.wave.2.fill").font(.title3)
            }
            .padding(.horizontal, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Show now playing and volume")
        .sheet(isPresented: $expanded) {
            VStack(spacing: 22) {
                HStack {
                    Label(controller.wifi ? "Wi-Fi" : "Bluetooth", systemImage: controller.wifi ? "wifi" : "antenna.radiowaves.left.and.right")
                        .font(.subheadline.bold())
                    Spacer()
                    Button { expanded = false } label: { Image(systemName: "chevron.down") }
                        .buttonStyle(.glass)
                        .accessibilityLabel("Close player")
                }
                Spacer(minLength: 0)
                ViewThatFits(in: .vertical) {
                    artwork(size: 260)
                    artwork(size: 144)
                    EmptyView()
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 5) {
                    Text(track.headline).font(.title.bold())
                    Text(track.detail).font(.title3).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).lineLimit(2)
                VolumeControl(controller: controller, perform: perform)
                    .padding(.vertical, 16)
            }
            .foregroundStyle(.white)
            .padding(28)
            .background(LinearGradient(colors: [Color(red: 0.42, green: 0.26, blue: 0.06), Color(white: 0.07)], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
            .preferredColorScheme(.dark)
            .presentationDragIndicator(.visible)
            #if os(macOS)
            .frame(width: 440, height: 580)
            #endif
        }
    }

    private func artwork(size: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.15)
                .fill(LinearGradient(colors: [.yellow, .accentColor, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "waveform")
                .font(.system(size: size * 0.48, weight: .bold)).foregroundStyle(.black)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.23), radius: size / 13, y: size / 24)
        .accessibilityHidden(true)
    }
}
