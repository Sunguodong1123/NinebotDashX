import Foundation

// Minimal checksum-valid Ninebot manufacturer fixtures used solely for discovery.
func advertisement(version: UInt8) -> Data {
    let payload: [UInt8] = [0, 0, version]
    return Data([0x4e, 0x43] + payload + [~payload.reduce(UInt8(0), &+)])
}

let id = UUID()
var evidence = DiscoveryEvidence()
precondition(evidence.vehicleForPairing(id: id, systemConnected: true, systemName: "Bike") == nil)
evidence.merge(manufacturerData: Data([1, 2, 3]), localName: "Bike", isConnectable: false)
precondition(evidence.vehicleForPairing(id: id, systemConnected: true, systemName: "Bike") == nil)
evidence.merge(manufacturerData: advertisement(version: 2), localName: nil, isConnectable: false)
let vehicle = evidence.vehicleForPairing(id: id, systemConnected: true, systemName: "Cached name")!
precondition(vehicle.id == id && vehicle.name == "Bike" && vehicle.protocolVersion == 2)
precondition(evidence.vehicleForPairing(id: id) == nil)
evidence.merge(manufacturerData: nil, localName: nil, isConnectable: true)
precondition(evidence.isEligible && evidence.vehicleForPairing(id: id) == vehicle)

var unnamed = DiscoveryEvidence()
unnamed.merge(manufacturerData: advertisement(version: 3), localName: nil, isConnectable: false)
precondition(unnamed.vehicleForPairing(id: id, systemConnected: true, systemName: "") == nil)
precondition(unnamed.vehicleForPairing(id: id, systemConnected: true, systemName: "System name")?.protocolVersion == 3)
precondition(unnamed.vehicleForPairing(id: id, systemConnected: false, systemName: "System name") == nil)
unnamed.merge(manufacturerData: advertisement(version: 5), localName: "Bike", isConnectable: true)
precondition(unnamed.vehicleForPairing(id: id, systemConnected: true) == nil)

var garage = NinebotVehicleSelection()
garage.save(vehicle)
garage.select(UUID())
precondition(garage.selected == nil)
garage.select(id)
precondition(garage.selected == vehicle)
print("PASS connected service alone, invalid metadata, split advertisements, v2/v3, unsupported version, connected-only reachability, normal scan and saved selection")
