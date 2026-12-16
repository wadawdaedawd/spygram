import Foundation
import AVFoundation

// GHOST: keeps the process alive while Ghostgram is backgrounded on builds without APNs.
// iOS grants background execution to an app with the `audio` background mode while it
// renders audio; playing a silent file lets incoming messages be received and shown as
// local notifications until the app is force-quit. It is stopped in the foreground and
// whenever Telegram already has an active audio session (calls, voice messages).
final class GGBackgroundKeepAlive {
    private var player: AVAudioPlayer?
    private var sessionActivatedByUs = false

    func start() -> Bool {
        if self.player != nil {
            return true
        }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            self.sessionActivatedByUs = true
            let player = try AVAudioPlayer(data: GGBackgroundKeepAlive.silentAudioData())
            player.numberOfLoops = -1
            player.volume = 1.0
            player.prepareToPlay()
            guard player.play() else {
                try? session.setActive(false, options: [.notifyOthersOnDeactivation])
                self.sessionActivatedByUs = false
                return false
            }
            self.player = player
            return true
        } catch {
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            self.sessionActivatedByUs = false
            return false
        }
    }

    func stop(deactivateSession: Bool) {
        self.player?.stop()
        self.player = nil
        guard self.sessionActivatedByUs else {
            return
        }
        self.sessionActivatedByUs = false
        if deactivateSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    private static func silentAudioData() -> Data {
        let sampleRate: UInt32 = 8000
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let blockAlign = channels * (bitsPerSample / 8)
        let byteRate = sampleRate * UInt32(blockAlign)
        let dataSize = byteRate
        var data = Data(capacity: 44 + Int(dataSize))
        data.append(contentsOf: "RIFF".utf8)
        GGBackgroundKeepAlive.appendUInt32(&data, 36 + dataSize)
        data.append(contentsOf: "WAVEfmt ".utf8)
        GGBackgroundKeepAlive.appendUInt32(&data, 16)
        GGBackgroundKeepAlive.appendUInt16(&data, 1)
        GGBackgroundKeepAlive.appendUInt16(&data, channels)
        GGBackgroundKeepAlive.appendUInt32(&data, sampleRate)
        GGBackgroundKeepAlive.appendUInt32(&data, byteRate)
        GGBackgroundKeepAlive.appendUInt16(&data, blockAlign)
        GGBackgroundKeepAlive.appendUInt16(&data, bitsPerSample)
        data.append(contentsOf: "data".utf8)
        GGBackgroundKeepAlive.appendUInt32(&data, dataSize)
        data.append(Data(count: Int(dataSize)))
        return data
    }

    private static func appendUInt16(_ data: inout Data, _ value: UInt16) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32(_ data: inout Data, _ value: UInt32) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }
}
