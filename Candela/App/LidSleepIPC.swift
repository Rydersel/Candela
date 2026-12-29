import Foundation

enum LidSleepIPC {
  // Keep the original status selector so a new app can identify an older
  // daemon without sending an unsupported message. Legacy success is zero,
  // errors are positive and negative status codes identify newer helpers.
  static let automationStatus = -1
  static let leaseSeconds: TimeInterval = 45
  static let serviceName = "com.rydersel.Candela.LidSleep"
  static let plistName = serviceName + ".plist"
  private static let developerID =
    #"anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "WGFW4X4695""#
  static let appRequirement = developerID + #" and identifier "com.rydersel.Candela""#
  static let helperRequirement = developerID + #" and identifier "CandelaLidSleepHelper""#
}

enum LidSleepFailure: Int, Sendable {
  case invalidDeadline = 1
  case alreadyDisabled
  case startFailed
  case restoreFailed
  case unavailable
}

struct LidSleepStatus: Sendable {
  var deadline: Date?
  var failure: LidSleepFailure?
  var supportsAutomation = false

  static func decode(deadline: Date?, code: Int) -> Self {
    if code == LidSleepIPC.automationStatus { return Self(deadline: deadline, supportsAutomation: true) }
    if code == 0 { return Self(deadline: deadline) }
    return Self(deadline: deadline, failure: LidSleepFailure(rawValue: code) ?? .unavailable)
  }
}

@objc protocol LidSleepService {
  func status(reply: @escaping @Sendable (Date?, Int) -> Void)
  func start(until deadline: Date, reply: @escaping @Sendable (Date?, Int) -> Void)
  func automation(until deadline: Date?, renewing: Bool, reply: @escaping @Sendable (Date?, Int) -> Void)
  func stop(reply: @escaping @Sendable (Date?, Int) -> Void)
}
