import Foundation
import UIKit
import AVFoundation
import SwiftSignalKit
import AccountContext
import TelegramAudio
import TelegramPresentationData
import GGCore
import GGSettingsUI
import GGFeaturesShared
import GGVoiceDSP

/// The built-in sample of the «Голос» tab: a phrase synthesized on the device (`AVSpeechSynthesizer`, no
/// network, nothing bundled) followed, when the equalizer is on, by a short synthetic music phrase
/// (bass, chord, hi-hat) that makes every band audible. It is processed offline by the same C graph and
/// the same equalizer as the real paths, so what is heard is what will be sent and played.
final class GGVoicePreviewPlayer: NSObject, AVAudioPlayerDelegate {
    static let shared = GGVoicePreviewPlayer()

    private struct Sample {
        let language: String
        let samples: [Float]
        let sampleRate: Double
    }

    /// `AVSpeechSynthesizer.write` does not reliably report the end of synthesis: in practice the
    /// last buffer arrives with a non-zero frame length and no empty callback follows. The stream
    /// is therefore closed after a short pause in callbacks, and a synthesizer that produces
    /// nothing at all falls back to the synthetic voice. All buffer state stays on one queue.
    private final class SynthesisState {
        let language: String
        var samples: [Float] = []
        var sampleRate: Double = 0.0
        var bufferCount = 0
        var finished = false

        init(language: String) {
            self.language = language
        }
    }

    private var cachedSample: Sample?
    private var synthesizer: AVSpeechSynthesizer?
    private let synthesisQueue = DispatchQueue(label: "org.spygram.voice.preview.synthesis")
    private var ownsAudioSession = false
    /// Bumped on every play/stop; a completion from an earlier request is ignored.
    private var sampleGeneration = 0
    private var renderWork: DispatchWorkItem?
    private var player: AVAudioPlayer?
    private let isPlayingPromise = ValuePromise<Bool>(false, ignoreRepeated: true)

    var isPlaying: Signal<Bool, NoError> {
        return self.isPlayingPromise.get()
    }

    /// `processed`: the selected preset (even with the voice changer off — so it can be heard before
    /// switching on) and the equalizer if it is on. Otherwise the untouched sample, to compare.
    func play(context: AccountContext, processed: Bool) {
        self.stop()
        self.isPlayingPromise.set(true)
        let language = GGLocalization.shared.languageCode
        self.loadSample(language: language, completion: { [weak self] sample in
            guard let self else {
                return
            }
            guard let sample else {
                self.stop()
                return
            }
            // Snapshot the settings on main. The serial queue owns all DSP and WAV work.
            let generation = self.sampleGeneration
            let preset = processed ? GGVoicePresets.params(for: GGVoicePresets.selectedPreset) : nil
            let gains = processed ? GGVoiceEqualizer.previewGains() : nil
            let work = DispatchWorkItem { [weak self] in
                let data = GGVoicePreviewPlayer.render(sample, preset: preset, gains: gains)
                Queue.mainQueue().async { [weak self] in
                    guard let self, self.sampleGeneration == generation else {
                        return
                    }
                    self.renderWork = nil
                    self.startPlayback(data: data)
                }
            }
            self.renderWork = work
            self.synthesisQueue.async(execute: work)
        })
    }

