import Foundation
import CoreAudio
import AudioToolbox
import CoreGraphics

/// Reads and writes the output volume of the default audio device.
enum VolumeService {

    private static var defaultOutputDevice: AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID
        )
        return status == noErr && deviceID != kAudioObjectUnknown ? deviceID : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    static var volume: Double {
        guard let device = defaultOutputDevice else { return 0 }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = address(kAudioDevicePropertyVolumeScalar)
        if AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr {
            return Double(value)
        }
        // Some devices only expose per-channel volume.
        var total: Float32 = 0
        var found = 0
        for channel in UInt32(1)...UInt32(2) {
            var chAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            var chValue = Float32(0)
            var chSize = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(device, &chAddr, 0, nil, &chSize, &chValue) == noErr {
                total += chValue; found += 1
            }
        }
        return found > 0 ? Double(total) / Double(found) : 0
    }

    static func setVolume(_ newValue: Double) {
        guard let device = defaultOutputDevice else { return }
        var value = Float32(min(max(newValue, 0), 1))
        let size = UInt32(MemoryLayout<Float32>.size)
        var addr = address(kAudioDevicePropertyVolumeScalar)
        if AudioObjectHasProperty(device, &addr) {
            AudioObjectSetPropertyData(device, &addr, 0, nil, size, &value)
        } else {
            for channel in UInt32(1)...UInt32(2) {
                var chAddr = AudioObjectPropertyAddress(
                    mSelector: kAudioDevicePropertyVolumeScalar,
                    mScope: kAudioDevicePropertyScopeOutput,
                    mElement: channel
                )
                if AudioObjectHasProperty(device, &chAddr) {
                    AudioObjectSetPropertyData(device, &chAddr, 0, nil, size, &value)
                }
            }
        }
        if value > 0 { setMuted(false) }
    }

    static var isMuted: Bool {
        guard let device = defaultOutputDevice else { return false }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = address(kAudioDevicePropertyMute)
        guard AudioObjectHasProperty(device, &addr),
              AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr else { return false }
        return value == 1
    }

    static func setMuted(_ muted: Bool) {
        guard let device = defaultOutputDevice else { return }
        var value = UInt32(muted ? 1 : 0)
        var addr = address(kAudioDevicePropertyMute)
        guard AudioObjectHasProperty(device, &addr) else { return }
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    static func toggleMute() { setMuted(!isMuted) }
}

/// Display brightness. Apple has no public API for this, so we dlopen DisplayServices —
/// the same route every brightness utility on the Mac takes. If the symbols ever vanish,
/// `isAvailable` goes false and Perch simply stops claiming the brightness keys.
enum BrightnessService {

    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY
    )

    private static let getFn: GetFn? = {
        guard let handle, let sym = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: GetFn.self)
    }()

    private static let setFn: SetFn? = {
        guard let handle, let sym = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(sym, to: SetFn.self)
    }()

    static var isAvailable: Bool { getFn != nil && setFn != nil && !FeatureHealth.simulated("brightness") }

    private static var mainDisplay: CGDirectDisplayID { CGMainDisplayID() }

    static var brightness: Double {
        guard let getFn else { return 0 }
        var value: Float = 0
        guard getFn(mainDisplay, &value) == 0 else { return 0 }
        return Double(value)
    }

    static func setBrightness(_ newValue: Double) {
        guard let setFn else { return }
        _ = setFn(mainDisplay, Float(min(max(newValue, 0), 1)))
    }
}
