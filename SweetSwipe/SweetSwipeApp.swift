import AVFoundation
import SwiftUI

@main
struct SweetSwipeApp: App {
    var body: some Scene {
        WindowGroup { HomeView() }
    }
}

private struct HomeView: View {
    @StateObject private var preview = LivePreview()
    private let pink = Color(red: 0.96, green: 0.70, blue: 0.91)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Label("Sweet Swipe", systemImage: "arrow.up.right.square.fill")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .foregroundStyle(pink)

                Text("See your next Candy Crush move in a floating preview.")
                    .foregroundStyle(.secondary)

                PreviewSurface(displayLayer: preview.layer)
                    .aspectRatio(1.5, contentMode: .fit)
                    .background(Color(red: 0.094, green: 0.078, blue: 0.153))
                    .clipShape(.rect(cornerRadius: 16))
                    .accessibilityLabel("Sweet Swipe game board preview")

                Text(preview.supportsFloating ? preview.status : "Picture in Picture needs a supported iPhone.")
                    .font(.callout)
                    .accessibilityAddTraits(.updatesFrequently)

                if preview.sharing {
                    Button { preview.startFloating() } label: {
                        Label("Float Preview", systemImage: "pip.enter")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!preview.canFloat || preview.floating)
                    Button("Stop Sharing", role: .destructive) {
                        Task { await preview.stop() }
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button { preview.requestSharing() } label: {
                        Label("Share iPhone Screen", systemImage: "rectangle.inset.filled.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(preview.busy || !preview.supportsFloating)
                }

                Text("Move the floating preview away from the board if it blocks any candies. The app processes screen frames on your iPhone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .background(Color(red: 0.068, green: 0.055, blue: 0.118).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(pink)
        .task { preview.showDemo() }
    }
}

private struct PreviewSurface: UIViewRepresentable {
    let displayLayer: AVSampleBufferDisplayLayer

    func makeUIView(context: Context) -> VideoView {
        VideoView(displayLayer: displayLayer)
    }

    func updateUIView(_ view: VideoView, context: Context) {}

    final class VideoView: UIView {
        private let displayLayer: AVSampleBufferDisplayLayer

        init(displayLayer: AVSampleBufferDisplayLayer) {
            self.displayLayer = displayLayer
            super.init(frame: .zero)
            layer.addSublayer(displayLayer)
        }

        required init?(coder: NSCoder) { return nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            displayLayer.frame = bounds
        }
    }
}