    func stop() {
        self.sampleGeneration += 1
        self.renderWork?.cancel()
        self.renderWork = nil
        self.synthesizer?.stopSpeaking(at: .immediate)
        self.synthesizer = nil
        self.player?.stop()
        self.player = nil
        if self.ownsAudioSession {
            self.ownsAudioSession = false
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
        self.isPlayingPromise.set(false)
    }

    private func startPlayback(data: Data) {
        guard let player = try? AVAudioPlayer(data: data) else {
            self.stop()
            return
        }
        player.delegate = self
        self.player = player
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            do {
                try session.setCategory(.playback)
                try session.setActive(true)
            } catch {
                self.stop()
                return
            }
        }
        self.ownsAudioSession = true
        player.prepareToPlay()
        if !player.play() {
            self.stop()
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        self.stopIfCurrent(player)
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        self.stopIfCurrent(player)
    }

    private func stopIfCurrent(_ player: AVAudioPlayer) {
        Queue.mainQueue().async {
            if self.player === player {
                self.stop()
            }
        }
    }

    // MARK: Sample

    private func loadSample(language: String, completion: @escaping (Sample?) -> Void) {
        if let cachedSample = self.cachedSample, cachedSample.language == language {
            completion(cachedSample)
            return
        }
        self.sampleGeneration += 1
        let generation = self.sampleGeneration
        let synthesizer = AVSpeechSynthesizer()
        self.synthesizer = synthesizer
        let utterance = AVSpeechUtterance(string: GGStrings.Voice.Preview.phrase)
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        let state = SynthesisState(language: language)
        let queue = self.synthesisQueue

        // Called on `queue`. Closes the sample once and hands it to the main thread.
        func finish() {
            guard !state.finished else {
                return
            }
            state.finished = true
            let samples = state.samples
            let sampleRate = state.sampleRate
            Queue.mainQueue().async { [weak self] in
                guard let self, self.sampleGeneration == generation else {
                    return
                }
                self.synthesizer = nil
                let sample: Sample
                if samples.isEmpty || sampleRate <= 0.0 {
                    sample = GGVoicePreviewPlayer.syntheticVoice(language: language)
                } else {
                    sample = Sample(language: language, samples: samples, sampleRate: sampleRate)
                }
                self.cachedSample = sample
                completion(sample)
            }
        }

        queue.async {
            // A synthesizer with no usable voice may never deliver a buffer.
            queue.asyncAfter(deadline: .now() + 1.2) {
                if state.bufferCount == 0 {
                    finish()
                }
            }
        }

        synthesizer.write(utterance, toBufferCallback: { buffer in
            queue.async {
                guard !state.finished else {
                    return
                }
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    finish()
                    return
                }
                state.sampleRate = pcm.format.sampleRate
                let frames = Int(pcm.frameLength)
                if let floats = pcm.floatChannelData {
                    state.samples.append(contentsOf: UnsafeBufferPointer(start: floats[0], count: frames))
                } else if let ints = pcm.int16ChannelData {
                    for i in 0 ..< frames {
                        state.samples.append(Float(ints[0][i]) / 32768.0)
                    }
                } else {
                    finish()
                    return
                }
                state.bufferCount += 1
                let bufferCount = state.bufferCount
                // The stream's last buffer has no empty-buffer callback after it; close after a pause.
                queue.asyncAfter(deadline: .now() + 0.3) {
                    if state.bufferCount == bufferCount {
                        finish()
                    }
                }
            }
        })
    }

    /// Fallback when no voice is installed: a vowel-like tone with a moving pitch, still enough to hear
    /// pitch, timbre and the effects.
    private static func syntheticVoice(language: String) -> Sample {
        let sampleRate = 24000.0
        let count = Int(sampleRate * 2.4)
        var samples = [Float](repeating: 0.0, count: count)
        var phase = 0.0
        for i in 0 ..< count {
            let t = Double(i) / sampleRate
            let syllable = sin(.pi * (t.truncatingRemainder(dividingBy: 0.4)) / 0.4)
            let pitch = 140.0 + 30.0 * sin(2.0 * .pi * 0.8 * t)
            phase += 2.0 * .pi * pitch / sampleRate
            var value = 0.0
            for harmonic in 1 ... 12 {
                let h = Double(harmonic)
                let formant = exp(-pow((h * pitch - 700.0) / 400.0, 2.0)) + 0.6 * exp(-pow((h * pitch - 1200.0) / 500.0, 2.0)) + 0.15
                value += sin(phase * h) * formant / h
            }
            samples[i] = Float(value * 0.25 * syllable)
        }
        return Sample(language: language, samples: samples, sampleRate: sampleRate)
    }

