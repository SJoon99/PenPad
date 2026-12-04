import Foundation

let token = Data(0..<16)
let device = Data(16..<32)
for mode in [Wire.Mode.pen, .mouse, .wheel, .drag] {
    let message = Data(mode.rawValue.utf8) + token + device
    let hello = Wire.Hello(message)
    precondition(hello?.mode == mode && hello?.token == token && hello?.device == device)
    precondition(Wire.Hello(message.dropLast()) == nil)
}
precondition(Wire.Hello(Data("BAD0".utf8) + token + device) == nil)
precondition(Wire.reply(width: 5120, height: 1440) == Data([0, 0, 0, 20, 0, 0, 0, 5, 160]))
precondition(Wire.rejected == Data([1, 0, 0, 0, 0, 0, 0, 0, 0]))
precondition(Wire.equal(token, token) && !Wire.equal(token, device))
precondition(Wire.hex(token) == "000102030405060708090a0b0c0d0e0f")

let pen = Data([3, 0xff, 0xfe, 0x00, 0x0a, 0x04, 0x00])
precondition(Wire.Event(pen, mode: .pen) == .pen(3, 65534, 10, 1024))
precondition(Wire.Event(pen.dropLast(), mode: .pen) == nil)
precondition(Wire.Event(Data([3, 0, 1, 0, 2, 4, 1]), mode: .pen) == nil)
precondition(Wire.Event(Data([6, 0xff, 0xfe, 0, 10, 0, 0]), mode: .mouse) == .move(-2, 10))
precondition(Wire.Event(Data([7, 0, 0, 0, 0, 0, 0]), mode: .mouse) == .click)

let scroll = Data([8, 0, 0, 0xff, 0xce, 0, 0])
precondition(Wire.Event(scroll, mode: .mouse) == nil)
precondition(Wire.Event(scroll, mode: .wheel) == .scroll(-50))
precondition(Wire.Event(scroll, mode: .drag) == .scroll(-50))

let buttonDown = Data([9, 0, 0, 0, 0, 0, 0])
precondition(Wire.Event(buttonDown, mode: .pen) == nil)
precondition(Wire.Event(buttonDown, mode: .wheel) == nil)
precondition(Wire.Event(buttonDown, mode: .drag) == .button(true))
precondition(Wire.Event(Data([10, 0, 0, 0, 0, 0, 0]), mode: .drag) == .button(false))
precondition(Wire.Event(Data([0, 0, 0, 0, 0, 0, 0]), mode: .drag) == .heartbeat)
precondition(Wire.Event(Data([0, 0, 1, 0, 0, 0, 0]), mode: .drag) == nil)

for address in ["10.1.2.3", "172.16.1.1", "172.31.1.1", "192.168.1.2", "169.254.1.2"] {
    precondition(Wire.isPrivateAddress(address))
}
for address in ["0.0.0.0", "127.0.0.1", "172.15.1.1", "172.32.1.1", "192.168.1.999", "192..1.2"] {
    precondition(!Wire.isPrivateAddress(address))
}
print("macOS receiver wire fixtures passed")
