import CoreGraphics
import Foundation

typealias mt_device_ref = UnsafeMutableRawPointer
typealias mt_contact_cb = @convention(c) (mt_device_ref, UnsafeMutableRawPointer, Int32, Double, Int32) -> Int32

struct mt_point {
    var x: Float
    var y: Float
}

struct mt_readout {
    var pos: mt_point
    var vel: mt_point
}

struct mt_finger {
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var state: Int32 // 4 touch down
    var finger_id: Int32
    var hand_id: Int32
    var normalized: mt_readout
    var size: Float
    var zero1: Int32
    var angle: Float
    var major_axis: Float
    var minor_axis: Float
    var mm: mt_readout
    var zero2: Int32
    var zero3: Int32
    var density: Float
}

@_silgen_name("MTDeviceCreateList")
func mt_device_create_list() -> Unmanaged<CFArray>?

@_silgen_name("MTRegisterContactFrameCallback")
func mt_register_contact_frame_callback(_ device: mt_device_ref, _ callback: mt_contact_cb)

@_silgen_name("MTDeviceStart")
func mt_device_start(_ device: mt_device_ref, _ mode: Int32)

var rmb_down = false
var active_left_ids = Set<Int32>()
var tap_ref: CFMachPort?

func fire_left_click() {
    guard let loc = CGEvent(source: nil)?.location else { return }
    let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: loc, mouseButton: .left)
    let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: loc, mouseButton: .left)
    down?.post(tap: .cghidEventTap)
    up?.post(tap: .cghidEventTap)
}

let touch_cb: mt_contact_cb = { _, data, count, _, _ in
    guard rmb_down, count > 0 else {
        active_left_ids.removeAll()
        return 0
    }

    let fingers = data.bindMemory(to: mt_finger.self, capacity: Int(count))

    for i in 0..<Int(count) {
        let f = fingers[i]
        let is_left_side = f.normalized.pos.x < 0.45

        if f.state == 4 && is_left_side && !active_left_ids.contains(f.identifier) {
            active_left_ids.insert(f.identifier)
            fire_left_click()
        } else if f.state == 7 || f.state == 0 {
            active_left_ids.remove(f.identifier)
        }
    }
    return 0
}

let event_cb: CGEventTapCallBack = { _, type, event, _ in
    if type == .rightMouseDown {
        rmb_down = true
    } else if type == .rightMouseUp {
        rmb_down = false
        active_left_ids.removeAll()
    } else if type == .scrollWheel && rmb_down {
        return nil
    } else if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = tap_ref {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }
    return Unmanaged.passUnretained(event)
}

guard let list = mt_device_create_list()?.takeRetainedValue() else { exit(1) }
let dev_count = CFArrayGetCount(list)
for i in 0..<dev_count {
    if let dev = CFArrayGetValueAtIndex(list, i) {
        let mt_dev = UnsafeMutableRawPointer(mutating: dev)
        mt_register_contact_frame_callback(mt_dev, touch_cb)
        mt_device_start(mt_dev, 0)
    }
}

let mask: CGEventMask = (1 << CGEventType.rightMouseDown.rawValue) |
                        (1 << CGEventType.rightMouseUp.rawValue) |
                        (1 << CGEventType.scrollWheel.rawValue)

tap_ref = CGEvent.tapCreate(
    tap: .cgSessionEventTap,
    place: .headInsertEventTap,
    options: .defaultTap,
    eventsOfInterest: mask,
    callback: event_cb,
    userInfo: nil
)

guard let tap = tap_ref else { exit(1) }

let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
CGEvent.tapEnable(tap: tap, enable: true)
CFRunLoopRun()