    private static func render(_ sample: Sample, preset: GGVoiceParams?, gains: [Float]?) -> Data {
        var samples = sample.samples
        let sampleRate = sample.sampleRate
        if let preset {
            self.applyVoice(&samples, sampleRate: sampleRate, preset: preset)
        }
        if let gains {
            self.appendMusic(&samples, sampleRate: sampleRate)
            gains.withUnsafeBufferPointer { gainsBuffer in
                samples.withUnsafeMutableBufferPointer { buffer in
                    if let gainsBase = gainsBuffer.baseAddress, let base = buffer.baseAddress {
                        GGAudioEqualizerProcessOffline(gainsBase, base, buffer.count, UInt32(sampleRate))
                    }
                }
            }
        }
        return self.wavData(samples, sampleRate: sampleRate)
    }

    private static func applyVoice(_ samples: inout [Float], sampleRate: Double, preset: GGVoiceParams) {
        var params = preset
        if GGVoiceParamsIsIdentity(&params) {
            return
        }
        let rate = UInt32(max(8000.0, min(96000.0, sampleRate)))
        guard let chain = GGVoiceChainCreate(&params, rate) else {
            return
        }
        defer {
            GGVoiceChainDestroy(chain)
        }
        samples.withUnsafeMutableBufferPointer { buffer in
            if let base = buffer.baseAddress {
                GGVoiceChainProcessFloat(chain, base, buffer.count, 1, rate)
            }
        }
    }

    private static func appendMusic(_ samples: inout [Float], sampleRate: Double) {
        let gap = Int(sampleRate * 0.3)
        let count = Int(sampleRate * 2.0)
        samples.reserveCapacity(samples.count + gap + count)
        samples.append(contentsOf: repeatElement(Float(0), count: gap))
        var rng: UInt32 = 0x12345678
        for i in 0 ..< count {
            let t = Double(i) / sampleRate
            let beat = t.truncatingRemainder(dividingBy: 0.5)
            let bass = sin(2.0 * .pi * 55.0 * t) * exp(-beat * 6.0) * 0.5
            let chord = (sin(2.0 * .pi * 220.0 * t) + sin(2.0 * .pi * 277.18 * t) + sin(2.0 * .pi * 329.63 * t)) * 0.08
            rng ^= rng << 13
            rng ^= rng >> 17
            rng ^= rng << 5
            let noise = (Double(rng) / Double(UInt32.max)) * 2.0 - 1.0
            let hatPhase = t.truncatingRemainder(dividingBy: 0.25)
            let hat = noise * exp(-hatPhase * 60.0) * 0.12
            samples.append(Float(bass + chord + hat))
        }
    }

    private static func wavData(_ samples: [Float], sampleRate: Double) -> Data {
        var peak: Float = 0.0
        for value in samples {
            peak = max(peak, abs(value))
        }
        let scale: Float = peak > 0.0 ? min(4.0, 0.9 / peak) : 1.0
        let rate = UInt32(sampleRate)
        let byteCount = UInt32(samples.count * MemoryLayout<Int16>.size)
        var data = Data(capacity: 44 + Int(byteCount))
        func appendUInt32(_ value: UInt32) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }
        func appendUInt16(_ value: UInt16) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        appendUInt32(36 + byteCount)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        appendUInt32(16)
        appendUInt16(1)
        appendUInt16(1)
        appendUInt32(rate)
        appendUInt32(rate * 2)
        appendUInt16(2)
        appendUInt16(16)
        data.append(contentsOf: Array("data".utf8))
        appendUInt32(byteCount)
        // Allocate the PCM payload once. Store little-endian samples in place.
        let payloadOffset = data.count
        data.count += Int(byteCount)
        data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            for (index, value) in samples.enumerated() {
                let scaled = max(-1.0, min(1.0, value * scale))
                let pcm = Int16(scaled * 32767.0).littleEndian
                bytes.storeBytes(of: pcm, toByteOffset: payloadOffset + index * MemoryLayout<Int16>.size, as: Int16.self)
            }
        }
        return data
    }
}

