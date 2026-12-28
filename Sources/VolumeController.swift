import AudioToolbox
import CoreAudio
import Foundation

struct VolumeState {
    let volume: Float // 0.0 ... 1.0
    let isMuted: Bool
    let isSupported: Bool

    var percentage: Int {
        Int((volume * 100.0).rounded())
    }
}

final class VolumeController {
    static let shared = VolumeController()

    var onExternalVolumeChange: ((VolumeState) -> Void)?

    private var observedDeviceID: AudioDeviceID = AudioDeviceID(kAudioObjectUnknown)
    private var defaultDeviceListenerBlock: AudioObjectPropertyListenerBlock?
    private var devicePropertyListenerBlock: AudioObjectPropertyListenerBlock?

    private init() {}

    func startObservingChanges() {
        stopObservingChanges()

        var defaultDeviceAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let defaultBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.reattachDeviceListeners()
            let state = self.getState()
            DispatchQueue.main.async {
                self.onExternalVolumeChange?(state)
            }
        }
        defaultDeviceListenerBlock = defaultBlock

        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &defaultDeviceAddress,
            DispatchQueue.main,
            defaultBlock
        )

        reattachDeviceListeners()
    }

    func stopObservingChanges() {
        detachDeviceListeners()

        if let block = defaultDeviceListenerBlock {
            var defaultDeviceAddress = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &defaultDeviceAddress,
                DispatchQueue.main,
                block
            )
            defaultDeviceListenerBlock = nil
        }
    }

    private func reattachDeviceListeners() {
        detachDeviceListeners()
        guard let deviceID = defaultOutputDeviceID() else { return }
        observedDeviceID = deviceID

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            let state = self.getState()
            DispatchQueue.main.async {
                self.onExternalVolumeChange?(state)
            }
        }
        devicePropertyListenerBlock = block

        for address in observedPropertyAddresses() {
            var addr = address
            if AudioObjectHasProperty(deviceID, &addr) {
                AudioObjectAddPropertyListenerBlock(deviceID, &addr, DispatchQueue.main, block)
            }
        }
    }

    private func detachDeviceListeners() {
        guard observedDeviceID != AudioDeviceID(kAudioObjectUnknown),
              let block = devicePropertyListenerBlock else {
            return
        }

        for address in observedPropertyAddresses() {
            var addr = address
            if AudioObjectHasProperty(observedDeviceID, &addr) {
                AudioObjectRemovePropertyListenerBlock(observedDeviceID, &addr, DispatchQueue.main, block)
            }
        }

        observedDeviceID = AudioDeviceID(kAudioObjectUnknown)
        devicePropertyListenerBlock = nil
    }

    private func observedPropertyAddresses() -> [AudioObjectPropertyAddress] {
        [
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: 1
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
        ]
    }

    private func defaultOutputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )

        guard status == noErr, deviceID != kAudioObjectUnknown else {
            return nil
        }
        return deviceID
    }

    func getState() -> VolumeState {
        guard let deviceID = defaultOutputDeviceID() else {
            return VolumeState(volume: 0, isMuted: true, isSupported: false)
        }

        let isMuted = getMute(deviceID: deviceID) ?? false

        if let virtualVolume = getVirtualMainVolume(deviceID: deviceID) {
            return VolumeState(volume: virtualVolume, isMuted: isMuted, isSupported: true)
        }

        if let channelVolume = getChannelVolume(deviceID: deviceID) {
            return VolumeState(volume: channelVolume, isMuted: isMuted, isSupported: true)
        }

        return VolumeState(volume: 0, isMuted: isMuted, isSupported: false)
    }

    @discardableResult
    func adjustVolume(by delta: Float) -> VolumeState? {
        guard let deviceID = defaultOutputDeviceID() else { return nil }

        let current = getState()
        guard current.isSupported else { return nil }

        var baseVolume = current.volume
        if current.isMuted && delta > 0 && baseVolume <= 0.001 {
            baseVolume = 0.0
        }

        let newVolume = max(0.0, min(1.0, baseVolume + delta))
        let shouldMute = newVolume <= 0.001

        if !shouldMute && current.isMuted {
            setMute(deviceID: deviceID, muted: false)
        }

        let didSet = setVirtualMainVolume(deviceID: deviceID, volume: newVolume)
            || setChannelVolume(deviceID: deviceID, volume: newVolume)

        if shouldMute {
            setMute(deviceID: deviceID, muted: true)
        }

        guard didSet else { return nil }
        return VolumeState(volume: shouldMute ? 0.0 : newVolume, isMuted: shouldMute, isSupported: true)
    }

    @discardableResult
    func toggleMute() -> VolumeState? {
        guard let deviceID = defaultOutputDeviceID() else { return nil }
        let current = getState()
        guard current.isSupported else { return nil }

        let newMuted = !current.isMuted
        setMute(deviceID: deviceID, muted: newMuted)
        return VolumeState(volume: current.volume, isMuted: newMuted, isSupported: true)
    }

    // MARK: - CoreAudio Property Helpers

    private func getVirtualMainVolume(deviceID: AudioDeviceID) -> Float? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }

        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume)
        return status == noErr ? volume : nil
    }

    private func setVirtualMainVolume(deviceID: AudioDeviceID, volume: Float) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }

        var isSettable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr,
              isSettable.boolValue else {
            return false
        }

        var value = Float32(volume)
        let size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value) == noErr
    }

    private func getChannelVolume(deviceID: AudioDeviceID) -> Float? {
        for channel: UInt32 in [0, 1, 2] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var volume: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume) == noErr {
                return volume
            }
        }
        return nil
    }

    private func setChannelVolume(deviceID: AudioDeviceID, volume: Float) -> Bool {
        var succeeded = false
        var value = Float32(volume)
        let size = UInt32(MemoryLayout<Float32>.size)

        for channel: UInt32 in [0, 1, 2] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var isSettable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr,
                  isSettable.boolValue else {
                continue
            }
            if AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value) == noErr {
                succeeded = true
            }
        }
        return succeeded
    }

    private func getMute(deviceID: AudioDeviceID) -> Bool? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }

        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted)
        return status == noErr ? (muted != 0) : nil
    }

    private func setMute(deviceID: AudioDeviceID, muted: Bool) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return }

        var isSettable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr,
              isSettable.boolValue else {
            return
        }

        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value)
    }
}
