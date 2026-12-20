#if os(iOS)
import SwiftUI
import StrandDesign
import StrandTraining
import StrandFitness
import AVFoundation

enum ExerciseBundledMedia {

    static func still(_ exercise: TrainingExercise) -> URL? {
        url(exercise, folder: "still", ext: "webp") ?? ExerciseMediaPolicy.hqClipName(for: exercise).flatMap {
            Bundle.main.url(forResource: $0, withExtension: "jpg", subdirectory: "ExerciseMedia/hqstill")
        }
    }

    static func clips(_ exercise: TrainingExercise) -> [URL] {
        let takes = ExerciseMediaPolicy.hqClipNames(for: exercise).compactMap {
            Bundle.main.url(forResource: $0, withExtension: "mp4", subdirectory: "ExerciseMedia/hq")
        }
        return takes.isEmpty ? url(exercise, folder: "clip", ext: "mp4").map { [$0] } ?? [] : takes
    }

    private static func url(_ exercise: TrainingExercise, folder: String, ext: String) -> URL? {
        guard let id = ExerciseMediaPolicy.bundledId(for: exercise) else { return nil }
        return Bundle.main.url(forResource: id, withExtension: ext, subdirectory: "ExerciseMedia/\(folder)")
    }
}

private struct NoopLoopingClip: UIViewRepresentable {
    let url: URL
    let playing: Bool

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        let player = AVQueuePlayer()
        var looper: AVPlayerLooper?

        private let tint = UIView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            tint.backgroundColor = UIColor(NoopHTMLColor.paper)
            tint.layer.compositingFilter = "multiplyBlendMode"
            tint.isUserInteractionEnabled = false
            addSubview(tint)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            tint.frame = bounds
        }
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        let layer = view.layer as! AVPlayerLayer
        layer.player = view.player
        layer.videoGravity = .resizeAspect
        view.player.isMuted = true
        view.player.preventsDisplaySleepDuringVideoPlayback = false
        view.looper = AVPlayerLooper(player: view.player, templateItem: AVPlayerItem(url: url))
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        if playing { view.player.play() } else { view.player.pause() }
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) {
        view.player.pause()
        view.looper = nil
    }
}

struct NoopExerciseMedia: View {
    let choice: NoopFitnessExerciseChoice
    var thumbnail = false

    var tile: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false
    @State private var still: UIImage?

    @State private var take = 0

    var body: some View {
        let stillURL = choice.definition.flatMap(ExerciseBundledMedia.still)
        let clips = (thumbnail || reduceMotion) ? [] : choice.definition.map(ExerciseBundledMedia.clips) ?? []
        let clip = clips.first
        Group {
            if clips.count > 1 {

                TabView(selection: $take) {
                    ForEach(clips.indices, id: \.self) { index in
                        NoopLoopingClip(url: clips[index], playing: visible && scenePhase == .active && take == index)
                            .aspectRatio(16 / 9, contentMode: .fit)

                            .padding(.bottom, 26)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
            } else if let clip {
                NoopLoopingClip(url: clip, playing: visible && scenePhase == .active)
                    .aspectRatio(clip.deletingLastPathComponent().lastPathComponent == "hq" ? 16 / 9 : 1, contentMode: .fit)
            } else if let still {
                Image(uiImage: still).resizable().scaledToFit().colorMultiply(NoopHTMLColor.paper)
            } else if stillURL == nil {

                NoopFitnessBodyMap(color: { group in
                    FitnessMuscleGroup.forMuscleId(choice.definition?.primaryMuscleId ?? choice.primary?.rawValue ?? "") == group ? NoopHTMLColor.volt : NoopHTMLColor.muted
                }, compact: true)
                .padding(8)
            } else {
                Color.clear
            }
        }
        .frame(height: tile ?? (thumbnail ? 48 : 210))
        .frame(maxWidth: .infinity)
        .background(stillURL == nil ? NoopHTMLColor.cardRaised : NoopHTMLColor.paper)
        .clipShape(RoundedRectangle(cornerRadius: tile.map { $0 * 0.26 } ?? (thumbnail ? 10 : 20), style: .continuous))
        .frame(width: tile ?? (thumbnail ? 64 : nil))
        .accessibilityHidden(true)
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .task(id: "\(choice.id)-\(clip == nil)") {
            guard clip == nil, let stillURL else { return }
            still = nil
            still = await Task.detached(priority: .utility) { UIImage(contentsOfFile: stillURL.path) }.value
        }
    }
}

#endif