/// The preview row: «Прослушать» (with the current preset and equalizer) and «Без эффектов».
final class GGVoicePreviewView: UIView, GGMenuPreviewView {
    private let titleLabel = UILabel()
    private let infoLabel = UILabel()
    private let playButton = UIButton(type: .system)
    private let originalButton = UIButton(type: .system)
    private var context: AccountContext?
    private var isPlayingDisposable: Disposable?
    private var isPlaying = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.titleLabel.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.infoLabel.font = UIFont.systemFont(ofSize: 13.0)
        self.infoLabel.numberOfLines = 2
        self.playButton.titleLabel?.font = UIFont.systemFont(ofSize: 16.0, weight: .semibold)
        self.playButton.layer.cornerRadius = 12.0
        self.playButton.clipsToBounds = true
        self.originalButton.titleLabel?.font = UIFont.systemFont(ofSize: 15.0)
        self.addSubview(self.titleLabel)
        self.addSubview(self.infoLabel)
        self.addSubview(self.playButton)
        self.addSubview(self.originalButton)
        self.playButton.addTarget(self, action: #selector(self.playPressed), for: .touchUpInside)
        self.originalButton.addTarget(self, action: #selector(self.originalPressed), for: .touchUpInside)
        self.isPlayingDisposable = (GGVoicePreviewPlayer.shared.isPlaying
        |> deliverOnMainQueue).start(next: { [weak self] value in
            guard let self else {
                return
            }
            self.isPlaying = value
            self.updateTitles()
        })
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    deinit {
        self.isPlayingDisposable?.dispose()
    }

    func update(context: GGMenuContext) {
        self.context = context.context
        let theme = context.presentationData.theme
        self.titleLabel.textColor = theme.list.itemPrimaryTextColor
        self.infoLabel.textColor = theme.list.itemSecondaryTextColor
        self.playButton.backgroundColor = theme.list.itemCheckColors.fillColor
        self.playButton.setTitleColor(theme.list.itemCheckColors.foregroundColor, for: .normal)
        self.originalButton.setTitleColor(theme.list.itemAccentColor, for: .normal)
        self.titleLabel.text = GGVoicePresets.selectedPreset.title
        var info: [String] = []
        info.append(GGVoiceSettings.morphEnabled.value ? GGStrings.Voice.Preview.morphOn : GGStrings.Voice.Preview.morphOff)
        if GGVoiceEqualizer.previewGains() != nil {
            info.append(GGStrings.Voice.Preview.eqOn)
        }
        self.infoLabel.text = info.joined(separator: " · ")
        self.updateTitles()
        self.setNeedsLayout()
    }

    private func updateTitles() {
        self.playButton.setTitle(self.isPlaying ? GGStrings.Voice.Preview.stop : GGStrings.Voice.Preview.play, for: .normal)
        self.originalButton.setTitle(GGStrings.Voice.Preview.original, for: .normal)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset: CGFloat = 16.0
        let width = self.bounds.width - inset * 2.0
        self.titleLabel.frame = CGRect(x: inset, y: 14.0, width: width, height: 22.0)
        self.infoLabel.frame = CGRect(x: inset, y: 38.0, width: width, height: 34.0)
        let buttonY = self.bounds.height - 14.0 - 44.0
        let originalWidth: CGFloat = min(140.0, width * 0.4)
        self.playButton.frame = CGRect(x: inset, y: buttonY, width: width - originalWidth - 8.0, height: 44.0)
        self.originalButton.frame = CGRect(x: inset + width - originalWidth, y: buttonY, width: originalWidth, height: 44.0)
    }

    @objc private func playPressed() {
        guard let context = self.context else {
            return
        }
        if self.isPlaying {
            GGVoicePreviewPlayer.shared.stop()
        } else {
            GGVoicePreviewPlayer.shared.play(context: context, processed: true)
        }
    }

    @objc private func originalPressed() {
        guard let context = self.context else {
            return
        }
        GGVoicePreviewPlayer.shared.play(context: context, processed: false)
    }
}
